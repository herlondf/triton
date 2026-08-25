# Adapter Contract

The adapter (`ITritonAdapter<T>`) is the only piece you write to teach the pool
how to create, validate and destroy your specific resource.

## Interface

```pascal
ITritonAdapter<T: class> = interface
  function  Name: string;
  function  CreateInstance: T;
  procedure DestroyInstance(AInstance: T);
  function  ValidateOnAcquire(AInstance: T): Boolean;
  function  ValidateDeep(AInstance: T): Boolean;
  function  ResetOnRelease(AInstance: T): Boolean;
  function  CanRecycle(AInstance: T): Boolean;
end;
```

## Hook responsibilities

| Hook | When called | Return |
|------|-------------|--------|
| `Name` | At pool creation (used in logs/observations) | Descriptive pool name |
| `CreateInstance` | When the pool needs a new slot | New resource instance |
| `DestroyInstance` | When evicting or discarding a slot | — (void) |
| `ValidateOnAcquire` | Before handing to caller (if `ValidateOnAcquire=True`) | `False` → pool discards and tries the next slot |
| `ValidateDeep` | Housekeeper keep-alive probe on idle slots (if `KeepAliveIntervalMs>0`) | `False` → slot is discarded as a keep-alive failure |
| `ResetOnRelease` | When receiving the slot back (if `ResetOnRelease=True`) | `False` → pool discards instead of recycling |
| `CanRecycle` | Final gate before placing back in the idle queue | `False` → pool discards |

`ValidateOnAcquire` and `ValidateDeep` are deliberately separate: `ValidateOnAcquire`
runs on every borrow and should be cheap (e.g. check a `Connected` flag or run a
trivial `SELECT 1`), while `ValidateDeep` only runs periodically in the background
and can afford a more expensive check.

## Pool public API (`ITriton<T>`)

Beyond `Acquire` / `TryAcquire` / `WarmUp` / `Shutdown`, the pool exposes:

| Method / Property | Description |
|-------------------|-------------|
| `Snapshot` | Returns a `TTritonMetricsSnapshot` atomic copy |
| `EvictIdle` | Manually triggers idle eviction (same logic as housekeeper) |
| `Options` | Read-only view of the `TTritonOptions` the pool was created with |
| `Adapter` | Reference to the `ITritonAdapter<T>` the pool was created with |

`EvictIdle` is useful in tests or when you want manual eviction control without
the housekeeper running.

## Safety contract

- `CreateInstance` may raise — the pool will not add the slot
- `DestroyInstance` must never raise — wrap with try/except internally
- `ValidateOnAcquire`, `ValidateDeep`, `ResetOnRelease` and `CanRecycle` must never raise
