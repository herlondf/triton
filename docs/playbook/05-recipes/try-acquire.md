# TryAcquire (Non-blocking)

Use `TryAcquire` when you prefer fast rejection over a blocking wait.
Ideal for APIs where an immediate 503 is better than a late timeout.

## Without wait (instant return)

```pascal
var LLease: ITritonLease<TMyResource>;
begin
  if LPool.TryAcquire(0, LLease) then
  begin
    try
      LLease.Instance.DoWork;
      LLease.Release;
    except
      LLease.Discard;
      raise;
    end;
    LLease := nil;
  end
  else
    // pool exhausted — return 503, use cache, etc.
end;
```

## With short timeout

```pascal
if LPool.TryAcquire(500, LLease) then // wait up to 500 ms
begin
  // ...
end
else
  WriteLn('Pool busy after 500 ms');
```

## Acquire vs TryAcquire

| | `Acquire` | `TryAcquire` |
|-|-----------|-------------|
| No slot available | Blocks up to `AcquireTimeoutMs` | Returns `False` |
| Timeout | Raises exception | Returns `False` |
| Typical use | Standard path | Latency-critical path |
