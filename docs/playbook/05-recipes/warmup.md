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

- `WarmUp(N)` silently clamps `N` down to `MaxSize` if you pass more
- If `CreateInstance` raises for any slot, `WarmUp` does **not** swallow it: the
  exception propagates to the caller and warm-up stops there. Slots already
  created up to that point are not leaked (the lease safety net discards them,
  see [Lease Semantics](../02-core-concepts/lease-semantics.md)), but they are
  released back as discarded, not kept
- Can be called more than once (useful after Shutdown + reinitialization)

## Best practice

```pascal
// WarmUp with MinSize ensures the pool is never empty
// when the first request arrives
LPool.WarmUp(LOptions.MinSize);
```
