# Thread Safety

## Garantias do pool

- `Acquire`, `TryAcquire`, `Release`, `Discard` e `Snapshot` são thread-safe
- A transição `idle → reserved` é atômica via `TInterlocked` — dois threads
  nunca recebem o mesmo slot
- `OnObservation` pode ser chamado de qualquer thread — sua implementação
  deve ser thread-safe

## O que NÃO é thread-safe

- **A instância do recurso em si** (`LLease.Instance`) — o recurso pertence
  à thread que fez `Acquire` até `Release` ou `Discard`
- Compartilhar o mesmo `ITritonLease<T>` entre threads é um erro de design

## Padrão correto em múltiplas threads

Cada thread faz seu próprio `Acquire` / `Release`:

```pascal
// Thread A
LLeaseA := LPool.Acquire;
try
  LLeaseA.Instance.DoWork;
  LLeaseA.Release;
except
  LLeaseA.Discard; raise;
end;
LLeaseA := nil;

// Thread B (simultâneo — recebe um slot diferente)
LLeaseB := LPool.Acquire;
try
  LLeaseB.Instance.DoWork;
  LLeaseB.Release;
except
  LLeaseB.Discard; raise;
end;
LLeaseB := nil;
```

## Shutdown durante operação

`Shutdown` para novos `Acquire` (lança exceção) e aguarda os leases ativos
serem devolvidos via `Release`/`Discard`. Não força liberação de leases em uso.
