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

If an exception escapes without `Discard`, the lease lives as a local interface
variable and will eventually be released by the interface reference count —
returning a possibly invalid resource (open transaction, pending cursor) to the pool.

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
