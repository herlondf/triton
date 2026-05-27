# Triton

<p align="center">
  <img src="docs/logo.png" alt="Triton" width="200">
</p>

<p align="center">
  <strong>High-performance generic resource pool for Delphi</strong><br>
  Lease semantics, backpressure, LIFO/FIFO, structured metrics and pluggable adapters.
</p>

<p align="center">
  <a href="./LICENSE">MIT</a> •
  <a href="./docs/playbook/README.md">Playbook</a> •
  <a href="./docs/CONTRIBUTING.md">Contributing</a>
</p>

---

Triton is a production-grade, generic resource pool library for Delphi. It was built to replace legacy pool implementations that suffer from global write locks on the hot path, unbounded growth, and no native observability. Inspired by [HikariCP](https://github.com/brettwooldridge/HikariCP), [Apache Commons Pool 2](https://commons.apache.org/proper/commons-pool/), and [Npgsql](https://github.com/npgsql/npgsql), Triton takes the same ideas seriously in Delphi.

---

## Why Triton?

Legacy Delphi pools typically:

- Acquire and select items inside a **global write lock** — every thread serializes on creation
- Do **O(n) linear search** to find an idle item
- Have **no real `MaxSize`** — under load, the pool just keeps growing
- Offer **no backpressure** — threads pile up without a circuit breaker
- Mix **infrastructure concerns with resource-specific policy**
- Have **no native metrics** — you cannot observe what is happening

Triton addresses all of these by separating the pool core from adapter policy, enforcing atomic slot reservation, and providing structured observability from the ground up.

---

## Key Features

| Feature | Description |
|---------|-------------|
| **Atomic lease** | A slot is reserved before any instance is handed to the caller — no two leases can hold the same resource |
| **Backpressure** | `MaxPendingWaiters` rejects acquire attempts when the wait queue is full, returning a fast failure instead of stalling |
| **WarmUp** | Pre-allocates a configured number of resources before the server starts accepting traffic |
| **LIFO / FIFO** | Configurable idle reuse policy — LIFO favors recently-used ("warm") connections; FIFO gives fairness |
| **Lease semantics** | The caller holds an `ITritonLease<T>`; calling `Release` recycles, `Discard` destroys |
| **ValidateOnAcquire** | Adapter runs a health check before delivering a resource; failed connections are replaced transparently |
| **ResetOnRelease** | Adapter cleans resource state (e.g. rollback) before returning it to the idle queue |
| **Leak detection** | Leases held longer than `LeakDetectionThresholdMs` emit a structured observation and increment a counter |
| **Keep-alive** | Background maintenance probes idle connections periodically to keep them healthy |
| **Housekeeper** | Internal lightweight worker calls eviction and keep-alive outside the hot path |
| **Structured metrics** | `Snapshot()` returns a full `TTritonMetricsSnapshot` with counters, peaks, and percentiles |
| **Pluggable observability** | `OnObservation` emits structured events on slow paths and failures — no coupling to any logging backend |
| **Generic core** | `TTriton<T>` works with any resource type via a typed `ITritonAdapter<T>` |

---

## Architecture

Triton is organized in three layers. Each layer depends only on the one below it.

```
Samples / Tests
       │
       ▼
   Adapters          ← resource-specific policies (FireDAC, THTTPClient, TIdSMTP, custom…)
       │
       ▼
 Adapter base        ← ITritonAdapter<T> lifecycle hooks contract
       │
       ▼
    Core             ← concurrency, slot state machine, queue, capacity, metrics
```

**The core does not know about connections, transactions, or drivers.** It coordinates slot state, concurrency, capacity, wait queues, timeouts, lifetimes, and metrics. The adapter decides how to create, validate, reset, and destroy the resource.

---

## Quick Start

### 1. Define an adapter for your resource

```delphi
uses Triton.Core, Triton.Adapter.Interfaces;

type
  TMyAdapter = class(TInterfacedObject, ITritonAdapter<TMyConnection>)
  public
    function  CreateInstance: TMyConnection;
    procedure DestroyInstance(AInstance: TMyConnection);
    function  ValidateOnAcquire(AInstance: TMyConnection): Boolean;
    function  ResetOnRelease(AInstance: TMyConnection): Boolean;
    function  CanRecycle(AInstance: TMyConnection): Boolean;
    function  Name: string;
  end;
```

### 2. Create and warm up the pool

```delphi
uses Triton.Core, Triton.Core.Options;

var
  LOptions: TTritonOptions;
  LPool: ITriton<TMyConnection>;
begin
  LOptions := DefaultTritonOptions;
  LOptions.MinSize              := 5;
  LOptions.MaxSize              := 20;
  LOptions.AcquireTimeoutMs     := 3000;
  LOptions.IdleTimeoutMs        := 60000;
  LOptions.MaxLifetimeMs        := 1800000;
  LOptions.MaxPendingWaiters    := 50;
  LOptions.ValidateOnAcquire    := True;
  LOptions.ResetOnRelease       := True;
  LOptions.IdleReusePolicy      := irpLIFO;
  LOptions.HousekeeperIntervalMs := 30000;

  LPool := TTriton<TMyConnection>.New(TMyAdapter.Create, LOptions);
  LPool.WarmUp(LOptions.MinSize);
end;
```

### 3. Acquire and release

```delphi
var
  LLease: ITritonLease<TMyConnection>;
begin
  LLease := LPool.Acquire;
  try
    DoWork(LLease.Instance);
    LLease.Release;   // resets state, returns resource to the idle queue
  except
    LLease.Discard;   // destroys the slot — pool creates a fresh one next time
    raise;
  end;
  LLease := nil;
end;
```

### 4. Non-blocking acquire (with backpressure)

```delphi
var
  LLease: ITritonLease<TMyConnection>;
begin
  if not LPool.TryAcquire(500, LLease) then
  begin
    // pool exhausted — return 503, use a fallback, etc.
    Exit;
  end;
  try
    DoWork(LLease.Instance);
    LLease.Release;
  except
    LLease.Discard;
    raise;
  end;
  LLease := nil;
end;
```

---

## Configuration Reference

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `MinSize` | Integer | 0 | Minimum number of idle resources to maintain |
| `MaxSize` | Integer | 32 | Maximum total resources the pool will create |
| `AcquireTimeoutMs` | Cardinal | 5000 | How long to wait for an available resource (ms) |
| `IdleTimeoutMs` | Cardinal | 30000 | How long a resource can sit idle before eviction (ms) |
| `MaxLifetimeMs` | Cardinal | 0 | Maximum lifetime of any resource (ms); 0 = disabled |
| `ExpirationJitterMs` | Cardinal | 0 | Random jitter added to lifetime to prevent synchronized expiration |
| `LeakDetectionThresholdMs` | Cardinal | 0 | Emit observation if a lease is held longer than this (0 = disabled) |
| `KeepAliveIntervalMs` | Cardinal | 0 | How often to probe idle resources (0 = disabled) |
| `HousekeeperIntervalMs` | Cardinal | 0 | How often the background worker runs maintenance (0 = disabled) |
| `IdleReusePolicy` | Enum | `irpLIFO` | `irpLIFO` (most recently used first) or `irpFIFO` |
| `MaxPendingWaiters` | Integer | 0 | Max threads waiting for a resource; 0 = unlimited |
| `ValidateOnAcquire` | Boolean | True | Run `adapter.ValidateOnAcquire` before delivering a resource |
| `ResetOnRelease` | Boolean | True | Run `adapter.ResetOnRelease` before returning a resource to idle |
| `MetricsEnabled` | Boolean | True | Collect detailed acquire latency percentiles and peaks |
| `OnLeakDetected` | Callback | nil | Called when a suspected lease leak is detected |
| `OnObservation` | Callback | nil | Receives structured `TTritonObservation` events |

---

## Adapter Contract

Implement `ITritonAdapter<T>` to pool any resource:

| Method | Responsibility |
|--------|---------------|
| `CreateInstance` | Allocate and connect a new resource |
| `DestroyInstance` | Safely free the resource |
| `ValidateOnAcquire` | Health check before delivery (e.g. `SELECT 1`) |
| `ResetOnRelease` | Clean resource state before reuse (e.g. `ROLLBACK`) |
| `CanRecycle` | Return `False` to discard instead of recycling |
| `Name` | Human-readable adapter name for diagnostics |

### Included Adapters

| Adapter | Resource | Unit |
|---------|----------|------|
| `TTritonFireDACAdapter` | `TFDConnection` — any FireDAC driver (PG, MSSQL, MySQL, Oracle…) | `Triton.Adapter.FireDAC` |
| `TTritonNetHTTPAdapter` | `THTTPClient` — Delphi built-in HTTP client, zero extra deps | `Triton.Adapter.NetHTTP` |
| `TTritonSMTPAdapter` | `TIdSMTP` — Indy SMTP with SSL/STARTTLS support | `Triton.Adapter.SMTP` |

---

## Metrics and Observability

`LPool.Snapshot` returns a `TTritonMetricsSnapshot`:

```delphi
var S := LPool.Snapshot;
WriteLn('Idle    : ', S.IdleCount);
WriteLn('Borrowed: ', S.BorrowedCount);
WriteLn('P95 acq : ', S.P95AcquireMs:0:2, 'ms');
WriteLn('Rejected: ', S.AcquireRejectedCount);
WriteLn('Leaks   : ', S.LeakDetectedCount);
```

For event-driven observability, wire up `OnObservation`:

```delphi
LOptions.OnObservation := procedure(const AObs: TTritonObservation)
begin
  // forward to your logging/tracing backend
  Logger.Warn('[%s] %s: %s', [
    AObs.PoolName,
    GetEnumName(TypeInfo(TTritonObservationKind), Ord(AObs.Kind)),
    AObs.Detail
  ]);
end;
```

Observation kinds emitted by the core:

| Kind | When |
|------|------|
| `poAcquireTimeout` | Acquire timed out waiting for a slot |
| `poAcquireRejected` | `MaxPendingWaiters` quota reached |
| `poCreateFailure` | Adapter failed to create a new instance |
| `poValidationFailure` | `ValidateOnAcquire` returned `False` |
| `poResetFailure` | `ResetOnRelease` raised an exception |
| `poRecycleFailure` | `CanRecycle` returned `False` or raised |
| `poKeepAliveFailure` | Keep-alive probe failed |
| `poLeakDetected` | Lease held longer than `LeakDetectionThresholdMs` |
| `poHousekeeperFailure` | Background maintenance cycle raised an exception |

---

## Building

The project uses Delphi 12 (RAD Studio). No external runtime dependencies beyond the Delphi RTL — adapters require only what they wrap (FireDAC, IndyProtocols).

Open any `.dproj` directly in the Delphi IDE, or build via MSBuild:

```powershell
msbuild samples\01-fake-adapter\Triton.Sample.Fake.dproj /p:Config=Release /p:Platform=Win32
```

---

## Tests

The DUnitX suite lives in `tests/` and covers 24 test cases:

- Core lifecycle (create, acquire, release, discard, shutdown)
- Timeout and rejection under concurrency
- `MaxLifetimeMs`, `ExpirationJitterMs`, `IdleTimeoutMs`
- `WarmUp`, `EvictIdle`, `KeepAlive`
- Leak detection threshold and callback
- `IdleReusePolicy` (FIFO and LIFO)
- Create failure, validation failure, reset failure, recycle failure
- `OnObservation` structured events
- Housekeeper background worker

```powershell
msbuild tests\Triton.Tests.dproj /p:Config=Release /p:Platform=Win32
```

---

## Inspiration

| Library | What was taken |
|---------|---------------|
| [HikariCP](https://github.com/brettwooldridge/HikariCP) | `LeakDetectionThreshold`, `MaxLifetime`, keep-alive, fixed-pool sizing guidance |
| [Apache Commons Pool 2](https://commons.apache.org/proper/commons-pool/) | FIFO/LIFO idle policy, evictor pattern, maintenance outside hot path |
| [Npgsql](https://github.com/npgsql/npgsql) | Pool as first-class infrastructure, pluggable observability |
| [Go sync.Pool](https://pkg.go.dev/sync) | Hot path design reference (per-core sharding considered, not adopted) |
| [ASP.NET Core ObjectPool](https://learn.microsoft.com/en-us/aspnet/core/performance/objectpool) | Explicit `Create` / `Return` lifecycle with reset policy |

---

## Contributing

See [CONTRIBUTING.md](./docs/CONTRIBUTING.md) for guidelines on adapters, tests, playbook updates and pull request flow.

---

## Documentation

The full reference lives in the [Playbook](./docs/playbook/README.md) — a modular guide covering concepts, adapters, operations and recipes.

| Section | Contents |
|---------|----------|
| [Overview](./docs/playbook/01-overview/README.md) | What Triton is, architecture layers, when to use |
| [Core Concepts](./docs/playbook/02-core-concepts/README.md) | Lease semantics, slot state machine, adapter contract, options |
| [Adapters](./docs/playbook/03-adapters/README.md) | FireDAC, THTTPClient, TIdSMTP, building your own adapter |
| [Operations & Runtime](./docs/playbook/04-operations/README.md) | Observability, metrics, backpressure, leak detection, housekeeper |
| [Recipes](./docs/playbook/05-recipes/README.md) | Ready-to-use patterns for common scenarios |

---

## The Olympian Family

> *Poseidon commands the seas — raw transport, the force of the waves.*
> *Triton guards his father's waters — manages what flows, holds what must not be lost.*
> *Pegasus flies through the skies — born from Medusa's blood, by the sword Hermes gave to Perseus.*
> *Hermes runs between all realms — carries messages between gods, mortals and monsters, faster than any wave.*

| Project | Myth | Role |
|---------|------|------|
| [**Poseidon**](https://github.com/herlondf/asyncio) | God of the seas | Async transport layer — IOCP/epoll, raw I/O |
| **Triton** (this lib) | Son of Poseidon, guardian of the depths | Generic resource pool — connections, clients, SMTP |
| [**Pegasus**](https://github.com/herlondf/pegasus) | Born from Poseidon's blood, ridden by heroes | HTTP framework — routing, middleware, providers |
| **Hermes** *(Redis4D)* | Messenger of the gods, guide between realms | Redis client — fast key-value, pub/sub, messaging |

---

## License

MIT

---

> 🇧🇷 Leia este documento em português: [README_pt-br.md](./README_pt-br.md)
