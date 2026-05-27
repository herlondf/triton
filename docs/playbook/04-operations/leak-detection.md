# Leak Detection

The pool tracks how long each lease is active. When a lease exceeds
`LeakDetectionThresholdMs`, the pool emits `poLeakDetected` via `OnObservation`.

## Configuration

```pascal
LOptions.LeakDetectionThresholdMs := 10000; // warn if lease lasts more than 10 s
```

## What the observation contains

```
pool=firedac[127.0.0.1:5432/mydb] | heldMs=15243 | thresholdMs=10000
| action=borrowed | slot=0x00A1B2C3 | instance=0x00D4E5F6
```

## What the pool does on detection

Only emits the observation — **does not force release**. The lease remains valid.
The decision to force a timeout belongs to the application.

## Common causes

| Cause | How to identify |
|-------|----------------|
| Exception without `Discard` in except | Verify every usage block has try/except |
| Slow operation (heavy query) | Adjust threshold to reflect actual SLA |
| Thread blocked waiting for I/O | Check for deadlocks or DB/HTTP timeouts |
| Threshold too low | Calibrate to the expected operation duration |

## OnLeakDetected callback

A second dedicated callback fires for every detected leak — separate from `OnObservation`:

```pascal
LOptions.OnLeakDetected := procedure(const AObs: TTritonObservation)
begin
  APM.Incident('pool.leak', AObs.Detail);
end;
```

Both callbacks receive the same `TTritonObservation`. Wire `OnLeakDetected` when
you want a focused alert without filtering the full observation stream.

## Best practices

- Set `LeakDetectionThresholdMs` to 2× the expected operation time
- Treat `poLeakDetected` as a P1 code quality issue — indicates incorrect caller code
- In production, send to APM with thread stack trace (via your logger)
