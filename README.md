# Triton

> *Son of Poseidon, guardian of the depths — holds what must not be lost.*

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

## Pool Lifecycle in Motion

<p align="center">
  <img src="docs/pool-lifecycle-animation.svg" alt="Animated walkthrough of a Triton pool's lifecycle: warm-up, normal acquire/release, load spike growth, exhaustion, and staggered idle recovery" width="960"/>
</p>

Five phases, one 36-second loop: **warm-up** creates `MinSize` instances up front; **normal flow** cycles the same instances through `Acquire`/`Release`; a **load spike** grows the pool past `MinSize` up to `MaxSize`; **exhaustion** shows what a caller actually sees when every slot is borrowed and `AcquireTimeoutMs` runs out; **recovery** is where `IdleTimeoutMs` and `IdleTimeoutJitterMs` do their job — extras close in a staggered wave instead of all at once, while the `MinSize` instances stay put the entire time (they're only ever recycled lazily by `MaxLifetimeMs`, on the next `Acquire` or `Release`, never proactively evicted by the housekeeper).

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
| `ExpirationJitterMs` | Cardinal | 0 | Random jitter subtracted from lifetime to prevent synchronized expiration |
| `IdleTimeoutJitterMs` | Cardinal | High(Cardinal) (inherit `ExpirationJitterMs`) | Jitter for `IdleTimeoutMs` specifically — set it once the jitter value approaches or exceeds `IdleTimeoutMs`, otherwise the idle-eviction window collapses toward "anywhere from ~0 to IdleTimeoutMs" |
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

## Performance & Benchmarks

Triton is measured at two levels: an isolated **pool microbenchmark** that stresses only the acquire/release primitive, and a **real-world soak** that swaps Triton in for another pool under an identical HTTP + database workload.

### Pool primitive (microbenchmark)

A tight `Acquire`/`Release` loop across N worker threads over a fake (no-I/O) resource isolates the cost of the pool itself — the 3-state futex lock and the lease free-list. This is where the design pays off: an uncontended acquire/release is a pure atomic store with **zero syscalls** (the lock only wakes a futex when a waiter is actually parked), and the hot path allocates **nothing** (leases are recycled, not heap-allocated per acquire).

### Real-world soak (same server, same driver — only the pool differs)

To measure the pool in isolation from the rest of the stack, the **same** HTTP server and the **same** database driver (ADRConnection) were run with two pools — Triton and a mature reference pool — under an identical CRUD + ping workload driven by [k6](https://k6.io). Only the pooling primitive changes between runs, so any delta is the pool.

Endurance run — **2000 virtual users, 20 minutes**, ~40:1 pool contention (pool size 50), PostgreSQL:

| Metric | Reference pool | **Triton** |
|---|---|---|
| Requests served | 1,122,415 | **1,189,696** |
| Throughput | 912 req/s | **967 req/s** (+6%) |
| Failures | 3.01% | **2.77%** |
| Median latency | 270 ms | **228 ms** (−16%) |
| p95 latency | 2.15 s | **1.83 s** (−15%) |
| Crashes / access violations | none | none |

Both pools stayed up for the entire run — over a **million requests each** — with zero crashes and zero access violations under sustained churn.

Reading the numbers honestly: under **moderate** load the two pools are effectively tied. The CRUD workload is database-bound, so the pool overhead (microseconds) is masked by query latency (milliseconds). The gap opens under **high contention** — the more threads compete for a slot, the more the 3-state lock and the allocation-free acquire matter, and Triton pulls ahead on throughput, tail latency and failure rate.

> **Takeaway:** at low concurrency Triton is a wash against a lean pool (both are dominated by the resource, not the pool). Its advantage is the **tail under saturation** and **predictable behavior under sustained churn**.

To reproduce: `samples/06-benchmark-pool-latency` measures acquire/release latency on the pool primitive, and `samples/05-benchmark-sqlite` runs the pool behind a real SQLite resource. The end-to-end soak swaps the pool behind an HTTP service and drives it with a load generator ([k6](https://k6.io)).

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

> *Poseidon commands the seas — raw power, the async engine beneath the waves.*
> *Triton, his son, guards the depths — holds the connections that must not be lost.*
> *Hermes runs between all realms — carries messages, faster than any wave.*
> *Hefesto forges in the depths — invisible, tireless, turning raw material into finished work.*
> *Apollo is the god of light and truth — brings everything to light.*

| Project | Myth | Role |
|---------|------|------|
| [**Poseidon**](https://github.com/herlondf/poseidon) | God of the seas | Async-native HTTP framework + I/O engine — IOCP/RIO, io_uring/epoll |
| **Triton** (this) | Son of Poseidon, guardian of the depths | Generic resource pool — connections, clients, SMTP |
| [**Hermes**](https://github.com/herlondf/hermes) | Messenger of the gods, guide between realms | Redis client — key-value, pub/sub, messaging |
| [**Hefesto**](https://github.com/herlondf/hefesto) | Forgemaster of the gods, works unseen | Background jobs — queues, workers, retry, scheduling |
| [**Apollo**](https://github.com/herlondf/apollo) | God of light and truth, brings things to light | Structured logging — async sinks, OTLP, Seq, Loki, Datadog |

---

## License

MIT

---

> 🇧🇷 Leia este documento em português: [README_pt-br.md](./README_pt-br.md)
