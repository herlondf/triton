unit Triton.Core;

interface

uses
  System.SyncObjs,
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  Triton.Core.Interfaces,
  Triton.Core.Types,
  Triton.Core.Options,
  Triton.Core.Sync,
  Triton.Adapter.Interfaces;

type
  TTriton<T: class> = class;

  TTritonSlot<T: class> = class
  private
    FInstance: T;
    FState: TTritonSlotState;
    FCreatedStamp: Int64;
    FLastReleasedStamp: Int64;
    FLastKeepAliveStamp: Int64;
  public
    constructor Create(AInstance: T);
    property Instance: T read FInstance;
    property State: TTritonSlotState read FState write FState;
    property CreatedStamp: Int64 read FCreatedStamp;
    property LastReleasedStamp: Int64 read FLastReleasedStamp write FLastReleasedStamp;
    property LastKeepAliveStamp: Int64 read FLastKeepAliveStamp write FLastKeepAliveStamp;
  end;

  TTritonLease<T: class> = class(TObject, IInterface, ITritonLease<T>)
  private
    FRefCount: Integer;
    FOwner: TTriton<T>;
    FOwnerRef: ITriton<T>;
    FSlot: TTritonSlot<T>;
    FBorrowedStamp: Int64;
    FReleased: Integer;
    function GetInstance: T;
  protected
    function QueryInterface(const IID: TGUID; out Obj): HResult; stdcall;
    function _AddRef: Integer; stdcall;
    function _Release: Integer; stdcall;
  public
    // Pooled object: allocated via TTriton.AcquireLease and recycled onto the
    // pool free-list when the last interface reference drops (see _Release).
    // InitBorrow (re)initialises the lease for a fresh borrow.
    procedure InitBorrow(AOwner: TTriton<T>; ASlot: TTritonSlot<T>);
    function IsReleased: Boolean;
    procedure Release;
    procedure Discard;
  end;

  TTriton<T: class> = class(TInterfacedObject, ITriton<T>)
  private
    FLock: TTritonSpinLock;
    FIdleEvent: TTritonEvent;
    FIdleSlots: TList<TTritonSlot<T>>;
    FAllSlots: TObjectList<TTritonSlot<T>>;
    FAcquireSamples: TList<Double>;
    FAdapter: ITritonAdapter<T>;
    FOptions: TTritonOptions;
    FHousekeeperStopEvent: TEvent;
    FHousekeeperThread: TThread;
    FShuttingDown: Integer;
    FCreatingCount: Integer;
    FCreatedCount: Int64;
    FBorrowedCount: Int64;
    FWaitingCount: Int64;
    FPeakCreatedCount: Int64;
    FPeakBorrowedCount: Int64;
    FPeakWaitingCount: Int64;
    FAcquireSuccessCount: Int64;
    FAcquireTimeoutCount: Int64;
    FAcquireRejectedCount: Int64;
    FCreateFailureCount: Int64;
    FLeakDetectedCount: Int64;
    FKeepAliveSuccessCount: Int64;
    FKeepAliveFailureCount: Int64;
    FDiscardCount: Int64;
    FDiscardByCallerCount: Int64;
    FDiscardByShutdownCount: Int64;
    FDiscardByLifetimeCount: Int64;
    FDiscardByValidationCount: Int64;
    FDiscardByResetFailureCount: Int64;
    FDiscardByRecycleFailureCount: Int64;
    FDiscardByKeepAliveFailureCount: Int64;
    FValidationFailureCount: Int64;
    FResetFailureCount: Int64;
    FIdleCount: Int64;
    FAcquireSampleSequence: Int64;
    FAcquireSampleWriteIndex: Integer;
    FLeaseFree: TStack<TTritonLease<T>>;
    FLeaseLock: TTritonSpinLock;
    FLeaseFreeCount: Integer;
    FLeaseFreeCap: Integer;
    FReplenishGuard: Integer;
    function TryPopIdleSlot(out ASlot: TTritonSlot<T>): Boolean;
    procedure PushIdleSlot(ASlot: TTritonSlot<T>);
    function CreateReservedSlot: TTritonSlot<T>;
    procedure ReturnSlotToIdle(ASlot: TTritonSlot<T>);
    procedure DestroySlot(ASlot: TTritonSlot<T>);
    function SlotSalt(ASlot: TTritonSlot<T>): NativeInt;
    function JitteredTimeoutMs(const ABaseMs: Cardinal;
      const ASalt: NativeInt; const AJitterMs: Cardinal): Cardinal;
    function EffectiveIdleJitterMs: Cardinal;
    function ElapsedMilliseconds(const AStamp: Int64): UInt64;
    procedure UpdatePeak(var ATarget: Int64; const AValue: Int64);
    function CanQueueWaiter: Boolean;
    function IsShuttingDown: Boolean;
    function IsSlotExpired(ASlot: TTritonSlot<T>): Boolean;
    function ShouldEvictSlot(ASlot: TTritonSlot<T>): Boolean;
    function ShouldKeepAliveSlot(ASlot: TTritonSlot<T>): Boolean;
    procedure EmitObservation(const AKind: TTritonObservationKind;
      const ADetail: string);
    procedure StartHousekeeper;
    procedure StopHousekeeper;
    procedure WakeWaitingThreads;
    procedure RecordAcquireSample(const AMilliseconds: Double);
    function RemainingTimeout(const AStartTick: Cardinal;
      const ATimeoutMs: Cardinal): Cardinal;
    procedure ReportLateLease(ASlot: TTritonSlot<T>;
      const ABorrowedStamp: Int64; const ADiscard: Boolean);
    procedure ReleaseSlot(ASlot: TTritonSlot<T>; ADiscard: Boolean);
    procedure TriggerReplenish;
    function AcquireLease(ASlot: TTritonSlot<T>): TTritonLease<T>;
    function RecycleLease(ALease: TTritonLease<T>): Boolean;
    procedure DrainLeaseFreeList;
  public
    constructor Create(const AAdapter: ITritonAdapter<T>;
      const AOptions: TTritonOptions);
    destructor Destroy; override;
    class procedure ValidateSetup(const AAdapter: ITritonAdapter<T>;
      const AOptions: TTritonOptions); static;
    class function New(const AAdapter: ITritonAdapter<T>;
      const AOptions: TTritonOptions): ITriton<T>;
    function Acquire: ITritonLease<T>;
    function TryAcquire(out ALease: ITritonLease<T>): Boolean; overload;
    function TryAcquire(ATimeoutMs: Cardinal;
      out ALease: ITritonLease<T>): Boolean; overload;
    procedure WarmUp(ACount: Integer);
    procedure EvictIdle;
    procedure Shutdown;
    function Snapshot: TTritonMetricsSnapshot;
    function Options: TTritonOptions;
    function Adapter: ITritonAdapter<T>;
  end;

