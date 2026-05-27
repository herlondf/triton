# Thread Safety

## Pool guarantees

- `Acquire`, `TryAcquire`, `Release`, `Discard` and `Snapshot` are thread-safe
- The `idle → reserved` transition is atomic via `TInterlocked` — two threads
  never receive the same slot
- `OnObservation` may be called from any thread — your implementation must be thread-safe

## What is NOT thread-safe

- **The resource instance itself** (`LLease.Instance`) — the resource belongs
  to the thread that called `Acquire` until `Release` or `Discard`
- Sharing the same `ITritonLease<T>` between threads is a design error

## Correct pattern with multiple threads

Each thread does its own `Acquire` / `Release`:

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

// Thread B (simultaneous — receives a different slot)
LLeaseB := LPool.Acquire;
try
  LLeaseB.Instance.DoWork;
  LLeaseB.Release;
except
  LLeaseB.Discard; raise;
end;
LLeaseB := nil;
```

## Shutdown during active operations

`Shutdown` stops new `Acquire` calls (raises exception) and waits for active
leases to be returned via `Release`/`Discard`. It does not force-release leases
in use.
