# Backpressure

The pool has two backpressure mechanisms to protect the system under load.

## 1. MaxPendingWaiters — circuit breaker

When all slots are borrowed, extra threads queue up waiting. `MaxPendingWaiters`
defines the maximum size of this queue.

```pascal
LOptions.MaxPendingWaiters := 20; // more than 20 threads waiting → reject
```

When the limit is reached, new `Acquire` calls raise an exception immediately
(without waiting for `AcquireTimeoutMs`) and emit `poAcquireRejected`.

## 2. TryAcquire — non-blocking path

For latency-critical paths where you prefer fast rejection over a blocking wait:

```pascal
if LPool.TryAcquire(0, LLease) then  // 0 ms = no wait
begin
  try
    LLease.Instance.DoWork;
    LLease.Release;
  except
    LLease.Discard;
  end;
  LLease := nil;
end
else
  // return 503, use cache, etc.
```

`TryAcquire(N, LLease)` with `N > 0` waits up to N ms before returning `False`.

## Tuning guide

| Symptom | Adjustment |
|---------|-----------|
| Many `poAcquireRejected` | Increase `MaxSize` or `MaxPendingWaiters` |
| Many `poAcquireTimeout` | Increase `AcquireTimeoutMs` or `MaxSize` |
| Pool always full | Investigate leaks (`poLeakDetected`) or increase `MaxSize` |
| Pool rarely uses all slots | Reduce `MaxSize` to save resources |
