program Triton.Benchmark.PoolLatency;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs,
  System.Diagnostics,
  System.Math,
  System.Generics.Collections,
  System.Generics.Defaults,
  Triton.Core.Interfaces,
  Triton.Core.Options,
  Triton.Core.Types,
  Triton.Core,
  Triton.Adapter.Interfaces;

// ==========================================================================
// Fake resource — simulates a DB connection with zero I/O cost.
// This isolates pool overhead from actual DB latency.
// ==========================================================================

type
  TFakeConnection = class
  private
    FId: Integer;
  public
    constructor Create(AId: Integer);
    property Id: Integer read FId;
  end;

  TFakeAdapter = class(TInterfacedObject, ITritonAdapter<TFakeConnection>)
  private
    FNextId: Integer;
    FCreateDelayMs: Integer;
  public
    constructor Create(ACreateDelayMs: Integer = 0);
    function Name: string;
    function CreateInstance: TFakeConnection;
    procedure DestroyInstance(AInstance: TFakeConnection);
    function ValidateOnAcquire(AInstance: TFakeConnection): Boolean;
    function ValidateDeep(AInstance: TFakeConnection): Boolean;
    function ResetOnRelease(AInstance: TFakeConnection): Boolean;
    function CanRecycle(AInstance: TFakeConnection): Boolean;
  end;

constructor TFakeConnection.Create(AId: Integer);
begin
  inherited Create;
  FId := AId;
end;

constructor TFakeAdapter.Create(ACreateDelayMs: Integer);
begin
  inherited Create;
  FNextId := 0;
  FCreateDelayMs := ACreateDelayMs;
end;

function TFakeAdapter.Name: string;
begin
  Result := 'fake';
end;

function TFakeAdapter.CreateInstance: TFakeConnection;
begin
  if FCreateDelayMs > 0 then
    Sleep(FCreateDelayMs);
  Inc(FNextId);
  Result := TFakeConnection.Create(FNextId);
end;

procedure TFakeAdapter.DestroyInstance(AInstance: TFakeConnection);
begin
  AInstance.Free;
end;

function TFakeAdapter.ValidateOnAcquire(AInstance: TFakeConnection): Boolean;
begin
  Result := Assigned(AInstance);
end;

function TFakeAdapter.ValidateDeep(AInstance: TFakeConnection): Boolean;
begin
  Result := Assigned(AInstance);
end;

function TFakeAdapter.ResetOnRelease(AInstance: TFakeConnection): Boolean;
begin
  Result := True;
end;

function TFakeAdapter.CanRecycle(AInstance: TFakeConnection): Boolean;
begin
  Result := True;
end;

// ==========================================================================
// Benchmark runner
// ==========================================================================

type
  TLatencyArray = array of Int64;

procedure RunBenchmark(const ALabel: string; AThreadCount, AOpsPerThread,
  APoolSize: Integer; AValidateOnAcquire: Boolean);
var
  LPool: ITriton<TFakeConnection>;
  LOpts: TTritonOptions;
  LThreads: array of TThread;
  LAllLatencies: array of TLatencyArray;
  LGate: TEvent;
  LErrors: Integer;
  LSW: TStopwatch;
  I, J: Integer;
  LTotal: Integer;
  LCombined: TLatencyArray;
  LPos: Integer;
  LSnap: TTritonMetricsSnapshot;
  LP50, LP95, LP99, LMin, LMax, LSum: Int64;
