# Opções e Defaults

Use `DefaultTritonOptions` como ponto de partida e ajuste o que precisar.

```pascal
LOptions := DefaultTritonOptions;
LOptions.MinSize  := 2;
LOptions.MaxSize  := 10;
```

## Tabela de opções

| Opção | Tipo | Default | Descrição |
|-------|------|---------|-----------|
| `MinSize` | Integer | 1 | Slots mínimos mantidos vivos pelo housekeeper |
| `MaxSize` | Integer | 10 | Hard cap — pool nunca abre mais que isso |
| `AcquireTimeoutMs` | Integer | 5000 | Tempo máximo de espera em `Acquire` (ms) |
| `IdleTimeoutMs` | Integer | 60000 | Evictar slots idle há mais de N ms |
| `MaxLifetimeMs` | Integer | 1800000 | Reciclar slots mais velhos que N ms |
| `ExpirationJitterMs` | Integer | 10000 | Dispersão aleatória do MaxLifetime (evita thundering herd) |
| `IdleTimeoutJitterMs` | Cardinal | herda `ExpirationJitterMs` | Jitter específico do `IdleTimeoutMs`. Configure explicitamente quando o jitter se aproximar ou ultrapassar o `IdleTimeoutMs` — do contrário a janela de evicção por ociosidade colapsa pra "em qualquer ponto entre ~0 e IdleTimeoutMs" em vez de uma dispersão pequena perto do limite |
| `MaxPendingWaiters` | Integer | 50 | Circuit breaker: rejeitar Acquire quando N threads já esperam |
| `ValidateOnAcquire` | Boolean | True | Chamar `ValidateOnAcquire` antes de entregar o slot |
| `ResetOnRelease` | Boolean | True | Chamar `ResetOnRelease` + `CanRecycle` ao devolver |
| `IdleReusePolicy` | Enum | irpLIFO | `irpLIFO` = prefere slot recente (socket quente); `irpFIFO` = round-robin |
| `HousekeeperIntervalMs` | Integer | 30000 | Frequência do loop de manutenção (eviction + keep-alive) |
| `LeakDetectionThresholdMs` | Integer | 10000 | Emitir `poLeakDetected` se lease durar mais que N ms |
| `MetricsEnabled` | Boolean | True | Coletar P95/P99 e contadores de acquire |
| `OnObservation` | Proc | nil | Callback para eventos estruturados (logs, APM) |

## Por que LIFO é o default?

Com LIFO, o slot retornado mais recentemente é o próximo a ser entregue.
Isso mantém os sockets TCP/TLS "quentes" no nível do OS e reduz latência
em pools parcialmente ociosos. FIFO distribui carga uniformemente mas
pode entregar sockets frios.
