# Slot State Machine

Each resource in the pool lives in a `TTritonSlot` with an atomic state field.

```
         CreateInstance
              │
              ▼
           [idle] ◄────────────────────────────────────┐
              │                                        │
        Acquire/TryAcquire                     Release + CanRecycle
              │                                        │
              ▼                                        │
         [reserved]  ── ValidateOnAcquire failed ──► [evicting]
              │                                        │
         handed to caller                        DestroyInstance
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
    yes │ no
        │    └──► [evicting]
        ▼
      [idle]
```

## States

| State | Meaning |
|-------|---------|
| `idle` | Available in the idle queue |
| `reserved` | Atomically reserved, not yet handed to caller |
| `borrowed` | In use by the thread that called `Acquire` |
| `evicting` | Being destroyed (idle timeout, max lifetime, shutdown, discard) |
| `disposed` | Finalized — slot no longer exists in the pool |

The `idle → reserved` transition is atomic (via `TInterlocked`), guaranteeing
that two concurrent threads never receive the same slot.
