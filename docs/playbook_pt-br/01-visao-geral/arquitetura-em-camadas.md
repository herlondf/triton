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
| `Triton.Core.Sync` | Primitivas de sync próprias (`TTritonSpinLock`, `TTritonEvent`) usadas no lugar de `TCriticalSection`/`TSemaphore` no caminho quente |
| `Triton.Core.AsyncPool` | Wrapper assíncrono e per-core em torno do `ITriton<T>` para servidores shared-nothing (usado pelo Poseidon); ainda não coberto em outra parte deste playbook |
| `Triton.Adapter.FireDAC` | Adapter para `TFDConnection` |
| `Triton.Adapter.NetHTTP` | Adapter para `THTTPClient` |
| `Triton.Adapter.SMTP` | Adapter para `TIdSMTP` |
