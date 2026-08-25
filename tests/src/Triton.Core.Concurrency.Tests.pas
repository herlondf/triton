unit Triton.Core.Concurrency.Tests;

interface

uses
  DUnitX.TestFramework;

type
  {$M+}
  [TestFixture]
  TTritonCoreConcurrencyTests = class
  public
    [Test]
    procedure ConcurrentAcquireRelease_RespectsMaxSizeAndFinishesClean;
    [Test]
    procedure ShortSoak_MaintainsCountersAndAvoidsTimeouts;
    [Test]
    procedure Shutdown_WakesAllWaitersPromptlyInsteadOfOnlyOne;
  end;
  {$M-}

implementation

uses
  System.SysUtils,
  System.Classes,
  System.Threading,
  System.SyncObjs,
  System.Diagnostics,
  Triton.Core,
  Triton.Core.Interfaces,
  Triton.Core.Options,
  Triton.Core.Types,
  Triton.Tests.Fakes;

procedure TTritonCoreConcurrencyTests.ConcurrentAcquireRelease_RespectsMaxSizeAndFinishesClean;
const
  ThreadCount = 8;
  IterationsPerThread = 100;
  MaxPoolSize = 4;
var
  LAdapter: TTritonTestAdapter;
  LOptions: TTritonOptions;
  LPool: ITriton<TTritonTestResource>;
  LErrors: Integer;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := MaxPoolSize;
  LOptions.AcquireTimeoutMs := 5000;
  LPool := TTriton<TTritonTestResource>.New(LAdapter, LOptions);
  LErrors := 0;

  TParallel.For(0, ThreadCount - 1,
    procedure(AThreadIndex: Integer)
    var
      LIndex: Integer;
      LLease: ITritonLease<TTritonTestResource>;
    begin
      for LIndex := 1 to IterationsPerThread do
      begin
        LLease := nil;
        try
          LLease := LPool.Acquire;
          Sleep(1);
          LLease.Release;
        except
          on Exception do
          begin
            TInterlocked.Increment(LErrors);
            if Assigned(LLease) then
              LLease.Discard;
          end;
        end;
      end;
    end);

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(0, LErrors);
  Assert.IsTrue(LSnapshot.CreatedCount <= MaxPoolSize);
  Assert.AreEqual(0, Integer(LSnapshot.BorrowedCount));
  Assert.AreEqual(ThreadCount * IterationsPerThread,
    Integer(LSnapshot.AcquireSuccessCount));
end;

procedure TTritonCoreConcurrencyTests.ShortSoak_MaintainsCountersAndAvoidsTimeouts;
const
  ThreadCount = 12;
  IterationsPerThread = 200;
  MaxPoolSize = 4;
var
  LAdapter: TTritonTestAdapter;
  LOptions: TTritonOptions;
  LPool: ITriton<TTritonTestResource>;
  LErrors: Integer;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := MaxPoolSize;
  LOptions.AcquireTimeoutMs := 2000;
  LPool := TTriton<TTritonTestResource>.New(LAdapter, LOptions);
  LErrors := 0;

  TParallel.For(0, ThreadCount - 1,
    procedure(AThreadIndex: Integer)
    var
      LIndex: Integer;
      LLease: ITritonLease<TTritonTestResource>;
    begin
      for LIndex := 1 to IterationsPerThread do
      begin
        LLease := nil;
        try
          LLease := LPool.Acquire;
          if (LIndex mod 5) = 0 then
            Sleep(1);
          LLease.Release;
        except
          on Exception do
          begin
            TInterlocked.Increment(LErrors);
            if Assigned(LLease) then
              LLease.Discard;
          end;
        end;
      end;
    end);

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(0, LErrors);
  Assert.IsTrue(LSnapshot.CreatedCount <= MaxPoolSize);
  Assert.AreEqual(0, Integer(LSnapshot.BorrowedCount));
  Assert.AreEqual(0, Integer(LSnapshot.WaitingCount));
  Assert.AreEqual(0, Integer(LSnapshot.AcquireTimeoutCount));
  Assert.AreEqual(ThreadCount * IterationsPerThread,
    Integer(LSnapshot.AcquireSuccessCount));
end;

procedure TTritonCoreConcurrencyTests.Shutdown_WakesAllWaitersPromptlyInsteadOfOnlyOne;
const
  WaiterCount = 6;
  AcquireTimeoutMs = 3000;
var
  LAdapter: TTritonTestAdapter;
  LOptions: TTritonOptions;
  LPool: ITriton<TTritonTestResource>;
  LHolder: ITritonLease<TTritonTestResource>;
  LAllWaiting: TCountdownEvent;
  LElapsedMs: TArray<Int64>;
  I: Integer;
begin
  // Regression test for TTritonEvent.SignalAll on Windows: an auto-reset
  // TEvent can only ever wake ONE waiter per signal, so WakeWaitingThreads
  // (called from Shutdown) used to strand every waiter but the first, each
  // one waiting out its own AcquireTimeoutMs instead of waking immediately.
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LOptions.AcquireTimeoutMs := AcquireTimeoutMs;
  LPool := TTriton<TTritonTestResource>.New(LAdapter, LOptions);

  LHolder := LPool.Acquire; // occupy the only slot so every waiter below blocks

  LAllWaiting := TCountdownEvent.Create(WaiterCount);
  SetLength(LElapsedMs, WaiterCount);
  try
    TTask.Run(
      procedure
      begin
        LAllWaiting.WaitFor(2000);
        Sleep(50); // let the TryAcquire calls actually enter the wait
        LPool.Shutdown;
      end);

    TParallel.For(0, WaiterCount - 1,
      procedure(AIndex: Integer)
      var
        LLease: ITritonLease<TTritonTestResource>;
        LWatch: TStopwatch;
      begin
        LAllWaiting.Signal;
        LWatch := TStopwatch.StartNew;
        LPool.TryAcquire(AcquireTimeoutMs, LLease);
        LElapsedMs[AIndex] := LWatch.ElapsedMilliseconds;
      end);

    for I := 0 to WaiterCount - 1 do
      Assert.IsTrue(LElapsedMs[I] < (AcquireTimeoutMs div 2),
        Format('Waiter %d took %dms to wake up after Shutdown — expected ' +
          'well under %dms. If this fires, SignalAll regressed to waking ' +
          'only one waiter.', [I, LElapsedMs[I], AcquireTimeoutMs div 2]));
  finally
    LAllWaiting.Free;
  end;

  LHolder.Release;
end;

initialization
  TDUnitX.RegisterTestFixture(TTritonCoreConcurrencyTests);

end.
