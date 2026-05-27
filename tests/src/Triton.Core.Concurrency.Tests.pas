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
  end;
  {$M-}

implementation

uses
  System.SysUtils,
  System.Threading,
  System.SyncObjs,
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

initialization
  TDUnitX.RegisterTestFixture(TTritonCoreConcurrencyTests);

end.