implementation

uses
  System.Math,
  System.Diagnostics,
  Triton.Consts;

{ TTritonSlot<T> }

constructor TTritonSlot<T>.Create(AInstance: T);
var
  LNow: Int64;
begin
  inherited Create;
  FInstance := AInstance;
  FState := psReserved;
  LNow := TStopwatch.GetTimeStamp;
  FCreatedStamp := LNow;
  FLastReleasedStamp := LNow;
  FLastKeepAliveStamp := LNow;
end;

{ TTritonLease<T> }

function TTritonLease<T>.QueryInterface(const IID: TGUID; out Obj): HResult;
begin
  if GetInterface(IID, Obj) then
    Result := 0
  else
    Result := HResult($80004002); // E_NOINTERFACE
end;

function TTritonLease<T>._AddRef: Integer;
begin
  Result := TInterlocked.Increment(FRefCount);
end;

function TTritonLease<T>._Release: Integer;
begin
  Result := TInterlocked.Decrement(FRefCount);
  if Result <> 0 then
    Exit;

  // Safety net: the caller dropped the last reference without ever calling
  // Release or Discard (forgot the try/finally, an exception skipped it, or
  // the interface variable simply went out of scope). Without this, FSlot
  // below would just be dropped on the floor — never returned to idle, never
  // destroyed — a silent, permanent capacity leak. Leak detection cannot see
  // it either, because ReportLateLease is otherwise only reached from Release
  // /Discard. Treat it as an implicit Discard so the slot is reclaimed and
  // the leak becomes observable.
  if Assigned(FOwner) and Assigned(FSlot) then
  begin
    FOwner.ReportLateLease(FSlot, FBorrowedStamp, True);
    FOwner.ReleaseSlot(FSlot, True);
    FSlot := nil;
  end;

  // Last reference dropped. Try to hand the lease object back to the pool for
  // zero-alloc reuse. RecycleLease clears FOwnerRef under its own lock (before
  // the lease can be re-borrowed) and holds the pool alive for the whole call,
  // so recycling never frees the pool mid-method. If it declines (shutting down
  // or free-list full), fall back to freeing the object.
  if not (Assigned(FOwner) and FOwner.RecycleLease(Self)) then
    Destroy;
end;

procedure TTritonLease<T>.InitBorrow(AOwner: TTriton<T>; ASlot: TTritonSlot<T>);
begin
  FOwner := AOwner;
  FOwnerRef := AOwner;
  FSlot := ASlot;
  // The borrow timestamp is only ever read by leak detection. Skip the clock
  // read entirely when leak detection is disabled (the hot-path default).
  if AOwner.FOptions.LeakDetectionThresholdMs > 0 then
    FBorrowedStamp := TStopwatch.GetTimeStamp
  else
    FBorrowedStamp := 0;
  FReleased := 0;
end;

procedure TTritonLease<T>.Discard;
begin
  if TInterlocked.CompareExchange(FReleased, 1, 0) <> 0 then
    Exit;

  if Assigned(FOwner) and Assigned(FSlot) then
    FOwner.ReportLateLease(FSlot, FBorrowedStamp, True);

  if Assigned(FOwner) and Assigned(FSlot) then
    FOwner.ReleaseSlot(FSlot, True);

  // Drop the slot (returned to the pool); keep FOwner/FOwnerRef so the lease
  // object can be recycled when its interface reference is finally released.
  FSlot := nil;
end;

function TTritonLease<T>.GetInstance: T;
begin
  if Assigned(FSlot) then
    Exit(FSlot.Instance);
  Result := nil;
end;

function TTritonLease<T>.IsReleased: Boolean;
begin
  Result := TInterlocked.CompareExchange(FReleased, 0, 0) <> 0;
end;

procedure TTritonLease<T>.Release;
begin
  if TInterlocked.CompareExchange(FReleased, 1, 0) <> 0 then
    Exit;

  if Assigned(FOwner) and Assigned(FSlot) then
    FOwner.ReportLateLease(FSlot, FBorrowedStamp, False);

  if Assigned(FOwner) and Assigned(FSlot) then
    FOwner.ReleaseSlot(FSlot, False);

  // Drop the slot (returned to the pool); keep FOwner/FOwnerRef so the lease
  // object can be recycled when its interface reference is finally released.
  FSlot := nil;
end;

{ TTriton<T> }

function TTriton<T>.Acquire: ITritonLease<T>;
begin
  if not TryAcquire(FOptions.AcquireTimeoutMs, Result) then
    raise Exception.CreateFmt(STritonAcquireTimeout, [FAdapter.Name]);
end;

function TTriton<T>.Adapter: ITritonAdapter<T>;
begin
  Result := FAdapter;
end;