begin
  LOpts := DefaultTritonOptions;
  LOpts.MinSize := APoolSize;
  LOpts.MaxSize := APoolSize;
  LOpts.AcquireTimeoutMs := 10000;
  LOpts.IdleTimeoutMs := 0;
  LOpts.ValidateOnAcquire := AValidateOnAcquire;
  LOpts.ResetOnRelease := False;
  LOpts.MetricsEnabled := True;
  LOpts.IdleReusePolicy := irpLIFO;
  LOpts.MaxPendingWaiters := AThreadCount;

  LPool := TTriton<TFakeConnection>.New(TFakeAdapter.Create(0), LOpts);
  LPool.WarmUp(APoolSize);

  SetLength(LThreads, AThreadCount);
  SetLength(LAllLatencies, AThreadCount);
  LErrors := 0;
  LGate := TEvent.Create(nil, True, False, '');
  try
    for I := 0 to AThreadCount - 1 do
    begin
      SetLength(LAllLatencies[I], AOpsPerThread);
      LThreads[I] := TThread.CreateAnonymousThread(
        procedure
        var
          LIdx, LTid: Integer;
          LLease: ITritonLease<TFakeConnection>;
          LSw2: TStopwatch;
        begin
          LTid := TThread.Current.ThreadID;
          LGate.WaitFor(INFINITE);
          for LIdx := 0 to AOpsPerThread - 1 do
          begin
            LSw2 := TStopwatch.StartNew;
            if LPool.TryAcquire(10000, LLease) then
            begin
              // Simulate minimal work — just touch the resource
              if LLease.Instance.Id > 0 then;
              LLease.Release;
              LSw2.Stop;
              LAllLatencies[TThread.Current.ThreadID mod AThreadCount][LIdx] := LSw2.Elapsed.Ticks;
            end
            else
            begin
              TInterlocked.Increment(LErrors);
              LSw2.Stop;
              LAllLatencies[TThread.Current.ThreadID mod AThreadCount][LIdx] := LSw2.Elapsed.Ticks;
            end;
          end;
        end);
      LThreads[I].FreeOnTerminate := False;
      LThreads[I].Start;
    end;

    Sleep(100);
    LSW := TStopwatch.StartNew;
    LGate.SetEvent;

    for I := 0 to AThreadCount - 1 do
    begin
      LThreads[I].WaitFor;
      LThreads[I].Free;
    end;
    LSW.Stop;
  finally
    LGate.Free;
  end;

  LTotal := AThreadCount * AOpsPerThread;
  SetLength(LCombined, LTotal);
  LPos := 0;
  for I := 0 to AThreadCount - 1 do
    for J := 0 to AOpsPerThread - 1 do
    begin
      LCombined[LPos] := LAllLatencies[I][J];
      Inc(LPos);
    end;

  // Sort for percentiles
  TArray.Sort<Int64>(LCombined);

  LMin := LCombined[0];
  LMax := LCombined[LTotal - 1];
  LP50 := LCombined[LTotal div 2];
  LP95 := LCombined[Trunc(LTotal * 0.95)];
  LP99 := LCombined[Trunc(LTotal * 0.99)];
  LSum := 0;
  for I := 0 to LTotal - 1 do
    Inc(LSum, LCombined[I]);

  LSnap := LPool.Snapshot;

  WriteLn('');
  WriteLn('=== ', ALabel, ' ===');
  WriteLn(Format('  Threads: %d | Ops/thread: %d | Pool size: %d | Validate: %s',
    [AThreadCount, AOpsPerThread, APoolSize, BoolToStr(AValidateOnAcquire, True)]));
  WriteLn(Format('  Total ops: %d | Errors: %d | Duration: %dms',
    [LTotal, LErrors, LSW.ElapsedMilliseconds]));
  WriteLn(Format('  Ops/sec: %s',
    [FormatFloat('#,##0', LTotal / (LSW.ElapsedMilliseconds / 1000))]));
  WriteLn(Format('  Latency (ticks) — min: %d | p50: %d | p95: %d | p99: %d | max: %d | avg: %d',
    [LMin, LP50, LP95, LP99, LMax, LSum div LTotal]));
  WriteLn(Format('  Latency (us)    — min: %.1f | p50: %.1f | p95: %.1f | p99: %.1f | max: %.1f',
    [LMin / TStopwatch.Frequency * 1000000,
     LP50 / TStopwatch.Frequency * 1000000,
     LP95 / TStopwatch.Frequency * 1000000,
     LP99 / TStopwatch.Frequency * 1000000,
     LMax / TStopwatch.Frequency * 1000000]));
  WriteLn(Format('  Pool — created: %d | borrowed: %d | peak: %d | timeouts: %d | discards: %d',
    [LSnap.CreatedCount, LSnap.BorrowedCount, LSnap.PeakBorrowedCount,
     LSnap.AcquireTimeoutCount, LSnap.DiscardCount]));

  LPool.Shutdown;
end;

// ==========================================================================
// Main
// ==========================================================================

begin
  try
    WriteLn('Triton Pool Latency Benchmark');
    WriteLn('Fake resource (zero I/O) — measures pure pool overhead');
    WriteLn('TStopwatch frequency: ', TStopwatch.Frequency, ' ticks/sec');
    WriteLn('');

    // Scenario 1: No contention — pool size >= threads
    RunBenchmark('No contention (16 threads, pool=16)',
      16, 100000, 16, False);

    // Scenario 2: Low contention — pool size = threads/2
    RunBenchmark('Low contention (16 threads, pool=8)',
      16, 100000, 8, False);

    // Scenario 3: High contention — pool size << threads (like 500 VUs, 50 conns)
    RunBenchmark('High contention (64 threads, pool=8)',
      64, 50000, 8, False);

    // Scenario 4: Extreme contention
    RunBenchmark('Extreme contention (128 threads, pool=4)',
      128, 10000, 4, False);

    // Scenario 5: With validation
    RunBenchmark('High contention + validate (64 threads, pool=8)',
      64, 50000, 8, True);

    WriteLn('');
    WriteLn('Done. Press Enter to exit.');
    ReadLn;
  except
    on E: Exception do
      WriteLn('ERROR: ', E.ClassName, ': ', E.Message);
  end;
end.
