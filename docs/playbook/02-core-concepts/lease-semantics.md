# Lease Semantics

A **lease** (`ITritonLease<T>`) is a temporary ownership contract over a resource.
While active, the resource belongs exclusively to the thread that acquired it.

## Lifecycle

```pascal
LLease := LPool.Acquire;       // pool reserves a slot and hands it to the caller
try
  LLease.Instance.DoSomething; // use the resource via .Instance
  LLease.Release;              // returns to pool (ResetOnRelease called first)
except
  LLease.Discard;              // slot destroyed — pool creates a fresh one next time
  raise;
end;
LLease := nil;
```

## Release vs Discard

| Action | When to use | What happens |
|--------|-------------|-------------|
| `Release` | Resource is healthy | `ResetOnRelease` → `CanRecycle` → back to idle queue |
| `Discard` | Resource is corrupted or broken | Slot destroyed immediately, not recycled |

## Golden rule

Always call `Discard` inside the `except` block. Returning a resource in an
invalid state to the pool contaminates the next thread that receives that slot.

## What if you forget to call Release or Discard?

The pool still reclaims the slot: when the last interface reference to the
lease drops (the `LLease := nil` above, or the variable simply going out of
scope) without `Release`/`Discard` ever having been called, the pool treats
it as an implicit `Discard` — the resource is destroyed, not silently lost.
This is a safety net, not a substitute for calling `Release`/`Discard`
yourself: you still won't get a stack trace pointing at the offending
`Acquire`, and this path is also what makes leak detection (below) fire even
when the caller never explicitly releases. See [Leak detection](../04-operations/leak-detection.md)
for the full mechanism.

## IsReleased

`ITritonLease<T>` exposes an `IsReleased` property that returns `True` after
`Release` or `Discard` has been called. Useful for defensive guards:

```pascal
if not LLease.IsReleased then
  LLease.Discard;
```

## Leak detection

If a lease is held beyond `LeakDetectionThresholdMs`, the pool emits a
`poLeakDetected` observation via `OnObservation` **and** calls `OnLeakDetected`
if wired. This does not force release — it is a signal for your logger or APM agent.