function TTriton<T>.AcquireLease(ASlot: TTritonSlot<T>): TTritonLease<T>;
begin
  Result := nil;
  FLeaseLock.Acquire;
  try
    if FLeaseFree.Count > 0 then
    begin
      Result := FLeaseFree.Pop;
      Dec(FLeaseFreeCount);
    end;
  finally
    FLeaseLock.Release;
  end;
  if Result = nil then
    Result := TTritonLease<T>.Create;
  Result.InitBorrow(Self, ASlot);
end;

function TTriton<T>.RecycleLease(ALease: TTritonLease<T>): Boolean;
var
  LSelfRef: ITriton<T>;
begin
  Result := False;
  if IsShuttingDown then
    Exit;
  // Hold the pool alive for the whole call. Clearing ALease.FOwnerRef below can
  // drop the pool's last reference; LSelfRef guarantees the pool is not freed
  // until this method returns (and after we stop touching Self / the free-list).
  LSelfRef := Self;
  try
    FLeaseLock.Acquire;
    try
      if IsShuttingDown or (FLeaseFreeCount >= FLeaseFreeCap) then
        Exit;
      ALease.FOwnerRef := nil;
      ALease.FSlot := nil;
      ALease.FReleased := 0;
      FLeaseFree.Push(ALease);
      Inc(FLeaseFreeCount);
      Result := True;
    finally
      FLeaseLock.Release;
    end;
  finally
    LSelfRef := nil;
  end;
end;

procedure TTriton<T>.DrainLeaseFreeList;
var
  LLease: TTritonLease<T>;
begin
  FLeaseLock.Acquire;
  try
    while FLeaseFree.Count > 0 do
    begin
      LLease := FLeaseFree.Pop;
      Dec(FLeaseFreeCount);
      LLease.Free;
    end;
  finally
    FLeaseLock.Release;
  end;
end;

constructor TTriton<T>.Create(const AAdapter: ITritonAdapter<T>;
  const AOptions: TTritonOptions);
begin
  inherited Create;
  FAdapter := AAdapter;
  FOptions := AOptions;
  FLock.Init;
  FIdleEvent := TTritonEvent.Create;
  FIdleSlots := TList<TTritonSlot<T>>.Create;
  FAllSlots := TObjectList<TTritonSlot<T>>.Create(False);
  FAcquireSamples := TList<Double>.Create;
  FHousekeeperStopEvent := nil;
  FHousekeeperThread := nil;
  FShuttingDown := 0;
  FCreatingCount := 0;
  FIdleCount := 0;
  FAcquireSampleSequence := 0;
  FAcquireSampleWriteIndex := 0;
  FLeaseFree := TStack<TTritonLease<T>>.Create;
  FLeaseLock.Init;
  FLeaseFreeCount := 0;
  FLeaseFreeCap := FOptions.MaxSize * 2;
  if FLeaseFreeCap < 32 then
    FLeaseFreeCap := 32;
  FReplenishGuard := 0;
  StartHousekeeper;
end;

function TTriton<T>.CreateReservedSlot: TTritonSlot<T>;
var
  LShouldCreate: Boolean;
  LShouldDestroy: Boolean;
  LCreatedCount: Int64;
  LInstance: T;
begin
  Result := nil;
  LShouldCreate := False;
  LShouldDestroy := False;

  FLock.Acquire;
  try
    if IsShuttingDown then
      Exit(nil);

    if (FOptions.MaxSize <= 0) or
       ((FCreatedCount + FCreatingCount) < FOptions.MaxSize) then
    begin
      Inc(FCreatingCount);
      LShouldCreate := True;
    end;
  finally
    FLock.Release;
  end;

  if not LShouldCreate then
    Exit(nil);

  LInstance := nil;
  try
    LInstance := FAdapter.CreateInstance;
    Result := TTritonSlot<T>.Create(LInstance);
    LInstance := nil;

    FLock.Acquire;
    try
      Dec(FCreatingCount);
      if IsShuttingDown then
        LShouldDestroy := True
      else
      begin
        FAllSlots.Add(Result);
        LCreatedCount := TInterlocked.Increment(FCreatedCount);
        if FOptions.MetricsEnabled then
          UpdatePeak(FPeakCreatedCount, LCreatedCount);
        Result.State := psReserved;
      end;
    finally
      FLock.Release;
    end;

    if LShouldDestroy then
    begin
      FAdapter.DestroyInstance(Result.Instance);
      Result.Free;
      Result := nil;
    end;
  except
    TInterlocked.Increment(FCreateFailureCount);
    EmitObservation(poCreateFailure, STritonObsCreateFailure);
    FLock.Acquire;
    try
      Dec(FCreatingCount);
    finally
      FLock.Release;
    end;

    if Assigned(LInstance) then
      FAdapter.DestroyInstance(LInstance);
    raise;
  end;
end;

destructor TTriton<T>.Destroy;
begin
  Shutdown;
  StopHousekeeper;
  FHousekeeperStopEvent.Free;
  FAcquireSamples.Free;
  FAllSlots.Free;
  FIdleSlots.Free;
  FIdleEvent.Free;
  DrainLeaseFreeList;
  FLeaseFree.Free;
  // FLock/FLeaseLock are records (TTritonSpinLock) — no Free needed
  inherited;
end;

procedure TTriton<T>.DestroySlot(ASlot: TTritonSlot<T>);
begin
  if not Assigned(ASlot) then
    Exit;

  ASlot.State := psDisposed;
  FLock.Acquire;
  try
    FAllSlots.Extract(ASlot);
  finally
    FLock.Release;
  end;

  FAdapter.DestroyInstance(ASlot.Instance);
  ASlot.Free;
  TInterlocked.Decrement(FCreatedCount);
end;

function TTriton<T>.IsShuttingDown: Boolean;
begin
  Result := TInterlocked.CompareExchange(FShuttingDown, 0, 0) <> 0;
end;

procedure TTriton<T>.UpdatePeak(var ATarget: Int64; const AValue: Int64);
var
  LCurrent: Int64;
