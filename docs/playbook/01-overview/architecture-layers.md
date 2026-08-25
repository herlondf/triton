# Architecture Layers

```
┌─────────────────────────────────────────────────────┐
│               Application / Sample / Test           │
│          LPool.Acquire / LLease.Release             │
└───────────────────────┬─────────────────────────────┘
                        │ ITriton<T>
┌───────────────────────▼─────────────────────────────┐
│                    Triton.Core                      │
│  TTriton<T>  ·  Slot state machine  ·  Housekeeper  │
│  P95/P99 metrics  ·  Backpressure  ·  LeakDetect    │
└───────────────────────┬─────────────────────────────┘
                        │ ITritonAdapter<T>
┌───────────────────────▼─────────────────────────────┐
│                    Adapters                         │
│  FireDAC  ·  THTTPClient  ·  TIdSMTP  ·  Custom…    │
└─────────────────────────────────────────────────────┘
```

## Key modules

| Unit | Responsibility |
|------|---------------|
| `Triton.Core` | Pool engine: slots, queues, semaphores, housekeeper |
| `Triton.Core.Interfaces` | `ITriton<T>`, `ITritonLease<T>` |
| `Triton.Adapter.Interfaces` | `ITritonAdapter<T>` — adapter contract |
| `Triton.Core.Options` | `TTritonOptions`, `DefaultTritonOptions` |
| `Triton.Core.Types` | Enums, `TTritonMetricsSnapshot`, `TTritonObservation` |
| `Triton.Consts` | Message constants and tuning values |
| `Triton.Core.Sync` | Custom sync primitives (`TTritonSpinLock`, `TTritonEvent`) used instead of `TCriticalSection`/`TSemaphore` on the hot path |
| `Triton.Core.AsyncPool` | Non-blocking, per-core async wrapper around `ITriton<T>` for shared-nothing servers (used by Poseidon); not yet covered elsewhere in this playbook |
| `Triton.Adapter.FireDAC` | Adapter for `TFDConnection` |
| `Triton.Adapter.NetHTTP` | Adapter for `THTTPClient` |
| `Triton.Adapter.SMTP` | Adapter for `TIdSMTP` |
