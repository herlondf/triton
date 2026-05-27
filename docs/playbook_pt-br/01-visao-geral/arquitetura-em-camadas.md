# Arquitetura em camadas

```
┌─────────────────────────────────────────────────────┐
│                  Código da aplicação                │
│          LPool.Acquire / LLease.Release             │
└───────────────────────┬─────────────────────────────┘
                        │ ITriton<T>
┌───────────────────────▼─────────────────────────────┐
│                    Triton.Core                      │
│  TTriton<T>  ·  Slot state machine  ·  Housekeeper  │
│  Métricas P95/P99  ·  Backpressure  ·  LeakDetect   │
└───────────────────────┬─────────────────────────────┘
                        │ ITritonAdapter<T>
┌───────────────────────▼─────────────────────────────┐
│                    Adapters                         │
│  FireDAC  ·  THTTPClient  ·  TIdSMTP  ·  Custom…    │
└─────────────────────────────────────────────────────┘
```

## Módulos principais

| Unidade | Responsabilidade |
|---------|-----------------|
| `Triton.Core` | Motor do pool: slots, filas, semáforos, housekeeper |
| `Triton.Core.Interfaces` | `ITriton<T>`, `ITritonLease<T>` |
| `Triton.Adapter.Interfaces` | `ITritonAdapter<T>` — contrato do adapter |
| `Triton.Core.Options` | `TTritonOptions`, `DefaultTritonOptions` |
| `Triton.Core.Types` | Enums, `TTritonMetricsSnapshot`, `TTritonObservation` |
| `Triton.Consts` | Constantes de mensagens e tuning |
| `Triton.Adapter.FireDAC` | Adapter para `TFDConnection` |
| `Triton.Adapter.NetHTTP` | Adapter para `THTTPClient` |
| `Triton.Adapter.SMTP` | Adapter para `TIdSMTP` |
