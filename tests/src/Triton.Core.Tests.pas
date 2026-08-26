unit Triton.Core.Tests;

interface

uses
  DUnitX.TestFramework;

type
  {$M+}
  [TestFixture]
  TTritonCoreTests = class
  public
    [Test]
    procedure AcquireRelease_ReusesInstanceAndUpdatesSnapshot;
    [Test]
    procedure Discard_RemovesInstanceAndCreatesReplacement;
    [Test]
    procedure ValidateFailure_RecreatesSlotAndCountsFailure;
    [Test]
    procedure ResetFailure_DiscardsSlotOnRelease;
    [Test]
    procedure RecycleFailure_DiscardsSlotOnRelease;
    [Test]
    procedure TryAcquire_TimesOutWhenPoolIsExhausted;
    [Test]
    procedure EvictIdle_RemovesExpiredIdleSlots;
    [Test]
    procedure MaxLifetime_ExpiresSlotAndCreatesReplacement;
    [Test]
    procedure ExpirationJitter_DoesNotDelayLifetimeReplacement;
    [Test]
    procedure Shutdown_RejectsNewAcquireAndDestroysOnFinalRelease;
    [Test]
    procedure WarmUp_CreatesUpToMaxSize;
    [Test]
    procedure WarmUp_SkipsStaleSlotsAndStillReachesTarget;
    [Test]
    procedure ExpirationJitter_DoesNotDelayIdleEviction;
    [Test]
    procedure LeakDetection_TriggersCounterAndCallbackOnLateRelease;
    [Test]
    procedure KeepAlive_ValidIdleSlotStaysAliveAndCountsSuccess;
    [Test]
    procedure KeepAlive_InvalidIdleSlotIsDiscarded;
    [Test]
    procedure Housekeeper_EvictsExpiredIdleSlotWithoutManualSweep;
    [Test]
    procedure Housekeeper_RunsKeepAliveWithoutManualSweep;
    [Test]
    procedure ValidateFailure_TriggersBackgroundReplenishUpToMinSize;
    [Test]
    procedure IdleReusePolicy_FIFO_ReusesOldestIdleSlotFirst;
    [Test]
    procedure IdleReusePolicy_LIFO_ReusesNewestIdleSlotFirst;
    [Test]
    procedure ObservationCallback_ReceivesStructuredEvents;
    [Test]
    procedure InvalidOptions_RaisesAtPoolCreation;
    [Test]
    procedure CreateFailure_CountsAndPropagates;
    [Test]
    procedure ForgottenLease_WithLeakDetection_ReclaimsSlotAndReportsLeak;
    [Test]
    procedure ForgottenLease_WithoutLeakDetection_StillReclaimsSlot;
    [Test]
    procedure IdleTimeoutJitterMs_DefaultsToSharedExpirationJitter;
    [Test]
    procedure IdleTimeoutJitterMs_WhenSet_OverridesSharedExpirationJitter;
  end;
  {$M-}

implementation

uses
  System.SysUtils,
  System.DateUtils,
  System.Generics.Collections,
  Triton.Core,
  Triton.Core.Interfaces,
  Triton.Core.Options,
  Triton.Core.Types,
  Triton.Tests.Fakes;

function NewPool(const AAdapter: TTritonTestAdapter;
  const AOptions: TTritonOptions): ITriton<TTritonTestResource>;
begin
  Result := TTriton<TTritonTestResource>.New(AAdapter, AOptions);
end;

procedure TTritonCoreTests.AcquireRelease_ReusesInstanceAndUpdatesSnapshot;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease1: ITritonLease<TTritonTestResource>;
  LLease2: ITritonLease<TTritonTestResource>;
  LId1: Integer;
  LId2: Integer;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LPool := NewPool(LAdapter, LOptions);

  LLease1 := LPool.Acquire;
  LId1 := LLease1.Instance.Id;
  LLease1.Release;
  LLease2 := LPool.Acquire;
  LId2 := LLease2.Instance.Id;
  LLease2.Release;

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(1, LId1);
  Assert.AreEqual(LId1, LId2);
  Assert.AreEqual(1, Integer(LSnapshot.CreatedCount));
  Assert.AreEqual(1, Integer(LSnapshot.IdleCount));
  Assert.AreEqual(0, Integer(LSnapshot.BorrowedCount));
  Assert.AreEqual(2, Integer(LSnapshot.AcquireSuccessCount));
