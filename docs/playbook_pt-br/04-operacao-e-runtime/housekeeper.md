# Housekeeper

O housekeeper é uma thread de background que roda em intervalo fixo para
manter o pool saudável sem intervenção manual.

## O que o housekeeper faz

1. **Idle eviction** — descarta slots idle há mais de `IdleTimeoutMs`
2. **Lifetime eviction** — descarta slots mais velhos que `MaxLifetimeMs`
3. **Keep-alive** — testa slots idle próximos ao timeout do servidor (chama `ValidateOnAcquire`)
4. **Min replenishment** — recria slots até `MinSize` se necessário após evictions

## Configuração

```pascal
LOptions.HousekeeperIntervalMs := 30000; // rodar a cada 30 s
LOptions.IdleTimeoutMs         := 60000; // evictar slots idle há mais de 60 s
LOptions.MaxLifetimeMs         := 1800000; // reciclar após 30 min
LOptions.ExpirationJitterMs    := 10000; // dispersar ±10 s para evitar thundering herd
```

## Intervalo de keep-alive

`KeepAliveIntervalMs` controla com que frequência slots idle são sondados para
evitar que o servidor derrube a conexão. O housekeeper chama `ValidateOnAcquire`
em cada slot idle quando o intervalo expira:

```pascal
LOptions.KeepAliveIntervalMs    := 60000;  // sondar slots idle a cada 60 s
LOptions.HousekeeperIntervalMs  := 30000;  // housekeeper roda a cada 30 s
```

> Defina `KeepAliveIntervalMs` ≥ `HousekeeperIntervalMs`. O keep-alive dispara
> nos ticks do housekeeper — se o intervalo for menor que o ciclo do housekeeper,
> na prática roda em todo ciclo.

Uma sonda que falha emite `poKeepAliveFailure` e descarta o slot;
`DiscardByKeepAliveFailureCount` é incrementado.

## Jitter de expiração

Sem jitter, todos os slots criados ao mesmo tempo expiram juntos — causando
um pico de `CreateInstance` simultâneos (thundering herd). O jitter antecipa
o deadline efetivo de cada slot em relação à base configurada, então as
expirações se espalham em `[MaxLifetimeMs - ExpirationJitterMs, MaxLifetimeMs]`
em vez de todas caírem no mesmo instante. O mesmo esquema subtrativo vale para
`IdleTimeoutMs` via `IdleTimeoutJitterMs` (ou `ExpirationJitterMs`, se o primeiro
ficar no default, veja a [Referência de Configuração](../02-conceitos-core/opcoes-e-defaults.md)).

## Parando o housekeeper

O housekeeper para automaticamente ao chamar `LPool.Shutdown`. Não é necessário
intervenção manual.

## Erros no housekeeper

Exceções internas emitem `poHousekeeperFailure` via `OnObservation` e são
absorvidas — o housekeeper continua rodando na próxima iteração.
