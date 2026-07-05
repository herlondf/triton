unit Triton.Core.AsyncPool;

// TTritonAsyncPool<T> — non-blocking per-core pool (#4).
//
// Wraps ITriton<T> and adds an async request queue. Instead of threads
// blocking on Acquire, requests are enqueued and processed when a
// connection becomes available.
//
// Architecture:
//   - Per-core idle slots (LIFO, zero contention between cores)
//   - Global pool as fallback when local is empty
//   - Pending request queue per core
//   - Release on core N immediately serves the next pending request
//     on that core — no context switch, no futex wake
//
// Integration with Poseidon shared-nothing:
//   Each epoll core worker calls AsyncAcquire. If a slot is available
//   locally, it returns immediately. If not, the request is queued and
//   a callback fires when a slot becomes available (on the same core).

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Generics.Collections,
  Triton.Core.Interfaces,
  Triton.Core.Options,
  Triton.Core.Sync,
  Triton.Adapter.Interfaces;

type
  TAsyncAcquireCallback<T: class> = reference to procedure(ALease: ITritonLease<T>);
  TAsyncAcquireFailCallback = reference to procedure;

  TTritonAsyncPool<T: class> = class
  private type
    TPendingRequest = record
      OnSuccess: TAsyncAcquireCallback<T>;
      OnFail: TAsyncAcquireFailCallback;
      EnqueuedTick: UInt64;
    end;

    TCorePool = record
      IdleLeases: TList<ITritonLease<T>>;
      PendingQueue: TList<TPendingRequest>;
      Lock: TTritonSpinLock;
    end;
  private
    FPool: ITriton<T>;
    FCores: array of TCorePool;
    FCoreCount: Integer;
    FTimeoutMs: Cardinal;
    FMaxPendingPerCore: Integer;
  public
    constructor Create(APool: ITriton<T>; ACoreCount: Integer;
      ATimeoutMs: Cardinal = 5000; AMaxPendingPerCore: Integer = 100);
    destructor Destroy; override;

    // Sync acquire — tries local core first, then global pool.
    // Returns nil if no slot available (never blocks).
    function TryAcquire(ACoreIdx: Integer; out ALease: ITritonLease<T>): Boolean;

    // Async acquire — if no slot available, enqueues and calls back later.
    // AOnSuccess is called on the SAME core when a slot becomes available.
    // AOnFail is called if the request times out.
    // Returns True if served immediately, False if enqueued.
    function AsyncAcquire(ACoreIdx: Integer;
      AOnSuccess: TAsyncAcquireCallback<T>;
      AOnFail: TAsyncAcquireFailCallback): Boolean;

    // Release — returns lease to local core. If pending requests exist
    // on this core, immediately serves the next one (zero context switch).
    procedure Release(ACoreIdx: Integer; ALease: ITritonLease<T>);

    // Drain expired pending requests (called by housekeeper)
    procedure DrainExpired;

    // Pre-warm per-core pools
    procedure WarmUp(APerCore: Integer);

    property CoreCount: Integer read FCoreCount;
    property Pool: ITriton<T> read FPool;
  end;

implementation

constructor TTritonAsyncPool<T>.Create(APool: ITriton<T>; ACoreCount: Integer;
  ATimeoutMs: Cardinal; AMaxPendingPerCore: Integer);
var
  I: Integer;
begin
  inherited Create;
  FPool := APool;
  FCoreCount := ACoreCount;
  FTimeoutMs := ATimeoutMs;
  FMaxPendingPerCore := AMaxPendingPerCore;
  SetLength(FCores, FCoreCount);
  for I := 0 to FCoreCount - 1 do
  begin
    FCores[I].IdleLeases := TList<ITritonLease<T>>.Create;
    FCores[I].PendingQueue := TList<TPendingRequest>.Create;
    FCores[I].Lock.Init;
  end;
end;

destructor TTritonAsyncPool<T>.Destroy;
var
  I: Integer;
begin
  for I := 0 to FCoreCount - 1 do
  begin
    FCores[I].PendingQueue.Free;
    FCores[I].IdleLeases.Free;
  end;
  SetLength(FCores, 0);
  inherited Destroy;
end;

function TTritonAsyncPool<T>.TryAcquire(ACoreIdx: Integer;
  out ALease: ITritonLease<T>): Boolean;
var
  LIdx: Integer;