end;

procedure TTritonCoreTests.Discard_RemovesInstanceAndCreatesReplacement;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease1: ITritonLease<TTritonTestResource>;
  LLease2: ITritonLease<TTritonTestResource>;
  LId1: Integer;
  LId2: Integer;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LPool := NewPool(LAdapter, LOptions);

  LLease1 := LPool.Acquire;
  LId1 := LLease1.Instance.Id;
  LLease1.Discard;

  LLease2 := LPool.Acquire;
  LId2 := LLease2.Instance.Id;
  LLease2.Release;

  LSnapshot := LPool.Snapshot;
  Assert.AreNotEqual(LId1, LId2);
  Assert.AreEqual(2, LAdapter.CreateCount);
  Assert.AreEqual(1, LAdapter.DestroyCount);
  Assert.AreEqual(1, Integer(LSnapshot.DiscardCount));
  Assert.AreEqual(1, Integer(LSnapshot.DiscardByCallerCount));
end;

procedure TTritonCoreTests.EvictIdle_RemovesExpiredIdleSlots;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LOptions.IdleTimeoutMs := 1;
  LPool := NewPool(LAdapter, LOptions);

  LLease := LPool.Acquire;
  LLease.Release;
  Sleep(20);
  LPool.EvictIdle;

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(0, Integer(LSnapshot.CreatedCount));
  Assert.AreEqual(0, Integer(LSnapshot.IdleCount));
  Assert.AreEqual(1, LAdapter.DestroyCount);
end;

procedure TTritonCoreTests.ResetFailure_DiscardsSlotOnRelease;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease1: ITritonLease<TTritonTestResource>;
  LLease2: ITritonLease<TTritonTestResource>;
  LId1: Integer;
  LId2: Integer;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [1], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LPool := NewPool(LAdapter, LOptions);

  LLease1 := LPool.Acquire;
  LId1 := LLease1.Instance.Id;
  LLease1.Release;

  LLease2 := LPool.Acquire;
  LId2 := LLease2.Instance.Id;
  LLease2.Release;

  LSnapshot := LPool.Snapshot;
  Assert.AreNotEqual(LId1, LId2);
  Assert.AreEqual(1, Integer(LSnapshot.ResetFailureCount));
  Assert.AreEqual(1, Integer(LSnapshot.DiscardCount));
  Assert.AreEqual(1, Integer(LSnapshot.DiscardByResetFailureCount));
end;

procedure TTritonCoreTests.RecycleFailure_DiscardsSlotOnRelease;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease1: ITritonLease<TTritonTestResource>;
  LLease2: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], [1]);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LPool := NewPool(LAdapter, LOptions);

  LLease1 := LPool.Acquire;
  LLease1.Release;

  LLease2 := LPool.Acquire;
  try
    Assert.AreEqual(2, LLease2.Instance.Id);
  finally
    LLease2.Release;
  end;

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(1, Integer(LSnapshot.DiscardCount));
  Assert.AreEqual(1, Integer(LSnapshot.DiscardByRecycleFailureCount));
end;

procedure TTritonCoreTests.MaxLifetime_ExpiresSlotAndCreatesReplacement;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease1: ITritonLease<TTritonTestResource>;
  LLease2: ITritonLease<TTritonTestResource>;
  LId1: Integer;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LOptions.MaxLifetimeMs := 10;
  LPool := NewPool(LAdapter, LOptions);

  LLease1 := LPool.Acquire;
  LId1 := LLease1.Instance.Id;
  Sleep(25);
  LLease1.Release;

  LLease2 := LPool.Acquire;
  try
    Assert.AreNotEqual(LId1, LLease2.Instance.Id);
  finally
    LLease2.Release;
  end;

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(1, Integer(LSnapshot.DiscardCount));
  Assert.AreEqual(1, Integer(LSnapshot.DiscardByLifetimeCount));