begin
  repeat
    LCurrent := TInterlocked.Read(ATarget);
    if AValue <= LCurrent then
      Exit;
  until TInterlocked.CompareExchange(ATarget, AValue, LCurrent) = LCurrent;
end;

class procedure TTriton<T>.ValidateSetup(const AAdapter: ITritonAdapter<T>;
  const AOptions: TTritonOptions);
begin
  if not Assigned(AAdapter) then
    raise Exception.Create(STritonAdapterRequired);

  if AOptions.MaxSize <= 0 then
    raise Exception.Create(STritonMaxSizeRequired);

  if AOptions.MinSize < 0 then
    raise Exception.Create(STritonMinSizeNegative);

  if AOptions.MinSize > AOptions.MaxSize then
    raise Exception.Create(STritonMinSizeExceedsMax);

  if AOptions.MaxPendingWaiters < 0 then
    raise Exception.Create(STritonMaxWaitersNegative);
end;

function TTriton<T>.JitteredTimeoutMs(const ABaseMs: Cardinal;
  const ASalt: NativeInt; const AJitterMs: Cardinal): Cardinal;
var
  LWindow: Cardinal;
  LHash: UInt64;
  LJitter: Cardinal;
begin
  Result := ABaseMs;
  if (ABaseMs = 0) or (AJitterMs = 0) then
    Exit;

  LWindow := Min(AJitterMs, ABaseMs - 1);
  if LWindow = 0 then
    Exit;

  LHash := UInt64(ASalt);
  LHash := (LHash xor $9E3779B97F4A7C15) * $BF58476D1CE4E5B9;
  LJitter := Cardinal(LHash mod UInt64(LWindow + 1));
  Result := ABaseMs - LJitter;
  if Result = 0 then
    Result := 1;
end;

function TTriton<T>.EffectiveIdleJitterMs: Cardinal;
begin
  if FOptions.IdleTimeoutJitterMs = High(Cardinal) then
    Result := FOptions.ExpirationJitterMs
  else
    Result := FOptions.IdleTimeoutJitterMs;
end;

function TTriton<T>.ElapsedMilliseconds(const AStamp: Int64): UInt64;
var
  LNow: Int64;
begin
  if AStamp <= 0 then
    Exit(0);

  LNow := TStopwatch.GetTimeStamp;
  Result := UInt64(((LNow - AStamp) * 1000) div TStopwatch.Frequency);
end;

function TTriton<T>.CanQueueWaiter: Boolean;
begin
  Result := (FOptions.MaxPendingWaiters <= 0) or
    (TInterlocked.Read(FWaitingCount) < FOptions.MaxPendingWaiters);
end;

function TTriton<T>.IsSlotExpired(ASlot: TTritonSlot<T>): Boolean;
begin
  Result := Assigned(ASlot) and (FOptions.MaxLifetimeMs > 0) and
    (ElapsedMilliseconds(ASlot.CreatedStamp) >=
      JitteredTimeoutMs(FOptions.MaxLifetimeMs, SlotSalt(ASlot),
        FOptions.ExpirationJitterMs));
end;

procedure TTriton<T>.EvictIdle;
var
  LKept: TList<TTritonSlot<T>>;
  LKeepAlive: TList<TTritonSlot<T>>;
  LEvict: TList<TTritonSlot<T>>;
  LKeepAliveOk: TList<TTritonSlot<T>>;
  LSlot: TTritonSlot<T>;
  LStamp: Int64;
begin
  LKept := TList<TTritonSlot<T>>.Create;
  LKeepAlive := TList<TTritonSlot<T>>.Create;
  LEvict := TList<TTritonSlot<T>>.Create;
  LKeepAliveOk := TList<TTritonSlot<T>>.Create;
  try
    FLock.Acquire;
    try
      while FIdleSlots.Count > 0 do
      begin
        LSlot := FIdleSlots[Pred(FIdleSlots.Count)];
        FIdleSlots.Delete(Pred(FIdleSlots.Count));
        TInterlocked.Decrement(FIdleCount);
        if ShouldEvictSlot(LSlot) then
        begin
          LSlot.State := psEvicting;
          LEvict.Add(LSlot);
        end
        else if ShouldKeepAliveSlot(LSlot) then
        begin
          LSlot.State := psReserved;
          LKeepAlive.Add(LSlot);
        end
        else
          LKept.Add(LSlot);
      end;
    finally
      FLock.Release;
    end;

    for LSlot in LKeepAlive do
    begin
      if FAdapter.ValidateDeep(LSlot.Instance) then
      begin
        TInterlocked.Increment(FKeepAliveSuccessCount);
        LStamp := TStopwatch.GetTimeStamp;
        LSlot.LastKeepAliveStamp := LStamp;
        LKeepAliveOk.Add(LSlot);
      end
      else
      begin
        TInterlocked.Increment(FKeepAliveFailureCount);
        TInterlocked.Increment(FDiscardCount);
        TInterlocked.Increment(FDiscardByKeepAliveFailureCount);
        EmitObservation(poKeepAliveFailure, STritonObsKeepAliveFailure);
        LSlot.State := psEvicting;
        LEvict.Add(LSlot);
      end;
    end;

    FLock.Acquire;
    try
      for LSlot in LKept do
      begin
        LSlot.State := psIdle;
        PushIdleSlot(LSlot);
        TInterlocked.Increment(FIdleCount);
      end;

      for LSlot in LKeepAliveOk do
      begin
        LSlot.State := psIdle;
        PushIdleSlot(LSlot);
        TInterlocked.Increment(FIdleCount);
      end;
    finally
      FLock.Release;
    end;

    for LSlot in LEvict do
      DestroySlot(LSlot);
  finally
    LKeepAliveOk.Free;
    LEvict.Free;
    LKeepAlive.Free;
    LKept.Free;
  end;
end;

