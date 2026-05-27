# WarmUp

`WarmUp(N)` pre-creates N slots before any `Acquire`, eliminating initialization
cost from the first real request path.

```pascal
LPool := TTriton<TFDConnection>.New(TMyAdapter.Create, LOptions);

// Pre-opens MinSize connections — pays TCP + auth now, not on first request
LPool.WarmUp(LOptions.MinSize);

WriteLn(Format('Pool ready. Idle=%d', [LPool.Snapshot.IdleCount]));
```

## When to use

- **Always** in server applications: eliminates cold-start latency on the first request
- Services that receive traffic spikes right after deployment
- Pools with expensive resources to initialize (TLS + authentication)

## Limits

- `WarmUp(N)` accepts `0 ≤ N ≤ MaxSize`
- If `CreateInstance` fails for a slot, `WarmUp` continues with the remaining ones
- Can be called more than once (useful after Shutdown + reinitialization)

## Best practice

```pascal
// WarmUp with MinSize ensures the pool is never empty
// when the first request arrives
LPool.WarmUp(LOptions.MinSize);
```
