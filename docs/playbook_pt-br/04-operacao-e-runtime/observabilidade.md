# Observabilidade

O Triton emite eventos estruturados via `OnObservation` nos caminhos lentos e
de falha — nunca no caminho feliz, para não impactar latência.

## Configuração

```pascal
LOptions.OnObservation := procedure(const AObs: TTritonObservation)
begin
  // encaminhe para seu logger, APM ou console
  Logger.Warn('[triton] %s | %s | %s', [
    AObs.PoolName,
    GetEnumName(TypeInfo(TTritonObservationKind), Ord(AObs.Kind)),
    AObs.Detail
  ]);
end;
```

## Tipos de observação (`TTritonObservationKind`)

| Evento | Quando ocorre |
|--------|--------------|
| `poAcquireTimeout` | `Acquire` esgotou `AcquireTimeoutMs` sem receber slot |
| `poAcquireRejected` | `MaxPendingWaiters` atingido — acquire rejeitado imediatamente |
| `poValidationFailure` | `ValidateOnAcquire` retornou `False` para um slot idle |
| `poResetFailure` | `ResetOnRelease` retornou `False` |
| `poRecycleFailure` | `CanRecycle` retornou `False` |
| `poCreateFailure` | `CreateInstance` lançou exceção |
| `poKeepAliveFailure` | Probe de keep-alive falhou num slot idle |
| `poLeakDetected` | Lease mantido além de `LeakDetectionThresholdMs` |
| `poHousekeeperFailure` | Erro interno no loop de manutenção |

## Callback OnLeakDetected

Além de `OnObservation`, um callback dedicado dispara a cada leak detectado.
Repare que a assinatura é diferente: ele recebe a mensagem já formatada como
string, não um `TTritonObservation`:

```pascal
LOptions.OnLeakDetected := procedure(const AMessage: string)
begin
  // caminho direto — sem precisar filtrar por Kind
  APM.Incident('pool.leak', AMessage);
end;
```

Tanto `OnLeakDetected` quanto `OnObservation` disparam para o mesmo evento.
Use `OnLeakDetected` quando quiser um handler focado sem filtrar o stream de observações.

## Boas práticas

- Wire `OnObservation` a um logger estruturado (ex.: Serilog via bridge, DataDog, etc.)
- Trate `poLeakDetected` como alerta de qualidade de código — indica caller que
  não fez Release/Discard dentro do tempo esperado
- `poAcquireRejected` indica que `MaxPendingWaiters` está calibrado muito baixo
  ou que o pool precisa de `MaxSize` maior
