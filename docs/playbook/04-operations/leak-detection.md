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

## The one case this does NOT cover — and how the pool guards it anyway

`poLeakDetected` (and `OnLeakDetected`) only fire from `Release`/`Discard` — they
report a lease that was held too long and *then* let go. A caller that never
calls either (an exception that skips a `try/finally`, an interface variable
simply going out of scope) drops the last reference silently, with no
`Release`/`Discard` call to hang the observation off of.

The pool still reclaims the slot in that case — `TTritonLease<T>._Release`
detects a still-attached slot when the last reference disappears and treats
it as an implicit `Discard`, so the underlying resource is destroyed and
`poLeakDetected`/`OnLeakDetected` still fire (when `LeakDetectionThresholdMs`
is set) instead of the pool silently losing one unit of capacity forever.
This is a safety net, not a substitute for calling `Release`/`Discard`
yourself — you still won't get a stack trace pointing at the offending
`Acquire`, only the fact that one happened.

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
LOptions.OnLeakDetected := procedure(const AMessage: string)
begin
  APM.Incident('pool.leak', AMessage);
end;
```

`OnObservation` receives the full structured `TTritonObservation` (kind, pool
name, detail) for every event kind; `OnLeakDetected` receives just the
formatted message string, and only for `poLeakDetected`. Wire `OnLeakDetected`
when you want a focused alert without filtering the full observation stream.

## Best practices

- Set `LeakDetectionThresholdMs` to 2× the expected operation time
- Treat `poLeakDetected` as a P1 code quality issue — indicates incorrect caller code
- In production, send to APM with thread stack trace (via your logger)