procedure TTriton<T>.PushIdleSlot(ASlot: TTritonSlot<T>);
begin
  FIdleSlots.Add(ASlot);
end;

class function TTriton<T>.New(const AAdapter: ITritonAdapter<T>;
  const AOptions: TTritonOptions): ITriton<T>;
begin
  ValidateSetup(AAdapter, AOptions);
  Result := Self.Create(AAdapter, AOptions);
end;

function TTriton<T>.Options: TTritonOptions;
begin
  Result := FOptions;
end;

procedure TTriton<T>.EmitObservation(const AKind: TTritonObservationKind;
  const ADetail: string);
var
  LCallback: TTritonObservationProc;
  LObservation: TTritonObservation;
begin
  LCallback := FOptions.OnObservation;
  if not Assigned(LCallback) then
    Exit;

  LObservation.Kind := AKind;
  LObservation.PoolName := FAdapter.Name;
  LObservation.Detail := ADetail;

  try
    LCallback(LObservation);
  except
    // Observabilidade nao deve quebrar o fluxo do pool.
  end;
end;

procedure TTriton<T>.StartHousekeeper;
var
  LIntervalMs: Cardinal;
begin
  LIntervalMs := FOptions.HousekeeperIntervalMs;
  if LIntervalMs = 0 then
    Exit;

  FHousekeeperStopEvent := TEvent.Create(nil, True, False, '');
  FHousekeeperThread := TThread.CreateAnonymousThread(
    procedure
    begin
      while not TThread.CurrentThread.CheckTerminated do
      begin
        if FHousekeeperStopEvent.WaitFor(LIntervalMs) = wrSignaled then
          Break;

        if IsShuttingDown then
          Break;

        try
          EvictIdle;
        except
          on E: Exception do
            EmitObservation(poHousekeeperFailure,
              Format(STritonObsHousekeeperFmt, [E.ClassName, E.Message]));
        end;
      end;
    end);
  FHousekeeperThread.FreeOnTerminate := False;
  FHousekeeperThread.Start;
end;

procedure TTriton<T>.StopHousekeeper;
begin
  if Assigned(FHousekeeperStopEvent) then
    FHousekeeperStopEvent.SetEvent;

  if Assigned(FHousekeeperThread) then
  begin
    FHousekeeperThread.Terminate;
    FHousekeeperThread.WaitFor;
    FHousekeeperThread.Free;
    FHousekeeperThread := nil;
  end;
end;

function TTriton<T>.SlotSalt(ASlot: TTritonSlot<T>): NativeInt;
begin
  if not Assigned(ASlot) then
    Exit(0);

  Result := NativeInt(ASlot);
  if Assigned(ASlot.Instance) then
    Result := Result xor NativeInt(ASlot.Instance);
end;

function TTriton<T>.ShouldEvictSlot(ASlot: TTritonSlot<T>): Boolean;
begin
  Result := Assigned(ASlot) and (FCreatedCount > FOptions.MinSize) and
    (IsSlotExpired(ASlot) or
    ((FOptions.IdleTimeoutMs > 0) and
     (ElapsedMilliseconds(ASlot.LastReleasedStamp) >=
       JitteredTimeoutMs(FOptions.IdleTimeoutMs,
         SlotSalt(ASlot) xor NativeInt($517CC1B7), EffectiveIdleJitterMs))));
end;

function TTriton<T>.ShouldKeepAliveSlot(ASlot: TTritonSlot<T>): Boolean;
begin
  Result := Assigned(ASlot) and
    (FOptions.KeepAliveIntervalMs > 0) and
    (not IsSlotExpired(ASlot)) and
    (ElapsedMilliseconds(ASlot.LastKeepAliveStamp) >=
      FOptions.KeepAliveIntervalMs);
end;

function TTriton<T>.RemainingTimeout(const AStartTick: Cardinal;
  const ATimeoutMs: Cardinal): Cardinal;
var
  LElapsed: Cardinal;
begin
  LElapsed := TThread.GetTickCount - AStartTick;
  if LElapsed >= ATimeoutMs then
    Exit(0);
  Result := ATimeoutMs - LElapsed;
end;

procedure TTriton<T>.RecordAcquireSample(const AMilliseconds: Double);
var
  LIndex: Integer;
begin
  if not FOptions.MetricsEnabled then
    Exit;

  FLock.Acquire;
  try
    if FAcquireSamples.Count < TritonMaxAcquireSampleCount then
      FAcquireSamples.Add(AMilliseconds)
    else
    begin
      LIndex := FAcquireSampleWriteIndex;
      FAcquireSamples[LIndex] := AMilliseconds;
      Inc(FAcquireSampleWriteIndex);
      if FAcquireSampleWriteIndex >= TritonMaxAcquireSampleCount then
        FAcquireSampleWriteIndex := 0;
    end;
  finally
    FLock.Release;
  end;
end;

procedure TTriton<T>.ReportLateLease(ASlot: TTritonSlot<T>;
  const ABorrowedStamp: Int64; const ADiscard: Boolean);
var
  LElapsedMs: UInt64;
  LAction: string;
  LMessage: string;
  LCallback: TTritonLeakDetectedProc;
begin
  if FOptions.LeakDetectionThresholdMs = 0 then
    Exit;

  LElapsedMs := ElapsedMilliseconds(ABorrowedStamp);
  if LElapsedMs < FOptions.LeakDetectionThresholdMs then
    Exit;

  TInterlocked.Increment(FLeakDetectedCount);

  if ADiscard then
    LAction := STritonLeakActionDiscard
  else
    LAction := STritonLeakActionRelease;

  LMessage := Format(STritonLeakFmt, [
      FAdapter.Name,
      LElapsedMs,
      FOptions.LeakDetectionThresholdMs,
      LAction,
      IntToHex(NativeUInt(ASlot), SizeOf(Pointer) * 2),
      IntToHex(NativeUInt(ASlot.Instance), SizeOf(Pointer) * 2)
    ]);

  EmitObservation(poLeakDetected, LMessage);

  LCallback := FOptions.OnLeakDetected;
  if not Assigned(LCallback) then
    Exit;

  try
    LCallback(LMessage);
  except
    // Leak detection nao deve quebrar o fechamento do lease.
  end;
