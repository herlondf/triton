# Acquire, Release and Discard

## Required pattern

```pascal
LLease := LPool.Acquire; // blocks up to AcquireTimeoutMs
try
  LLease.Instance.ExecuteQuery('SELECT 1');
  LLease.Release; // returns the healthy resource to the pool
except
  LLease.Discard; // destroys — does not recycle a corrupted resource
  raise;
end;
LLease := nil;
```

## Why try/except is mandatory

If an exception escapes without `Discard`, the lease's last interface reference
still drops when the variable goes out of scope, and the pool's safety net
reclaims the slot as an implicit `Discard` (see [Lease Semantics](../02-core-concepts/lease-semantics.md))
rather than corrupting the pool with a resource left in a possibly invalid state
(open transaction, pending cursor). But relying on that net means you lose the
`LLease.Discard` call site in a stack trace and any chance to log the specific
failure before the resource is torn down; call `Discard` explicitly so the slot
is reclaimed immediately and observably, not on next garbage collection of the
interface reference.

## Acquire with timeout

`Acquire` waits up to `AcquireTimeoutMs` ms. If it expires, raises `ETritonAcquireTimeout`.

```pascal
try
  LLease := LPool.Acquire;
except
  on E: ETritonAcquireTimeout do
  begin
    // return 503 or try an alternative route
    raise;
  end;
end;
```

## Discard vs Release

```pascal
// Release: healthy resource → ResetOnRelease → CanRecycle → idle queue
LLease.Release;

// Discard: compromised resource → DestroyInstance → pool creates a fresh one next time
L1.Instance.Healthy := False;
LLease.Discard;
```
