unit Triton.Core.Sync;

// #1, #2, #3, #5: High-performance synchronization primitives for Triton.
//
// TTritonSpinLock — adaptive spinlock with OS fallback (#2, #5)
//   CAS spin for ~32 iterations, then OS wait (futex on Linux, SwitchToThread on Windows).
//   Replaces TCriticalSection for short critical sections (idle list push/pop).
//
// TTritonEvent — lightweight event (#1)
//   futex on Linux, TEvent on Windows.
//   Replaces TSemaphore for thread wake/sleep in Acquire wait path.
//
// TLockFreeStack<T> — lock-free LIFO stack (#3)
//   CAS push/pop with ABA protection via generation counter.
//   Replaces TList<TTritonSlot> + FLock for the idle slot list.

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs;

type
  TTritonSpinLock = record
  private
    FState: Integer; // 0 = unlocked, 1 = locked
  public
    procedure Init;
    procedure Acquire;
    procedure Release;
  end;

  TTritonEvent = class
  private
    {$IFDEF MSWINDOWS}
    FEvent: TEvent;
    {$ELSE}
    FFutexWord: Integer; // 0 = no waiters, 1 = has waiters
    {$ENDIF}
  public
    constructor Create;
    destructor Destroy; override;
    function WaitFor(ATimeoutMs: Cardinal): TWaitResult;
    procedure Signal;
    procedure SignalAll;
  end;

  // Lock-free LIFO stack node
  PLockFreeNode = ^TLockFreeNode;
  TLockFreeNode = record
    Next: PLockFreeNode;
    Data: Pointer;
  end;

  // Lock-free stack with ABA protection via 64-bit tagged pointer
  TLockFreeStack = record
  private
    FHead: Int64; // packed: low 48 bits = pointer, high 16 bits = generation
    class function Pack(ANode: PLockFreeNode; AGen: Word): Int64; static;
    class procedure Unpack(AValue: Int64; out ANode: PLockFreeNode; out AGen: Word); static;
  public
    procedure Init;
    procedure Push(ANode: PLockFreeNode);
    function Pop: PLockFreeNode;
    function IsEmpty: Boolean;
  end;

implementation

{$IFDEF LINUX}
uses
  Posix.Errno;

const
  SYS_FUTEX = 202; // x86_64
  FUTEX_WAIT = 0;
  FUTEX_WAKE = 1;
  FUTEX_PRIVATE_FLAG = 128;

function _syscall(ANumber: NativeInt; AArg1: Pointer; AArg2, AArg3: Integer;
  AArg4: Pointer): NativeInt; cdecl;
  external 'libc.so.6' name 'syscall';

function futex_wait(AAddr: PInteger; AExpected: Integer; ATimeoutMs: Cardinal): Integer;
var
  LTs: record
    tv_sec: Int64;
    tv_nsec: Int64;
  end;
  LTsPtr: Pointer;
begin
  if ATimeoutMs = INFINITE then
    LTsPtr := nil
  else
  begin
    LTs.tv_sec := ATimeoutMs div 1000;
    LTs.tv_nsec := (ATimeoutMs mod 1000) * 1000000;
    LTsPtr := @LTs;
  end;
  Result := Integer(_syscall(SYS_FUTEX, AAddr,
    FUTEX_WAIT or FUTEX_PRIVATE_FLAG, AExpected, LTsPtr));
end;

function futex_wake(AAddr: PInteger; ACount: Integer): Integer;
begin
  Result := Integer(_syscall(SYS_FUTEX, AAddr,
    FUTEX_WAKE or FUTEX_PRIVATE_FLAG, ACount, nil));
end;
{$ENDIF}

const
  CSpinCount = 32;

// =========================================================================
// TTritonSpinLock
// =========================================================================

procedure TTritonSpinLock.Init;
begin
  FState := 0;
end;

procedure TTritonSpinLock.Acquire;
var
  I: Integer;
