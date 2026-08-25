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
| `MinSize` | Integer | 0 | Mínimo de recursos ociosos mantidos |
| `MaxSize` | Integer | 32 | Hard cap — pool nunca abre mais que isso |
| `AcquireTimeoutMs` | Cardinal | 5000 | Tempo máximo de espera em `Acquire` (ms) |
| `IdleTimeoutMs` | Cardinal | 30000 | Evictar slots idle há mais de N ms |
| `MaxLifetimeMs` | Cardinal | 0 | Reciclar slots mais velhos que N ms (0 = desativado) |
| `ExpirationJitterMs` | Cardinal | 0 | Dispersão aleatória do MaxLifetime (evita thundering herd) |
| `IdleTimeoutJitterMs` | Cardinal | herda `ExpirationJitterMs` | Jitter específico do `IdleTimeoutMs`. Configure explicitamente quando o jitter se aproximar ou ultrapassar o `IdleTimeoutMs`: do contrário a janela de evicção por ociosidade colapsa pra "em qualquer ponto entre ~0 e IdleTimeoutMs" em vez de uma dispersão pequena perto do limite |
| `MaxPendingWaiters` | Integer | 0 | Rejeitar Acquire quando N threads já esperam (0 = ilimitado) |
| `ValidateOnAcquire` | Boolean | True | Chamar `ValidateOnAcquire` antes de entregar o slot |
| `ResetOnRelease` | Boolean | True | Chamar `ResetOnRelease` + `CanRecycle` ao devolver |
| `IdleReusePolicy` | Enum | irpLIFO | `irpLIFO` = prefere slot recente (socket quente); `irpFIFO` = round-robin |
| `HousekeeperIntervalMs` | Cardinal | 0 | Frequência do loop de manutenção, eviction + keep-alive (0 = desativado) |
| `KeepAliveIntervalMs` | Cardinal | 0 | Frequência da sonda de keep-alive em slots ociosos (0 = desativado) |
| `LeakDetectionThresholdMs` | Cardinal | 0 | Emitir `poLeakDetected` se lease durar mais que N ms (0 = desativado) |
| `MetricsEnabled` | Boolean | True | Coletar P95/P99 e contadores de acquire |
| `OnLeakDetected` | Proc | nil | Callback para eventos de leak de lease |
| `OnObservation` | Proc | nil | Callback para eventos estruturados (logs, APM) |

## Por que LIFO é o default?

Com LIFO, o slot retornado mais recentemente é o próximo a ser entregue.
Isso mantém os sockets TCP/TLS "quentes" no nível do OS e reduz latência
em pools parcialmente ociosos. FIFO distribui carga uniformemente mas
pode entregar sockets frios.
