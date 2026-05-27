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
| `Triton.Adapter.FireDAC` | Adapter for `TFDConnection` |
| `Triton.Adapter.NetHTTP` | Adapter for `THTTPClient` |
| `Triton.Adapter.SMTP` | Adapter for `TIdSMTP` |