end;

procedure TTriton<T>.ReleaseSlot(ASlot: TTritonSlot<T>; ADiscard: Boolean);
var
  LShouldRecycle: Boolean;
  LResetFailed: Boolean;
  LRecycleFailed: Boolean;
  LExpired: Boolean;
begin
  if not Assigned(ASlot) then
    Exit;

  TInterlocked.Decrement(FBorrowedCount);

  if ADiscard then
  begin
    TInterlocked.Increment(FDiscardCount);
    TInterlocked.Increment(FDiscardByCallerCount);
    DestroySlot(ASlot);
    WakeWaitingThreads;
    Exit;
  end;

  if IsShuttingDown or IsSlotExpired(ASlot) then
  begin
    TInterlocked.Increment(FDiscardCount);
    if IsShuttingDown then
      TInterlocked.Increment(FDiscardByShutdownCount)
    else
      TInterlocked.Increment(FDiscardByLifetimeCount);
    DestroySlot(ASlot);
    WakeWaitingThreads;
    Exit;
  end;

  LShouldRecycle := True;
  LResetFailed := False;
  LRecycleFailed := False;
  LExpired := False;
  if FOptions.ResetOnRelease then
  begin
    LShouldRecycle := FAdapter.ResetOnRelease(ASlot.Instance);
    if not LShouldRecycle then
    begin
      LResetFailed := True;
      TInterlocked.Increment(FResetFailureCount);
      EmitObservation(poResetFailure, STritonObsResetFailure);
    end;
  end;

  if LShouldRecycle then
  begin
    LShouldRecycle := FAdapter.CanRecycle(ASlot.Instance);
    if not LShouldRecycle then
    begin
      LRecycleFailed := True;
      EmitObservation(poRecycleFailure, STritonObsRecycleFailure);
    end;
  end;

  if LShouldRecycle then
  begin
    LShouldRecycle := not IsSlotExpired(ASlot);
    if not LShouldRecycle then
      LExpired := True;
  end;

  if LShouldRecycle then
    ReturnSlotToIdle(ASlot)
  else
  begin
    TInterlocked.Increment(FDiscardCount);
    if LResetFailed then
      TInterlocked.Increment(FDiscardByResetFailureCount)
    else if LRecycleFailed then
      TInterlocked.Increment(FDiscardByRecycleFailureCount)
    else if LExpired then
      TInterlocked.Increment(FDiscardByLifetimeCount);
    DestroySlot(ASlot);
    WakeWaitingThreads;
  end;
end;

procedure TTriton<T>.TriggerReplenish;
var
  LSelfRef: ITriton<T>;
begin
  // Fires when Acquire discovers a stale slot (server-side dropped it, e.g. an
  // idle-connection reaper): the caller only needed one good connection and
  // already got it via the normal discard-and-retry loop, but if one slot was
  // stale the rest of the idle pool likely is too. Proactively re-warm the
  // pool on a background thread instead of leaving every other slot to be
  // discovered — and paid for — one Acquire at a time by unrelated callers.
  //
  // FReplenishGuard debounces concurrent triggers: if the whole pool went
  // stale at once, many threads hit ValidateOnAcquire failures around the
  // same time and would otherwise all spawn overlapping replenish runs.
  if IsShuttingDown or (FOptions.MinSize <= 0) then
    Exit;

  if TInterlocked.CompareExchange(FReplenishGuard, 1, 0) <> 0 then
    Exit;

  // Holds the pool alive for the thread's lifetime, independent of whether
  // the triggering caller's own reference is still around by the time it runs.
  LSelfRef := Self;
  with TThread.CreateAnonymousThread(
    procedure
    begin
      try
        if not IsShuttingDown then
        try
          WarmUp(FOptions.MinSize);
        except
          on E: Exception do
            EmitObservation(poHousekeeperFailure,
              Format(STritonObsReplenishFailureFmt, [E.ClassName, E.Message]));
        end;
      finally
        TInterlocked.Exchange(FReplenishGuard, 0);
        LSelfRef := nil;
      end;
    end) do
  begin
    FreeOnTerminate := True;
    Start;
  end;
end;

function TTriton<T>.TryPopIdleSlot(out ASlot: TTritonSlot<T>): Boolean;
var
  LIndex: Integer;
begin
  Result := False;
  ASlot := nil;

  FLock.Acquire;
  try
    if FIdleSlots.Count = 0 then
      Exit(False);

    if FOptions.IdleReusePolicy = irpLIFO then
      LIndex := Pred(FIdleSlots.Count)
    else
      LIndex := 0;

    ASlot := FIdleSlots[LIndex];
    FIdleSlots.Delete(LIndex);
    TInterlocked.Decrement(FIdleCount);
    ASlot.State := psReserved;
    Result := True;
  finally
    FLock.Release;
  end;
end;

procedure TTriton<T>.ReturnSlotToIdle(ASlot: TTritonSlot<T>);
var
  LShouldWakeWaiter: Boolean;
  LStamp: Int64;
begin
  ASlot.State := psIdle;
  // These stamps drive idle-eviction / keep-alive / lifetime only. When none of
  // those are enabled nothing ever reads them, so skip the clock read.
  if (FOptions.IdleTimeoutMs > 0) or (FOptions.KeepAliveIntervalMs > 0) or
     (FOptions.MaxLifetimeMs > 0) then
  begin
    LStamp := TStopwatch.GetTimeStamp;
    ASlot.LastReleasedStamp := LStamp;
    ASlot.LastKeepAliveStamp := LStamp;
  end;
  FLock.Acquire;
  try
    PushIdleSlot(ASlot);
    TInterlocked.Increment(FIdleCount);
    LShouldWakeWaiter := TInterlocked.Read(FWaitingCount) > 0;
  finally
    FLock.Release;
  end;

  if LShouldWakeWaiter then
    FIdleEvent.Signal;