end;

procedure TTritonCoreTests.ExpirationJitter_DoesNotDelayLifetimeReplacement;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease1: ITritonLease<TTritonTestResource>;
  LLease2: ITritonLease<TTritonTestResource>;
  LId1: Integer;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LOptions.MaxLifetimeMs := 30;
  LOptions.ExpirationJitterMs := 20;
  LPool := NewPool(LAdapter, LOptions);

  LLease1 := LPool.Acquire;
  LId1 := LLease1.Instance.Id;
  Sleep(45);
  LLease1.Release;

  LLease2 := LPool.Acquire;
  try
    Assert.AreNotEqual(LId1, LLease2.Instance.Id);
  finally
    LLease2.Release;
  end;
end;

procedure TTritonCoreTests.Shutdown_RejectsNewAcquireAndDestroysOnFinalRelease;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease: ITritonLease<TTritonTestResource>;
  LLease2: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LPool := NewPool(LAdapter, LOptions);

  LLease := LPool.Acquire;
  LPool.Shutdown;

  Assert.IsFalse(LPool.TryAcquire(10, LLease2));
  Assert.IsNull(LLease2);

  LLease.Release;
  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(0, Integer(LSnapshot.CreatedCount));
  Assert.AreEqual(0, Integer(LSnapshot.BorrowedCount));
end;

procedure TTritonCoreTests.TryAcquire_TimesOutWhenPoolIsExhausted;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease1: ITritonLease<TTritonTestResource>;
  LLease2: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LOptions.AcquireTimeoutMs := 30;
  LPool := NewPool(LAdapter, LOptions);

  LLease1 := LPool.Acquire;
  Assert.IsFalse(LPool.TryAcquire(30, LLease2));
  Assert.IsNull(LLease2);
  LLease1.Release;

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(1, Integer(LSnapshot.AcquireTimeoutCount));
  Assert.AreEqual(0, Integer(LSnapshot.WaitingCount));
end;

procedure TTritonCoreTests.ValidateFailure_RecreatesSlotAndCountsFailure;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [1], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LPool := NewPool(LAdapter, LOptions);

  LLease := LPool.Acquire;
  try
    Assert.AreEqual(2, LLease.Instance.Id);
  finally
    LLease.Release;
  end;

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(2, LAdapter.CreateCount);
  Assert.AreEqual(1, LAdapter.DestroyCount);
  Assert.AreEqual(1, Integer(LSnapshot.ValidationFailureCount));
  Assert.AreEqual(1, Integer(LSnapshot.DiscardCount));
  Assert.AreEqual(1, Integer(LSnapshot.DiscardByValidationCount));
end;

procedure TTritonCoreTests.WarmUp_CreatesUpToMaxSize;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 2;
  LPool := NewPool(LAdapter, LOptions);

  LPool.WarmUp(10);
  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(2, Integer(LSnapshot.CreatedCount));
  Assert.AreEqual(2, Integer(LSnapshot.IdleCount));
end;

