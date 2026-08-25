# Observability

Triton emits structured events via `OnObservation` on slow and failure paths —
never on the happy path, to avoid impacting latency.

## Configuration

```pascal
uses System.TypInfo, Triton.Core.Types;

LOptions.OnObservation := procedure(const AObs: TTritonObservation)
begin
  // forward to your logger, APM or console
  Logger.Warn('[triton] %s | %s | %s', [
    AObs.PoolName,
    GetEnumName(TypeInfo(TTritonObservationKind), Ord(AObs.Kind)),
    AObs.Detail
  ]);
end;
```

## Observation kinds (`TTritonObservationKind`)

| Event | When it occurs |
|-------|---------------|
| `poAcquireTimeout` | `Acquire` exhausted `AcquireTimeoutMs` without receiving a slot |
| `poAcquireRejected` | `MaxPendingWaiters` reached — acquire rejected immediately |
| `poValidationFailure` | `ValidateOnAcquire` returned `False` for an idle slot |
| `poResetFailure` | `ResetOnRelease` returned `False` |
| `poRecycleFailure` | `CanRecycle` returned `False` |
| `poCreateFailure` | `CreateInstance` raised an exception |
| `poKeepAliveFailure` | Keep-alive probe failed on an idle slot |
| `poLeakDetected` | Lease held beyond `LeakDetectionThresholdMs` |
| `poHousekeeperFailure` | Internal error in the maintenance loop |

## OnLeakDetected callback

In addition to `OnObservation`, a dedicated callback fires on every detected leak.
Note its signature is different: it receives the already-formatted message
string, not a `TTritonObservation`:

```pascal
LOptions.OnLeakDetected := procedure(const AMessage: string)
begin
  // dedicated fast path — no need to filter by Kind
  APM.Incident('pool.leak', AMessage);
end;
```

Both `OnLeakDetected` and `OnObservation` fire for the same event.
Wire `OnLeakDetected` when you want a focused handler without filtering the observation stream.

## Best practices

- Wire `OnObservation` to a structured logger (Serilog bridge, DataDog, etc.)
- Treat `poLeakDetected` as a code quality alert — it indicates a caller that
  is not calling Release/Discard within the expected time
- `poAcquireRejected` means `MaxPendingWaiters` is too low or `MaxSize` needs increasing