end;

function TTriton<T>.Snapshot: TTritonMetricsSnapshot;
var
  LSamples: TArray<Double>;
  LSum: Double;
  LIndex: Integer;
begin
  Result.CreatedCount := TInterlocked.Read(FCreatedCount);
  Result.BorrowedCount := TInterlocked.Read(FBorrowedCount);
  Result.WaitingCount := TInterlocked.Read(FWaitingCount);
  Result.PeakCreatedCount := TInterlocked.Read(FPeakCreatedCount);
  Result.PeakBorrowedCount := TInterlocked.Read(FPeakBorrowedCount);
  Result.PeakWaitingCount := TInterlocked.Read(FPeakWaitingCount);
  Result.AcquireSuccessCount := TInterlocked.Read(FAcquireSuccessCount);
  Result.AcquireTimeoutCount := TInterlocked.Read(FAcquireTimeoutCount);
  Result.AcquireRejectedCount := TInterlocked.Read(FAcquireRejectedCount);
  Result.CreateFailureCount := TInterlocked.Read(FCreateFailureCount);
  Result.LeakDetectedCount := TInterlocked.Read(FLeakDetectedCount);
  Result.KeepAliveSuccessCount := TInterlocked.Read(FKeepAliveSuccessCount);
  Result.KeepAliveFailureCount := TInterlocked.Read(FKeepAliveFailureCount);
  Result.DiscardCount := TInterlocked.Read(FDiscardCount);
  Result.DiscardByCallerCount := TInterlocked.Read(FDiscardByCallerCount);
  Result.DiscardByShutdownCount := TInterlocked.Read(FDiscardByShutdownCount);
  Result.DiscardByLifetimeCount := TInterlocked.Read(FDiscardByLifetimeCount);
  Result.DiscardByValidationCount := TInterlocked.Read(FDiscardByValidationCount);
  Result.DiscardByResetFailureCount := TInterlocked.Read(FDiscardByResetFailureCount);
  Result.DiscardByRecycleFailureCount := TInterlocked.Read(FDiscardByRecycleFailureCount);
  Result.DiscardByKeepAliveFailureCount := TInterlocked.Read(FDiscardByKeepAliveFailureCount);
  Result.ValidationFailureCount := TInterlocked.Read(FValidationFailureCount);
  Result.ResetFailureCount := TInterlocked.Read(FResetFailureCount);
  Result.IdleCount := TInterlocked.Read(FIdleCount);

  FLock.Acquire;
  try
    LSamples := FAcquireSamples.ToArray;
  finally
    FLock.Release;
  end;

  TArray.Sort<Double>(LSamples);
  LSum := 0;
  for LIndex := 0 to Pred(Length(LSamples)) do
    LSum := LSum + LSamples[LIndex];

  if Length(LSamples) > 0 then
  begin
    Result.AverageAcquireMs := LSum / Length(LSamples);
    Result.P95AcquireMs := LSamples[EnsureRange(Ceil(Length(LSamples) * 0.95) - 1, 0, High(LSamples))];
    Result.P99AcquireMs := LSamples[EnsureRange(Ceil(Length(LSamples) * 0.99) - 1, 0, High(LSamples))];
  end
  else
  begin
    Result.AverageAcquireMs := 0;
    Result.P95AcquireMs := 0;
    Result.P99AcquireMs := 0;
  end;
end;

procedure TTriton<T>.Shutdown;
var
  LSlot: TTritonSlot<T>;
  LIdleSnapshot: TArray<TTritonSlot<T>>;
begin
  if TInterlocked.CompareExchange(FShuttingDown, 1, 0) <> 0 then
    Exit;

  StopHousekeeper;

  FLock.Acquire;
  try
    SetLength(LIdleSnapshot, FIdleSlots.Count);
    while FIdleSlots.Count > 0 do
    begin
      LSlot := FIdleSlots[Pred(FIdleSlots.Count)];
      FIdleSlots.Delete(Pred(FIdleSlots.Count));
      TInterlocked.Decrement(FIdleCount);
      LSlot.State := psEvicting;
      LIdleSnapshot[Length(LIdleSnapshot) - FIdleSlots.Count - 1] := LSlot;
    end;
  finally
    FLock.Release;
  end;

  WakeWaitingThreads;

  for LSlot in LIdleSnapshot do
    DestroySlot(LSlot);
end;

function TTriton<T>.TryAcquire(out ALease: ITritonLease<T>): Boolean;
begin
  Result := TryAcquire(FOptions.AcquireTimeoutMs, ALease);
end;

function TTriton<T>.TryAcquire(ATimeoutMs: Cardinal;
  out ALease: ITritonLease<T>): Boolean;
var
  LAcquireWatch: TStopwatch;
  LBorrowedCount: Int64;
  LCaptureSample: Boolean;
  LStartTick: Cardinal;
  LRemaining: Cardinal;
  LWaitResult: TWaitResult;
  LWaitingCount: Int64;
  LSlot: TTritonSlot<T>;