// Regression test: a zero-timeout TryAcquire used to abandon WarmUp the
// instant it popped ONE slot that failed validation (RemainingTimeout with a
// 0ms budget is always 0 — see the validation-failure branch in TryAcquire).
// This is exactly the shape of the bug that motivated the fix: a database
// that reaps idle connections leaves the pool's bookkeeping saying "N healthy
// slots" while most of them are actually dead, and WarmUp must keep going
// past the stale ones to reach its real target instead of giving up on the
// first one.
procedure TTritonCoreTests.WarmUp_SkipsStaleSlotsAndStillReachesTarget;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LSnapshot: TTritonMetricsSnapshot;
begin
  // Ids 1..3 (the first 3 CreateInstance calls) come back marked invalid —
  // simulating slots that report "connected" locally but are actually dead
  // server-side. Ids 4+ are healthy.
  LAdapter := TTritonTestAdapter.Create([], [1, 2, 3], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 5;
  LPool := NewPool(LAdapter, LOptions);

  LPool.WarmUp(5);
  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(5, Integer(LSnapshot.CreatedCount),
    'WarmUp must keep discarding-and-recreating past stale slots until it reaches its target, not stop at the first one.');
  Assert.AreEqual(5, Integer(LSnapshot.IdleCount));
  Assert.AreEqual(3, Integer(LSnapshot.DiscardByValidationCount));
  Assert.AreEqual(8, LAdapter.CreateCount);
end;

procedure TTritonCoreTests.ExpirationJitter_DoesNotDelayIdleEviction;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LOptions.IdleTimeoutMs := 30;
  LOptions.ExpirationJitterMs := 20;
  LPool := NewPool(LAdapter, LOptions);

  LLease := LPool.Acquire;
  LLease.Release;
  Sleep(45);
  LPool.EvictIdle;

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(0, Integer(LSnapshot.CreatedCount));
  Assert.AreEqual(0, Integer(LSnapshot.IdleCount));
end;

procedure TTritonCoreTests.LeakDetection_TriggersCounterAndCallbackOnLateRelease;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
  LCallbackCount: Integer;
  LLastMessage: string;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LOptions.LeakDetectionThresholdMs := 10;
  LOptions.OnLeakDetected :=
    procedure(const AMessage: string)
    begin
      Inc(LCallbackCount);
      LLastMessage := AMessage;
    end;
  LPool := NewPool(LAdapter, LOptions);

  LCallbackCount := 0;
  LLastMessage := '';
  LLease := LPool.Acquire;
  Sleep(25);
  LLease.Release;

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(1, Integer(LSnapshot.LeakDetectedCount));
  Assert.AreEqual(1, LCallbackCount);
  Assert.IsTrue(Pos('Triton leak', LLastMessage) > 0);
  Assert.IsTrue(Pos('fake-test-adapter', LLastMessage) > 0);
  Assert.IsTrue(Pos('action=release', LLastMessage) > 0);
end;

procedure TTritonCoreTests.KeepAlive_InvalidIdleSlotIsDiscarded;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [1], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LOptions.ValidateOnAcquire := False;
  LOptions.KeepAliveIntervalMs := 10;
  LOptions.IdleTimeoutMs := 1000;
  LPool := NewPool(LAdapter, LOptions);

  LLease := LPool.Acquire;
  LLease.Release;
  Sleep(25);
  LPool.EvictIdle;

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(0, Integer(LSnapshot.CreatedCount));
  Assert.AreEqual(0, Integer(LSnapshot.IdleCount));
  Assert.AreEqual(1, Integer(LSnapshot.KeepAliveFailureCount));
  Assert.AreEqual(1, Integer(LSnapshot.DiscardCount));
  Assert.AreEqual(1, Integer(LSnapshot.DiscardByKeepAliveFailureCount));
  Assert.AreEqual(1, LAdapter.ValidateCount);
end;

procedure TTritonCoreTests.Housekeeper_EvictsExpiredIdleSlotWithoutManualSweep;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LOptions.IdleTimeoutMs := 1;
  LOptions.HousekeeperIntervalMs := 10;
  LPool := NewPool(LAdapter, LOptions);

  LLease := LPool.Acquire;
  LLease.Release;
  Sleep(40);

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(0, Integer(LSnapshot.CreatedCount));
  Assert.AreEqual(0, Integer(LSnapshot.IdleCount));
  Assert.AreEqual(1, LAdapter.DestroyCount);
end;

procedure TTritonCoreTests.Housekeeper_RunsKeepAliveWithoutManualSweep;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LOptions.ValidateOnAcquire := False;
  LOptions.KeepAliveIntervalMs := 10;
  LOptions.HousekeeperIntervalMs := 10;
  LOptions.IdleTimeoutMs := 1000;
  LPool := NewPool(LAdapter, LOptions);

  LLease := LPool.Acquire;
  LLease.Release;
  Sleep(40);

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(1, Integer(LSnapshot.CreatedCount));
  Assert.AreEqual(1, Integer(LSnapshot.IdleCount));
  Assert.IsTrue(LSnapshot.KeepAliveSuccessCount > 0);
  Assert.AreEqual(0, Integer(LSnapshot.KeepAliveFailureCount));
  Assert.IsTrue(LAdapter.ValidateCount > 0);
end;

// Regression test: a validation failure discovered during a normal Acquire
// (not WarmUp) must not just fix the current caller's own request — it should
// also kick a background re-warm of the rest of the pool (TriggerReplenish),
// so the OTHER idle slots that are just as likely to be stale get replaced
// proactively instead of failing one caller at a time later.
procedure TTritonCoreTests.ValidateFailure_TriggersBackgroundReplenishUpToMinSize;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
  LWaited: Integer;
begin
  // Only id=1 (the very first CreateInstance call) is stale; everything
  // created after it is healthy.
  LAdapter := TTritonTestAdapter.Create([], [1], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 5;
  LOptions.MinSize := 3;
  LPool := NewPool(LAdapter, LOptions);

  LLease := LPool.Acquire;
  try
    Assert.AreEqual(2, LLease.Instance.Id,
      'Acquire itself must still discard the stale id=1 slot and hand back a fresh one.');
  finally
    LLease.Release;
  end;

  // The replenish runs on a background thread; poll briefly instead of a
  // single fixed sleep so the test isn't a coin flip under load.
  LWaited := 0;
  LSnapshot := LPool.Snapshot;
  while (Integer(LSnapshot.IdleCount) < LOptions.MinSize) and (LWaited < 2000) do
  begin
    Sleep(20);
    Inc(LWaited, 20);
    LSnapshot := LPool.Snapshot;
  end;

  Assert.AreEqual(LOptions.MinSize, Integer(LSnapshot.IdleCount),
    'TriggerReplenish must top the pool back up to MinSize idle slots after a validation failure.');
  Assert.AreEqual(1, Integer(LSnapshot.DiscardByValidationCount));
end;

procedure TTritonCoreTests.IdleReusePolicy_FIFO_ReusesOldestIdleSlotFirst;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease1: ITritonLease<TTritonTestResource>;
  LLease2: ITritonLease<TTritonTestResource>;
  LLease3: ITritonLease<TTritonTestResource>;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 2;
  LOptions.IdleReusePolicy := irpFIFO;
  LPool := NewPool(LAdapter, LOptions);

  LLease1 := LPool.Acquire;
  LLease2 := LPool.Acquire;
  Assert.AreEqual(1, LLease1.Instance.Id);
  Assert.AreEqual(2, LLease2.Instance.Id);

  LLease1.Release;
  LLease2.Release;

  LLease3 := LPool.Acquire;
  try
    Assert.AreEqual(1, LLease3.Instance.Id);
  finally
    LLease3.Release;
  end;
end;

procedure TTritonCoreTests.IdleReusePolicy_LIFO_ReusesNewestIdleSlotFirst;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease1: ITritonLease<TTritonTestResource>;
  LLease2: ITritonLease<TTritonTestResource>;
  LLease3: ITritonLease<TTritonTestResource>;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 2;
  LOptions.IdleReusePolicy := irpLIFO;
  LPool := NewPool(LAdapter, LOptions);

  LLease1 := LPool.Acquire;
  LLease2 := LPool.Acquire;
  Assert.AreEqual(1, LLease1.Instance.Id);
  Assert.AreEqual(2, LLease2.Instance.Id);

  LLease1.Release;
  LLease2.Release;

  LLease3 := LPool.Acquire;
  try
    Assert.AreEqual(2, LLease3.Instance.Id);
  finally
    LLease3.Release;
  end;
end;

procedure TTritonCoreTests.KeepAlive_ValidIdleSlotStaysAliveAndCountsSuccess;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LOptions.ValidateOnAcquire := False;
  LOptions.KeepAliveIntervalMs := 10;
  LOptions.IdleTimeoutMs := 1000;
  LPool := NewPool(LAdapter, LOptions);

  LLease := LPool.Acquire;
  LLease.Release;
  Sleep(25);
  LPool.EvictIdle;

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(1, Integer(LSnapshot.CreatedCount));
  Assert.AreEqual(1, Integer(LSnapshot.IdleCount));
  Assert.AreEqual(1, Integer(LSnapshot.KeepAliveSuccessCount));
  Assert.AreEqual(0, Integer(LSnapshot.KeepAliveFailureCount));
  Assert.AreEqual(0, Integer(LSnapshot.DiscardByKeepAliveFailureCount));
  Assert.AreEqual(1, LAdapter.ValidateCount);
end;

procedure TTritonCoreTests.ObservationCallback_ReceivesStructuredEvents;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease: ITritonLease<TTritonTestResource>;
  LSecondLease: ITritonLease<TTritonTestResource>;
  LObserved: TList<TTritonObservation>;
  LTimedOut: Boolean;
  LHasValidationFailure: Boolean;
  LHasAcquireTimeout: Boolean;
  LHasLeak: Boolean;
  LObservation: TTritonObservation;
begin
  LAdapter := TTritonTestAdapter.Create([], [1], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LOptions.AcquireTimeoutMs := 20;
  LOptions.LeakDetectionThresholdMs := 10;
  LObserved := TList<TTritonObservation>.Create;
  try
    LOptions.OnObservation :=
      procedure(const AObservation: TTritonObservation)
      begin
        LObserved.Add(AObservation);
      end;
    LPool := NewPool(LAdapter, LOptions);

    LLease := LPool.Acquire;
    Assert.AreEqual(2, LLease.Instance.Id);
    LSecondLease := nil;
    LTimedOut := not LPool.TryAcquire(10, LSecondLease);
    Sleep(25);
    LLease.Release;

    Assert.IsTrue(LTimedOut);
    Assert.IsNull(LSecondLease);
    Assert.IsTrue(LObserved.Count > 0);
    LHasValidationFailure := False;
    LHasAcquireTimeout := False;
    LHasLeak := False;
    for LObservation in LObserved do
    begin
      Assert.IsTrue(LObservation.PoolName <> '');
      Assert.IsTrue(LObservation.Detail <> '');
      if LObservation.Kind = poValidationFailure then
        LHasValidationFailure := True
      else if LObservation.Kind = poAcquireTimeout then
        LHasAcquireTimeout := True
      else if LObservation.Kind = poLeakDetected then
        LHasLeak := True;
    end;

    Assert.IsTrue(LHasValidationFailure);
    Assert.IsTrue(LHasAcquireTimeout);
    Assert.IsTrue(LHasLeak);
  finally
    LObserved.Free;
  end;
end;

procedure TTritonCoreTests.InvalidOptions_RaisesAtPoolCreation;
var
  LAdapter: TTritonTestAdapter;
  LOptions: TTritonOptions;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MinSize := 2;
  LOptions.MaxSize := 1;

  Assert.WillRaise(
    procedure
    var
      LPool: ITriton<TTritonTestResource>;
    begin
      LPool := NewPool(LAdapter, LOptions);
    end,
    Exception);
end;

procedure TTritonCoreTests.CreateFailure_CountsAndPropagates;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([1], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LPool := NewPool(LAdapter, LOptions);

  Assert.WillRaise(
    procedure
    var
      LLease: ITritonLease<TTritonTestResource>;
    begin
      LLease := LPool.Acquire;
    end,
    Exception);

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(1, Integer(LSnapshot.CreateFailureCount));
  Assert.AreEqual(1, LAdapter.CreateCount);
  Assert.AreEqual(0, Integer(LSnapshot.CreatedCount));
end;

procedure TTritonCoreTests.ForgottenLease_WithLeakDetection_ReclaimsSlotAndReportsLeak;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
  LCallbackCount: Integer;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LOptions.LeakDetectionThresholdMs := 1;
  LCallbackCount := 0;
  LOptions.OnLeakDetected :=
    procedure(const AMessage: string)
    begin
      Inc(LCallbackCount);
    end;
  LPool := NewPool(LAdapter, LOptions);

  LLease := LPool.Acquire;
  Sleep(10);
  LLease := nil; // caller forgot to call Release/Discard — last interface ref drops here

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(0, Integer(LSnapshot.BorrowedCount));
  Assert.AreEqual(1, Integer(LSnapshot.DiscardCount));
  Assert.AreEqual(1, Integer(LSnapshot.DiscardByCallerCount));
  Assert.AreEqual(1, LAdapter.DestroyCount);
  Assert.AreEqual(1, Integer(LSnapshot.LeakDetectedCount));
  Assert.AreEqual(1, LCallbackCount);

  // Capacity must be usable again, not permanently lost.
  LLease := LPool.Acquire;
  try
    Assert.AreEqual(2, LLease.Instance.Id);
  finally
    LLease.Release;
  end;
end;

procedure TTritonCoreTests.ForgottenLease_WithoutLeakDetection_StillReclaimsSlot;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions; // LeakDetectionThresholdMs stays 0 (disabled)
  LOptions.MaxSize := 1;
  LPool := NewPool(LAdapter, LOptions);

  LLease := LPool.Acquire;
  LLease := nil; // forgotten — no Release, no Discard

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(0, Integer(LSnapshot.BorrowedCount));
  Assert.AreEqual(1, LAdapter.DestroyCount);

  LLease := LPool.Acquire;
  try
    Assert.AreEqual(2, LLease.Instance.Id);
  finally
    LLease.Release;
  end;
end;

procedure TTritonCoreTests.IdleTimeoutJitterMs_DefaultsToSharedExpirationJitter;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LOptions.IdleTimeoutMs := 30;
  LOptions.ExpirationJitterMs := 20;
  // IdleTimeoutJitterMs left at its default sentinel — must behave exactly
  // like the legacy shared-jitter path.
  LPool := NewPool(LAdapter, LOptions);

  LLease := LPool.Acquire;
  LLease.Release;
  Sleep(45);
  LPool.EvictIdle;

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(0, Integer(LSnapshot.CreatedCount));
  Assert.AreEqual(0, Integer(LSnapshot.IdleCount));
end;

procedure TTritonCoreTests.IdleTimeoutJitterMs_WhenSet_OverridesSharedExpirationJitter;
var
  LAdapter: TTritonTestAdapter;
  LPool: ITriton<TTritonTestResource>;
  LOptions: TTritonOptions;
  LLease: ITritonLease<TTritonTestResource>;
  LSnapshot: TTritonMetricsSnapshot;
begin
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LOptions.IdleTimeoutMs := 1000;
  // ExpirationJitterMs bigger than IdleTimeoutMs is exactly the footgun: if it
  // still drove idle eviction, JitteredTimeoutMs would clamp the window to
  // IdleTimeoutMs-1 and this slot could evict almost immediately.
  LOptions.ExpirationJitterMs := 5000;
  LOptions.IdleTimeoutJitterMs := 5; // explicit, small, idle-specific jitter
  LPool := NewPool(LAdapter, LOptions);

  LLease := LPool.Acquire;
  LLease.Release;
  Sleep(30); // well under IdleTimeoutMs(1000) minus the small idle jitter(<=5)
  LPool.EvictIdle;

  LSnapshot := LPool.Snapshot;
  Assert.AreEqual(1, Integer(LSnapshot.CreatedCount));
  Assert.AreEqual(1, Integer(LSnapshot.IdleCount));
end;

initialization
  TDUnitX.RegisterTestFixture(TTritonCoreTests);

end.
