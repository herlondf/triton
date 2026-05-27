program Triton.Sample.Fake;

// Sample 01 — Fake Adapter
// Demonstrates all core Triton concepts without any database dependency.
// Covers: pool creation, WarmUp, Acquire/Release, Discard,
//         backpressure (TryAcquire), OnObservation, Snapshot, Shutdown.

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.TypInfo,
  Triton.Core,
  Triton.Core.Options,
  Triton.Core.Types,
  Triton.Core.Interfaces,
  Sample.FakeAdapter;

procedure Sep(const ATitle: string);
begin
  WriteLn;
  WriteLn('=== ', ATitle, ' ===');
end;

var
  LPool   : ITriton<TFakeResource>;
  LOptions: TTritonOptions;
  LSnap   : TTritonMetricsSnapshot;
  L1, L2  : ITritonLease<TFakeResource>;
  LExtra  : ITritonLease<TFakeResource>;
begin
  ReportMemoryLeaksOnShutdown := True;

  // -----------------------------------------------------------------------
  // 1. Options
  // -----------------------------------------------------------------------
  Sep('Configure');

  LOptions := DefaultTritonOptions;

  LOptions.MinSize              := 2;      // always keep at least N resources warm in idle queue
  LOptions.MaxSize              := 3;      // never exceed N total resources in the pool
  LOptions.AcquireTimeoutMs     := 3000;   // how long Acquire() waits before raising timeout
  LOptions.IdleTimeoutMs        := 30000;  // evict idle resources after N ms of inactivity
  LOptions.MaxLifetimeMs        := 120000; // force recycle of any resource after N ms (prevents conn rot)
  LOptions.ExpirationJitterMs   := 5000;   // spread expiration by up to N ms (avoids thundering herd)
  LOptions.MaxPendingWaiters    := 5;      // reject Acquire when N threads are already waiting (circuit breaker)
  LOptions.ValidateOnAcquire    := True;   // call adapter.ValidateOnAcquire before each hand-off
  LOptions.ResetOnRelease       := True;   // call adapter.ResetOnRelease before each recycle
  LOptions.IdleReusePolicy      := irpLIFO;  // LIFO = prefer recently-used ("warm") resources
  LOptions.HousekeeperIntervalMs := 10000; // background worker calls EvictIdle every N ms
  LOptions.LeakDetectionThresholdMs := 5000; // emit poLeakDetected if a lease is held > N ms
  LOptions.MetricsEnabled       := True;   // collect P95/P99 acquire latency and peak counters

  // OnObservation: structured events on slow/failure paths.
  // Wire to your logging or tracing backend — never raises, pool is safe if it does.
  LOptions.OnObservation := procedure(const AObs: TTritonObservation)
  begin
    WriteLn(Format('  [obs] %s | %-26s | %s', [
      AObs.PoolName,
      GetEnumName(TypeInfo(TTritonObservationKind), Ord(AObs.Kind)),
      AObs.Detail
    ]));
  end;

  WriteLn('Options configured.');

  // -----------------------------------------------------------------------
  // 2. Create pool and pre-warm
  // -----------------------------------------------------------------------
  Sep('Create + WarmUp');

  // New() validates options and raises EArgumentException on misconfiguration.
  LPool := TTriton<TFakeResource>.New(TFakeAdapter.Create, LOptions);

  // WarmUp pre-allocates MinSize resources so the first real callers
  // do not pay the creation cost. Safe to call 0..MaxSize.
  LPool.WarmUp(LOptions.MinSize);
  WriteLn(Format('Pool ready. Idle=%d', [LPool.Snapshot.IdleCount]));

  // -----------------------------------------------------------------------
  // 3. Acquire → use → Release
  // -----------------------------------------------------------------------
  Sep('Acquire / Release');

  L1 := LPool.Acquire; // blocks up to AcquireTimeoutMs; raises on timeout
  WriteLn(Format('Acquired id=%d', [L1.Instance.Id]));
  L1.Instance.DoWork;
  L1.Release; // returns resource to idle queue; ResetOnRelease is called first
  L1 := nil;
  WriteLn('Released back to pool.');

  // -----------------------------------------------------------------------
  // 4. Discard — force destruction without recycling
  // -----------------------------------------------------------------------
  Sep('Discard');

  L1 := LPool.Acquire;
  WriteLn(Format('Acquired id=%d', [L1.Instance.Id]));

  // Simulate a resource that became unusable (bad transaction, broken pipe, etc.)
  L1.Instance.Healthy := False;

  // Discard skips ResetOnRelease and CanRecycle entirely — the slot is destroyed
  // immediately and a replacement will be created on the next acquire.
  L1.Discard;
  L1 := nil;
  WriteLn('Discarded (pool will replace on next acquire).');

  // -----------------------------------------------------------------------
  // 5. Backpressure — TryAcquire returns False when pool is exhausted
  // -----------------------------------------------------------------------
  Sep('Backpressure / TryAcquire');

  // Hold MaxSize leases to exhaust the pool.
  L1 := LPool.Acquire;
  L2 := LPool.Acquire;
  WriteLn(Format('Holding %d leases (MaxSize=%d).', [2, LOptions.MaxSize]));

  // TryAcquire(0) returns immediately without waiting when no slot is free.
  // Use this on critical paths where you prefer a fast 503 over a slow wait.
  if LPool.TryAcquire(0, LExtra) then
  begin
    WriteLn('Got extra lease (unexpected).');
    LExtra.Release;
  end
  else
    WriteLn('TryAcquire(0) returned False — pool full, caller gets fast rejection.');

  L1.Release; L1 := nil;
  L2.Release; L2 := nil;

  // -----------------------------------------------------------------------
  // 6. Snapshot — read live metrics
  // -----------------------------------------------------------------------
  Sep('Snapshot');

  LSnap := LPool.Snapshot;
  WriteLn(Format('  Idle              : %d',    [LSnap.IdleCount]));
  WriteLn(Format('  Borrowed          : %d',    [LSnap.BorrowedCount]));
  WriteLn(Format('  Created (total)   : %d',    [LSnap.CreatedCount]));
  WriteLn(Format('  Peak borrowed     : %d',    [LSnap.PeakBorrowedCount]));
  WriteLn(Format('  Acquire successes : %d',    [LSnap.AcquireSuccessCount]));
  WriteLn(Format('  Acquire timeouts  : %d',    [LSnap.AcquireTimeoutCount]));
  WriteLn(Format('  Acquire rejected  : %d',    [LSnap.AcquireRejectedCount]));
  WriteLn(Format('  Discards          : %d',    [LSnap.DiscardCount]));
  WriteLn(Format('    by caller       : %d',    [LSnap.DiscardByCallerCount]));
  WriteLn(Format('    by lifetime     : %d',    [LSnap.DiscardByLifetimeCount]));
  WriteLn(Format('    by validation   : %d',    [LSnap.DiscardByValidationCount]));
  WriteLn(Format('  Avg acquire ms    : %.2f',  [LSnap.AverageAcquireMs]));
  WriteLn(Format('  P95 acquire ms    : %.2f',  [LSnap.P95AcquireMs]));
  WriteLn(Format('  P99 acquire ms    : %.2f',  [LSnap.P99AcquireMs]));

  // -----------------------------------------------------------------------
  // 7. Shutdown
  // -----------------------------------------------------------------------
  Sep('Shutdown');

  // Shutdown stops accepting new Acquire calls and destroys idle slots.
  // Borrowed leases finish normally; their Release/Discard will destroy the slot.
  LPool.Shutdown;
  LPool := nil; // destructor frees remaining state
  WriteLn('Pool shut down. All resources released.');

  WriteLn;
  WriteLn('Done. Press Enter.');
  ReadLn;
end.