begin
  Result := False;
  ALease := nil;

  if IsShuttingDown then
    Exit(False);

  LStartTick := TThread.GetTickCount;
  LCaptureSample := FOptions.MetricsEnabled and
    ((TInterlocked.Increment(FAcquireSampleSequence) and
      (TritonAcquireSampleStride - 1)) = 0);
  if LCaptureSample then
    LAcquireWatch := TStopwatch.StartNew;
  while True do
  begin
    if IsShuttingDown then
      Exit(False);

    LSlot := nil;
    if (TInterlocked.Read(FIdleCount) > 0) and TryPopIdleSlot(LSlot) then
    begin
      if IsSlotExpired(LSlot) then
      begin
        LSlot.State := psEvicting;
        DestroySlot(LSlot);
        Continue;
      end;
    end
    else
      LSlot := CreateReservedSlot;

    if Assigned(LSlot) then
    begin
      if FOptions.ValidateOnAcquire and
         (not FAdapter.ValidateOnAcquire(LSlot.Instance)) then
      begin
        TInterlocked.Increment(FValidationFailureCount);
        TInterlocked.Increment(FDiscardCount);
        TInterlocked.Increment(FDiscardByValidationCount);
        EmitObservation(poValidationFailure, STritonObsValidationFailed);
        DestroySlot(LSlot);
        TriggerReplenish;
        LRemaining := RemainingTimeout(LStartTick, ATimeoutMs);
        if LRemaining = 0 then
        begin
          TInterlocked.Increment(FAcquireTimeoutCount);
          EmitObservation(poAcquireTimeout, STritonObsTimeoutValidation);
          Exit(False);
        end;
        Continue;
      end;

      LSlot.State := psBorrowed;
      LBorrowedCount := TInterlocked.Increment(FBorrowedCount);
      if FOptions.MetricsEnabled then
      begin
        UpdatePeak(FPeakBorrowedCount, LBorrowedCount);
        TInterlocked.Increment(FAcquireSuccessCount);
      end;
      if LCaptureSample then
        RecordAcquireSample(LAcquireWatch.Elapsed.TotalMilliseconds);
      ALease := AcquireLease(LSlot);
      Exit(True);
    end;

    LRemaining := RemainingTimeout(LStartTick, ATimeoutMs);
    if LRemaining = 0 then
    begin
      TInterlocked.Increment(FAcquireTimeoutCount);
      EmitObservation(poAcquireTimeout, STritonObsTimeoutNoSlot);
      Exit(False);
    end;

    if not CanQueueWaiter then
    begin
      TInterlocked.Increment(FAcquireRejectedCount);
      EmitObservation(poAcquireRejected, STritonObsWaiterRejected);
      Exit(False);
    end;

    LWaitingCount := TInterlocked.Increment(FWaitingCount);
    if FOptions.MetricsEnabled then
      UpdatePeak(FPeakWaitingCount, LWaitingCount);
    try
      LWaitResult := FIdleEvent.WaitFor(LRemaining);
    finally
      TInterlocked.Decrement(FWaitingCount);
    end;

    if LWaitResult <> wrSignaled then
    begin
      TInterlocked.Increment(FAcquireTimeoutCount);
      EmitObservation(poAcquireTimeout, STritonObsTimeoutSemaphore);
      Exit(False);
    end;

    if not TryPopIdleSlot(LSlot) then
      Continue;

    if IsSlotExpired(LSlot) then
    begin
      LSlot.State := psEvicting;
      DestroySlot(LSlot);
      Continue;
    end;

    if FOptions.ValidateOnAcquire and
       (not FAdapter.ValidateOnAcquire(LSlot.Instance)) then
    begin
      TInterlocked.Increment(FValidationFailureCount);
      TInterlocked.Increment(FDiscardCount);
      TInterlocked.Increment(FDiscardByValidationCount);
      EmitObservation(poValidationFailure, STritonObsValidationFailed);
      DestroySlot(LSlot);
      TriggerReplenish;
      LRemaining := RemainingTimeout(LStartTick, ATimeoutMs);
      if LRemaining = 0 then
      begin
        TInterlocked.Increment(FAcquireTimeoutCount);
        EmitObservation(poAcquireTimeout, STritonObsTimeoutValidation);
        Exit(False);
      end;
      Continue;
    end;

    LSlot.State := psBorrowed;
    LBorrowedCount := TInterlocked.Increment(FBorrowedCount);
    if FOptions.MetricsEnabled then
    begin
      UpdatePeak(FPeakBorrowedCount, LBorrowedCount);
      TInterlocked.Increment(FAcquireSuccessCount);
    end;
    if LCaptureSample then
      RecordAcquireSample(LAcquireWatch.Elapsed.TotalMilliseconds);
    ALease := AcquireLease(LSlot);
    Exit(True);
  end;
end;

procedure TTriton<T>.WarmUp(ACount: Integer);
var
  LIndex: Integer;
  LTargetCount: Integer;
  LLease: ITritonLease<T>;
  LLeases: TList<ITritonLease<T>>;
begin
  LTargetCount := ACount;
  if (FOptions.MaxSize > 0) and (LTargetCount > FOptions.MaxSize) then
    LTargetCount := FOptions.MaxSize;

  LLeases := TList<ITritonLease<T>>.Create;
  try
    for LIndex := 1 to LTargetCount do
    begin
      // A zero timeout here would make TryAcquire give up the instant it hits
      // ONE stale idle slot (RemainingTimeout(_, 0) is always 0 — see the
      // validation-failure branch), aborting warmup after replacing none of
      // the rest. Use AcquireTimeoutMs so a validation failure gets the same
      // real budget to discard-and-recreate a fresh connection that a normal
      // Acquire call would get; WarmUp still never blocks waiting on OTHER
      // threads' borrowed connections, since nothing here queues a waiter for
      // a slot someone else holds — it only competes for creation headroom.
      if not TryAcquire(FOptions.AcquireTimeoutMs, LLease) then
        Break;
      LLeases.Add(LLease);
    end;

    for LLease in LLeases do
      LLease.Release;
  finally
    LLeases.Free;
  end;
end;

procedure TTriton<T>.WakeWaitingThreads;
var
  LWaiting: Integer;
begin
  LWaiting := TInterlocked.Read(FWaitingCount);
  if LWaiting > 0 then
    FIdleEvent.SignalAll(LWaiting);
end;

end.
