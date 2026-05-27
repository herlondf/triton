# Observabilidade Básica

```pascal
uses System.TypInfo, Triton.Core.Types;

LOptions.OnObservation := procedure(const AObs: TTritonObservation)
begin
  WriteLn(Format('[pool4d] %s | %s | %s', [
    AObs.PoolName,
    GetEnumName(TypeInfo(TTritonObservationKind), Ord(AObs.Kind)),
    AObs.Detail
  ]));
end;
```

## Lendo o snapshot periodicamente

```pascal
// em um TTimer ou thread de coleta de métricas
var LSnap: TTritonMetricsSnapshot;
begin
  LSnap := LPool.Snapshot;
  WriteLn(Format('idle=%d borrowed=%d p99=%.1fms',
    [LSnap.IdleCount, LSnap.BorrowedCount, LSnap.P99AcquireMs]));
end;
```

## Alertas recomendados

| Condição | Alerta |
|----------|--------|
| `AcquireTimeoutCount` crescendo | Pool subdimensionado ou leak |
| `AcquireRejectedCount` > 0 | `MaxPendingWaiters` atingido — sobrecarga |
| `P99AcquireMs` > SLA | Pool muito pequeno ou recurso lento de criar |
| `ValidationFailureCount` crescendo | Recursos morrendo — checar servidor |
| `poLeakDetected` emitido | Caller não faz Release/Discard no tempo esperado |
