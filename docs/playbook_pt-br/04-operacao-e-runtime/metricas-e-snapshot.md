# Métricas e Snapshot

`LPool.Snapshot` retorna um `TTritonMetricsSnapshot` — cópia atômica do estado
atual. Pode ser chamado a qualquer momento sem impactar o pool.

Habilite com `LOptions.MetricsEnabled := True` (default).
P95/P99 são calculados no momento do Snapshot sobre uma janela deslizante de até 2048 amostras
(1 a cada 32 acquires é amostrado).

## Campos do snapshot

```pascal
LSnap := LPool.Snapshot;
```

### Contadores de slot

| Campo | Descrição |
|-------|-----------|
| `IdleCount` | Slots disponíveis na fila idle |
| `BorrowedCount` | Slots em uso por callers |
| `WaitingCount` | Threads aguardando um slot |
| `CreatedCount` | Total de slots já criados (inclui evictados) |
| `PeakCreatedCount` | Pico histórico de slots criados simultaneamente |
| `PeakBorrowedCount` | Pico histórico de slots emprestados simultaneamente |
| `PeakWaitingCount` | Pico histórico de threads aguardando simultaneamente |

### Contadores de acquire

| Campo | Descrição |
|-------|-----------|
| `AcquireSuccessCount` | Total de acquires bem-sucedidos |
| `AcquireTimeoutCount` | Total de acquires que expiraram |
| `AcquireRejectedCount` | Total de acquires rejeitados por backpressure (`MaxPendingWaiters`) |
| `CreateFailureCount` | Total de falhas de `CreateInstance` |

### Contadores de descarte

| Campo | Descrição |
|-------|-----------|
| `DiscardCount` | Total de slots descartados (qualquer motivo) |
| `DiscardByCallerCount` | Descartados por `Discard` do caller |
| `DiscardByShutdownCount` | Descartados durante `Shutdown` |
| `DiscardByLifetimeCount` | Descartados por `MaxLifetimeMs` |
| `DiscardByValidationCount` | Descartados por `ValidateOnAcquire` retornando `False` |
| `DiscardByResetFailureCount` | Descartados por `ResetOnRelease` retornando `False` |
| `DiscardByRecycleFailureCount` | Descartados por `CanRecycle` retornando `False` |
| `DiscardByKeepAliveFailureCount` | Descartados por falha na sonda de keep-alive |

### Contadores de saúde

| Campo | Descrição |
|-------|-----------|
| `ValidationFailureCount` | Total de falhas de `ValidateOnAcquire` |
| `ResetFailureCount` | Total de falhas de `ResetOnRelease` |
| `KeepAliveSuccessCount` | Total de sondas de keep-alive bem-sucedidas |
| `KeepAliveFailureCount` | Total de sondas de keep-alive que falharam |
| `LeakDetectedCount` | Total de eventos de leak de lease emitidos |

### Latência

| Campo | Descrição |
|-------|-----------|
| `AverageAcquireMs` | Média de tempo de acquire (ms) |
| `P95AcquireMs` | Percentil 95 de acquire (ms) |
| `P99AcquireMs` | Percentil 99 de acquire (ms) |

## Exposição para monitoramento

```pascal
// em um TTimer ou endpoint /metrics
LSnap := LPool.Snapshot;
Metrics.Gauge('pool.idle',         LSnap.IdleCount);
Metrics.Gauge('pool.borrowed',     LSnap.BorrowedCount);
Metrics.Gauge('pool.waiting',      LSnap.WaitingCount);
Metrics.Counter('pool.timeouts',   LSnap.AcquireTimeoutCount);
Metrics.Counter('pool.rejected',   LSnap.AcquireRejectedCount);
Metrics.Histogram('pool.p99_ms',   LSnap.P99AcquireMs);
```
