# Backpressure

O pool tem dois mecanismos de backpressure para proteger o sistema em sobrecarga.

## 1. MaxPendingWaiters — circuit breaker

Quando todos os slots estão emprestados, threads extras ficam aguardando.
`MaxPendingWaiters` define o limite desta fila.

```pascal
LOptions.MaxPendingWaiters := 20; // mais de 20 threads esperando → rejeitar
```

Quando o limite é atingido, novos `Acquire` lançam exceção imediatamente
(sem esperar `AcquireTimeoutMs`) e emitem `poAcquireRejected`.

## 2. TryAcquire — retorno imediato

Para caminhos críticos onde você prefere um erro rápido a uma espera:

```pascal
if LPool.TryAcquire(0, LLease) then  // 0 ms = sem espera
begin
  try
    LLease.Instance.DoWork;
    LLease.Release;
  except
    LLease.Discard;
  end;
  LLease := nil;
end
else
  // retornar 503 para o cliente
```

`TryAcquire(N, LLease)` com `N > 0` espera até N ms antes de retornar `False`.

## Calibração

| Sintoma | Ajuste |
|---------|--------|
| Muitos `poAcquireRejected` | Aumentar `MaxSize` ou `MaxPendingWaiters` |
| Muitos `poAcquireTimeout` | Aumentar `AcquireTimeoutMs` ou `MaxSize` |
| Pool sempre cheio | Investigar leaks (`poLeakDetected`) ou aumentar `MaxSize` |
| Pool raramente usa todos os slots | Reduzir `MaxSize` para economizar recursos |
