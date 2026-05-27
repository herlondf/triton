# Metrics and Snapshot

`LPool.Snapshot` returns a `TTritonMetricsSnapshot` — an atomic copy of the
current state. It can be called at any time without impacting the pool.

Enable with `LOptions.MetricsEnabled := True` (default).
P95/P99 are calculated at snapshot time over a sliding window of up to 2048 samples
(1 in every 32 acquires is sampled).

## Snapshot fields

```pascal
LSnap := LPool.Snapshot;
```

### Slot counts

| Field | Description |
|-------|-------------|
| `IdleCount` | Slots available in the idle queue |
| `BorrowedCount` | Slots in use by callers |
| `WaitingCount` | Threads currently waiting for a slot |
| `CreatedCount` | Total slots ever created (includes evicted) |
| `PeakCreatedCount` | Historical peak of slots created simultaneously |
| `PeakBorrowedCount` | Historical peak of simultaneously borrowed slots |
| `PeakWaitingCount` | Historical peak of simultaneously waiting threads |

### Acquire counters

| Field | Description |
|-------|-------------|
| `AcquireSuccessCount` | Total successful acquires |
| `AcquireTimeoutCount` | Total acquires that timed out |
| `AcquireRejectedCount` | Total acquires rejected by backpressure (`MaxPendingWaiters`) |
| `CreateFailureCount` | Total `CreateInstance` failures |

### Discard counters

| Field | Description |
|-------|-------------|
| `DiscardCount` | Total slots discarded (all reasons) |
| `DiscardByCallerCount` | Discarded by caller's `Discard` call |
| `DiscardByShutdownCount` | Discarded during `Shutdown` |
| `DiscardByLifetimeCount` | Discarded due to `MaxLifetimeMs` |
| `DiscardByValidationCount` | Discarded by `ValidateOnAcquire` returning `False` |
| `DiscardByResetFailureCount` | Discarded by `ResetOnRelease` returning `False` |
| `DiscardByRecycleFailureCount` | Discarded by `CanRecycle` returning `False` |
| `DiscardByKeepAliveFailureCount` | Discarded by keep-alive probe failure |

### Health counters

| Field | Description |
|-------|-------------|
| `ValidationFailureCount` | Total `ValidateOnAcquire` failures |
| `ResetFailureCount` | Total `ResetOnRelease` failures |
| `KeepAliveSuccessCount` | Total successful keep-alive probes |
| `KeepAliveFailureCount` | Total failed keep-alive probes |
| `LeakDetectedCount` | Total lease leak events emitted |

### Latency

| Field | Description |
|-------|-------------|
| `AverageAcquireMs` | Average acquire time (ms) |
| `P95AcquireMs` | 95th percentile acquire time (ms) |
| `P99AcquireMs` | 99th percentile acquire time (ms) |

## Exposing to monitoring

```pascal
// in a TTimer or /metrics endpoint
LSnap := LPool.Snapshot;
Metrics.Gauge('pool.idle',         LSnap.IdleCount);
Metrics.Gauge('pool.borrowed',     LSnap.BorrowedCount);
Metrics.Gauge('pool.waiting',      LSnap.WaitingCount);
Metrics.Counter('pool.timeouts',   LSnap.AcquireTimeoutCount);
Metrics.Counter('pool.rejected',   LSnap.AcquireRejectedCount);
Metrics.Histogram('pool.p99_ms',   LSnap.P99AcquireMs);
```
