# Housekeeper

The housekeeper is a background thread that runs at a fixed interval to keep
the pool healthy without manual intervention.

## What the housekeeper does

1. **Idle eviction** — discards slots idle for more than `IdleTimeoutMs`
2. **Lifetime eviction** — discards slots older than `MaxLifetimeMs`
3. **Keep-alive** — probes idle slots nearing server-side timeout (calls `ValidateOnAcquire`)
4. **Min replenishment** — recreates slots up to `MinSize` if needed after evictions

## Configuration

```pascal
LOptions.HousekeeperIntervalMs := 30000; // run every 30 s
LOptions.IdleTimeoutMs         := 60000; // evict slots idle for more than 60 s
LOptions.MaxLifetimeMs         := 1800000; // recycle after 30 min
LOptions.ExpirationJitterMs    := 10000; // spread ±10 s to avoid thundering herd
```

## Keep-alive interval

`KeepAliveIntervalMs` controls how often idle slots are probed to prevent
server-side connection drop. The housekeeper calls `ValidateOnAcquire` on each
idle slot when the interval elapses:

```pascal
LOptions.KeepAliveIntervalMs    := 60000;  // probe idle slots every 60 s
LOptions.HousekeeperIntervalMs  := 30000;  // housekeeper runs every 30 s
```

> Set `KeepAliveIntervalMs` ≥ `HousekeeperIntervalMs`. The keep-alive fires
> on housekeeper ticks — if the interval is shorter than the housekeeper cycle,
> it effectively runs every cycle.

A failed probe emits `poKeepAliveFailure` and discards the slot;
`DiscardByKeepAliveFailureCount` is incremented.

## Expiration jitter

Without jitter, all slots created at the same time expire together — causing a
burst of simultaneous `CreateInstance` calls (thundering herd). Jitter pulls
each slot's effective deadline slightly earlier than the configured base, so
expirations spread out over `[MaxLifetimeMs - ExpirationJitterMs, MaxLifetimeMs]`
instead of all landing on the same instant. The same subtractive scheme applies
to `IdleTimeoutMs` via `IdleTimeoutJitterMs` (or `ExpirationJitterMs` if the
former is left at its default, see [Configuration Reference](../02-core-concepts/options-and-defaults.md)).

## Stopping the housekeeper

The housekeeper stops automatically when `LPool.Shutdown` is called.
No manual intervention required.

## Housekeeper errors

Internal exceptions emit `poHousekeeperFailure` via `OnObservation` and are
absorbed — the housekeeper continues on the next iteration.
