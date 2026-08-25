# Options and Defaults

Use `DefaultTritonOptions` as a starting point and override what you need.

```pascal
LOptions := DefaultTritonOptions;
LOptions.MinSize  := 2;
LOptions.MaxSize  := 10;
```

## Options reference

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `MinSize` | Integer | 0 | Minimum slots kept alive by the housekeeper |
| `MaxSize` | Integer | 32 | Hard cap — pool never opens more than this |
| `AcquireTimeoutMs` | Cardinal | 5000 | Max wait time in `Acquire` (ms) |
| `IdleTimeoutMs` | Cardinal | 30000 | Evict slots idle for more than N ms |
| `MaxLifetimeMs` | Cardinal | 0 | Recycle slots older than N ms (0 = disabled) |
| `ExpirationJitterMs` | Cardinal | 0 | Random spread on MaxLifetime to avoid thundering herd |
| `IdleTimeoutJitterMs` | Cardinal | High(Cardinal) (inherit `ExpirationJitterMs`) | Jitter for `IdleTimeoutMs` specifically. Set it explicitly instead of relying on `ExpirationJitterMs` once the jitter value approaches or exceeds `IdleTimeoutMs` — otherwise the idle-eviction window collapses to "anywhere from ~0 to IdleTimeoutMs" instead of a small stagger near the boundary |
| `MaxPendingWaiters` | Integer | 0 | Circuit breaker: reject Acquire when N threads are already waiting (0 = unlimited) |
| `ValidateOnAcquire` | Boolean | True | Call `ValidateOnAcquire` before handing the slot to the caller |
| `ResetOnRelease` | Boolean | True | Call `ResetOnRelease` + `CanRecycle` on slot return |
| `IdleReusePolicy` | Enum | irpLIFO | `irpLIFO` = prefer recently-used slots (warm sockets); `irpFIFO` = round-robin |
| `HousekeeperIntervalMs` | Cardinal | 0 | Background maintenance loop interval (0 = disabled) |
| `KeepAliveIntervalMs` | Cardinal | 0 | Idle slot keep-alive probe interval (0 = disabled) |
| `LeakDetectionThresholdMs` | Cardinal | 0 | Emit `poLeakDetected` if a lease exceeds N ms (0 = disabled) |
| `MetricsEnabled` | Boolean | True | Collect P95/P99 acquire latency and counters |
| `OnLeakDetected` | Proc | nil | Callback for lease leak events |
| `OnObservation` | Proc | nil | Callback for structured pool events (logs, APM) |

## Why LIFO is the default

With LIFO, the most recently returned slot is the next to be delivered.
This keeps TCP/TLS sockets "warm" at the OS level and reduces latency in
partially-idle pools. FIFO distributes load more evenly but may deliver cold sockets.
