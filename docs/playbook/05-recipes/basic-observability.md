# Basic Observability

```pascal
uses System.TypInfo, Triton.Core.Types;

LOptions.OnObservation := procedure(const AObs: TTritonObservation)
begin
  WriteLn(Format('[triton] %s | %s | %s', [
    AObs.PoolName,
    GetEnumName(TypeInfo(TTritonObservationKind), Ord(AObs.Kind)),
    AObs.Detail
  ]));
end;
```

## Reading the snapshot periodically

```pascal
// in a TTimer or metrics collection thread
var LSnap: TTritonMetricsSnapshot;
begin
  LSnap := LPool.Snapshot;
  WriteLn(Format('idle=%d borrowed=%d p99=%.1fms',
    [LSnap.IdleCount, LSnap.BorrowedCount, LSnap.P99AcquireMs]));
end;
```

## Recommended alerts

| Condition | Alert |
|-----------|-------|
| `AcquireTimeoutCount` growing | Pool undersized or leak |
| `AcquireRejectedCount` > 0 | `MaxPendingWaiters` reached — overload |
| `P99AcquireMs` > SLA | Pool too small or resource slow to create |
| `ValidationFailureCount` growing | Resources dying — check server |
| `poLeakDetected` emitted | Caller not calling Release/Discard within expected time |
