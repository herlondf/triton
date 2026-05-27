# Slot State Machine

Cada recurso no pool vive em um `TTritonSlot` com estado atômico.

```
         CreateInstance
              │
              ▼
           [idle] ◄────────────────────────────────────┐
              │                                        │
        Acquire/TryAcquire                     Release + CanRecycle
              │                                        │
              ▼                                        │
         [reserved]  ── ValidateOnAcquire falhou ──► [evicting]
              │                                        │
         entregue ao caller                      DestroyInstance
              │
              ▼
         [borrowed]
              │
        ┌─────┴──────┐
     Release       Discard
        │              │
        ▼              ▼
   ResetOnRelease  [evicting]
        │              │
   CanRecycle?    DestroyInstance
    sim │ não
        │    └──► [evicting]
        ▼
      [idle]
```

## Estados

| Estado | Significado |
|--------|-------------|
| `idle` | Disponível na fila de espera |
| `reserved` | Reservado atomicamente, ainda não entregue ao caller |
| `borrowed` | Em uso pela thread que chamou `Acquire` |
| `evicting` | Sendo destruído (idle timeout, max lifetime, shutdown, discard) |
| `disposed` | Finalizado — o slot não existe mais no pool |

A transição de `idle` → `reserved` é atômica (via `TInterlocked`), garantindo
que dois threads concorrentes nunca recebam o mesmo slot.