begin
  Result := False;
  ALease := nil;
  LIdx := ACoreIdx mod FCoreCount;

  // Fast path: local core has an idle lease
  FCores[LIdx].Lock.Acquire;
  try
    if FCores[LIdx].IdleLeases.Count > 0 then
    begin
      ALease := FCores[LIdx].IdleLeases[FCores[LIdx].IdleLeases.Count - 1];
      FCores[LIdx].IdleLeases.Delete(FCores[LIdx].IdleLeases.Count - 1);
      Result := True;
      Exit;
    end;
  finally
    FCores[LIdx].Lock.Release;
  end;

  // Slow path: acquire from global pool (non-blocking)
  Result := FPool.TryAcquire(ALease);
end;

function TTritonAsyncPool<T>.AsyncAcquire(ACoreIdx: Integer;
  AOnSuccess: TAsyncAcquireCallback<T>;
  AOnFail: TAsyncAcquireFailCallback): Boolean;
var
  LLease: ITritonLease<T>;
  LIdx: Integer;
  LPending: TPendingRequest;
begin
  LIdx := ACoreIdx mod FCoreCount;

  // Try immediate acquire
  if TryAcquire(LIdx, LLease) then
  begin
    AOnSuccess(LLease);
    Result := True;
    Exit;
  end;

  // Enqueue for later
  Result := False;
  LPending.OnSuccess := AOnSuccess;
  LPending.OnFail := AOnFail;
  LPending.EnqueuedTick := TThread.GetTickCount64;

  FCores[LIdx].Lock.Acquire;
  try
    if FCores[LIdx].PendingQueue.Count >= FMaxPendingPerCore then
    begin
      // Backpressure — reject immediately
      if Assigned(AOnFail) then
        AOnFail();
      Exit;
    end;
    FCores[LIdx].PendingQueue.Add(LPending);
  finally
    FCores[LIdx].Lock.Release;
  end;
end;

procedure TTritonAsyncPool<T>.Release(ACoreIdx: Integer;
  ALease: ITritonLease<T>);
var
  LIdx: Integer;
  LPending: TPendingRequest;
  LHasPending: Boolean;
begin
  LIdx := ACoreIdx mod FCoreCount;
  LHasPending := False;

  // Check if there's a pending request on this core
  FCores[LIdx].Lock.Acquire;
  try
    if FCores[LIdx].PendingQueue.Count > 0 then
    begin
      LPending := FCores[LIdx].PendingQueue[0];
      FCores[LIdx].PendingQueue.Delete(0);
      LHasPending := True;
    end;
  finally
    FCores[LIdx].Lock.Release;
  end;

  if LHasPending then
  begin
    // Serve immediately — same thread, zero context switch
    if Assigned(LPending.OnSuccess) then
      LPending.OnSuccess(ALease);
  end
  else
  begin
    // No pending requests — return to local idle pool
    FCores[LIdx].Lock.Acquire;
    try
      FCores[LIdx].IdleLeases.Add(ALease);
    finally
      FCores[LIdx].Lock.Release;
    end;
  end;
end;

procedure TTritonAsyncPool<T>.DrainExpired;
var
  I, J: Integer;
  LNow: UInt64;
  LPending: TPendingRequest;
  LExpired: TList<TPendingRequest>;
begin
  LNow := TThread.GetTickCount64;
  LExpired := TList<TPendingRequest>.Create;
  try
    for I := 0 to FCoreCount - 1 do
    begin
      FCores[I].Lock.Acquire;
      try
        J := 0;
        while J < FCores[I].PendingQueue.Count do
        begin
          if (LNow - FCores[I].PendingQueue[J].EnqueuedTick) > FTimeoutMs then
          begin
            LExpired.Add(FCores[I].PendingQueue[J]);
            FCores[I].PendingQueue.Delete(J);
          end
          else
            Inc(J);
        end;
      finally
        FCores[I].Lock.Release;
      end;
    end;

    for J := 0 to LExpired.Count - 1 do
    begin
      LPending := LExpired[J];
      if Assigned(LPending.OnFail) then
        LPending.OnFail();
    end;
  finally
    LExpired.Free;
  end;
end;

procedure TTritonAsyncPool<T>.WarmUp(APerCore: Integer);
var
  I, J: Integer;
  LLease: ITritonLease<T>;
begin
  for I := 0 to FCoreCount - 1 do
    for J := 0 to APerCore - 1 do
    begin
      if FPool.TryAcquire(LLease) then
      begin
        FCores[I].Lock.Acquire;
        try
          FCores[I].IdleLeases.Add(LLease);
        finally
          FCores[I].Lock.Release;
        end;
      end;
    end;
end;

end.