begin
  // Fast path: uncontended CAS
  if TInterlocked.CompareExchange(FState, 1, 0) = 0 then
    Exit;

  // Spin phase
  for I := 1 to CSpinCount do
  begin
    if TInterlocked.CompareExchange(FState, 1, 0) = 0 then
      Exit;
    // Yield hint to CPU (pause instruction equivalent)
    TThread.SpinWait(1);
  end;

  // OS fallback — avoid burning CPU
  while TInterlocked.CompareExchange(FState, 1, 0) <> 0 do
  begin
    {$IFDEF LINUX}
    futex_wait(@FState, 1, 1); // sleep 1ms max, re-check
    {$ELSE}
    TThread.Yield;
    {$ENDIF}
  end;
end;

procedure TTritonSpinLock.Release;
begin
  TInterlocked.Exchange(FState, 0);
  {$IFDEF LINUX}
  futex_wake(@FState, 1);
  {$ENDIF}
end;

// =========================================================================
// TTritonEvent
// =========================================================================

constructor TTritonEvent.Create;
begin
  inherited Create;
  {$IFDEF MSWINDOWS}
  FEvent := TEvent.Create(nil, False, False, '');
  {$ELSE}
  FFutexWord := 0;
  {$ENDIF}
end;

destructor TTritonEvent.Destroy;
begin
  {$IFDEF MSWINDOWS}
  FreeAndNil(FEvent);
  {$ENDIF}
  inherited Destroy;
end;

function TTritonEvent.WaitFor(ATimeoutMs: Cardinal): TWaitResult;
begin
  {$IFDEF MSWINDOWS}
  Result := FEvent.WaitFor(ATimeoutMs);
  {$ELSE}
  TInterlocked.Exchange(FFutexWord, 0);
  if futex_wait(@FFutexWord, 0, ATimeoutMs) = 0 then
    Result := wrSignaled
  else if GetLastError = ETIMEDOUT then
    Result := wrTimeout
  else if FFutexWord <> 0 then
    Result := wrSignaled
  else
    Result := wrTimeout;
  {$ENDIF}
end;

procedure TTritonEvent.Signal;
begin
  {$IFDEF MSWINDOWS}
  FEvent.SetEvent;
  {$ELSE}
  TInterlocked.Exchange(FFutexWord, 1);
  futex_wake(@FFutexWord, 1);
  {$ENDIF}
end;

procedure TTritonEvent.SignalAll;
begin
  {$IFDEF MSWINDOWS}
  FEvent.SetEvent;
  {$ELSE}
  TInterlocked.Exchange(FFutexWord, 1);
  futex_wake(@FFutexWord, MaxInt);
  {$ENDIF}
end;

// =========================================================================
// TLockFreeStack
// =========================================================================

class function TLockFreeStack.Pack(ANode: PLockFreeNode; AGen: Word): Int64;
begin
  Result := Int64(NativeUInt(ANode)) or (Int64(AGen) shl 48);
end;

class procedure TLockFreeStack.Unpack(AValue: Int64; out ANode: PLockFreeNode;
  out AGen: Word);
begin
  ANode := PLockFreeNode(NativeUInt(AValue and $0000FFFFFFFFFFFF));
  AGen := Word((AValue shr 48) and $FFFF);
end;

procedure TLockFreeStack.Init;
begin
  FHead := 0;
end;

procedure TLockFreeStack.Push(ANode: PLockFreeNode);
var
  LOld: Int64;
  LOldNode: PLockFreeNode;
  LOldGen: Word;
begin
  repeat
    LOld := TInterlocked.Read(FHead);
    Unpack(LOld, LOldNode, LOldGen);
    ANode^.Next := LOldNode;
  until TInterlocked.CompareExchange(FHead, Pack(ANode, LOldGen + 1), LOld) = LOld;
end;

function TLockFreeStack.Pop: PLockFreeNode;
var
  LOld: Int64;
  LOldNode: PLockFreeNode;
  LOldGen: Word;
begin
  repeat
    LOld := TInterlocked.Read(FHead);
    Unpack(LOld, LOldNode, LOldGen);
    if LOldNode = nil then
      Exit(nil);
  until TInterlocked.CompareExchange(FHead,
    Pack(LOldNode^.Next, LOldGen + 1), LOld) = LOld;
  Result := LOldNode;
end;

function TLockFreeStack.IsEmpty: Boolean;
var
  LNode: PLockFreeNode;
  LGen: Word;
begin
  Unpack(TInterlocked.Read(FHead), LNode, LGen);
  Result := LNode = nil;
end;

end.
