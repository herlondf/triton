# Triton

> *Son of Poseidon, guardian of the depths: holds what must not be lost.*

<p align="center">
  <img src="docs/logo.png" alt="Triton" width="200">
</p>

<p align="center">
  <strong>High-performance generic resource pool for Delphi</strong><br>
  Lease semantics, backpressure, LIFO/FIFO, structured metrics and pluggable adapters.
</p>

<p align="center">
  <a href="./LICENSE"><img src="https://img.shields.io/badge/license-MIT-green?style=flat-square" alt="MIT License"></a>
  <img src="https://img.shields.io/badge/Delphi-12%2B-red?style=flat-square" alt="Delphi 12+">
  <img src="https://img.shields.io/badge/tests-30%20passing-brightgreen?style=flat-square" alt="30 tests passing">
</p>

<p align="center">
  <a href="./docs/playbook/README.md">Playbook</a> •
  <a href="./docs/CONTRIBUTING.md">Contributing</a>
</p>

---

Triton is a production-grade, generic resource pool library for Delphi. It was built to replace legacy pool implementations that suffer from global write locks on the hot path, unbounded growth, and no native observability. Inspired by [HikariCP](https://github.com/brettwooldridge/HikariCP), [Apache Commons Pool 2](https://commons.apache.org/proper/commons-pool/), and [Npgsql](https://github.com/npgsql/npgsql), Triton takes the same ideas seriously in Delphi.

---

## Why Triton?

Legacy Delphi pools typically:

- Acquire and select items inside a **global write lock**: every thread serializes on creation
- Do **O(n) linear search** to find an idle item
- Have **no real `MaxSize`**: under load, the pool just keeps growing
- Offer **no backpressure**: threads pile up without a circuit breaker
- Mix **infrastructure concerns with resource-specific policy**
- Have **no native metrics**: you cannot observe what is happening

Triton addresses all of these by separating the pool core from adapter policy, enforcing atomic slot reservation, and providing structured observability from the ground up.

---

## Key Features

| Feature | Description |
|---------|-------------|
| **Atomic lease** | A slot is reserved before any instance is handed to the caller; no two leases can hold the same resource |
| **Backpressure** | `MaxPendingWaiters` rejects acquire attempts when the wait queue is full, returning a fast failure instead of stalling |
| **WarmUp** | Pre-allocates a configured number of resources before the server starts accepting traffic |
| **LIFO / FIFO** | Configurable idle reuse policy: LIFO favors recently-used ("warm") connections; FIFO gives fairness |
| **Lease semantics** | The caller holds an `ITritonLease<T>`; calling `Release` recycles, `Discard` destroys |
| **ValidateOnAcquire** | Adapter runs a health check before delivering a resource; failed connections are replaced transparently |
| **ResetOnRelease** | Adapter cleans resource state (e.g. rollback) before returning it to the idle queue |
| **Leak detection** | Leases held longer than `LeakDetectionThresholdMs` emit a structured observation and increment a counter |
| **Keep-alive** | Background maintenance probes idle connections periodically to keep them healthy |
| **Housekeeper** | Internal lightweight worker calls eviction and keep-alive outside the hot path |
| **Structured metrics** | `Snapshot()` returns a full `TTritonMetricsSnapshot` with counters, peaks, and percentiles |
| **Pluggable observability** | `OnObservation` emits structured events on slow paths and failures, no coupling to any logging backend |
| **Generic core** | `TTriton<T>` works with any resource type via a typed `ITritonAdapter<T>` |

---

## Architecture

Triton is organized in three layers: the core does not know about connections, transactions, or drivers; the adapter decides how to create, validate, reset, and destroy the resource.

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

Details on each layer in the [playbook](./docs/playbook/01-overview/architecture-layers.md).

---

## Pool Lifecycle in Motion

<p align="center">
  <img src="docs/pool-lifecycle-animation.svg" alt="Animated walkthrough of a Triton pool's lifecycle: warm-up, normal acquire/release, load spike growth, exhaustion, and staggered idle recovery" width="960"/>
</p>

Five phases, one 36-second loop: **warm-up** creates `MinSize` instances up front; **normal flow** cycles the same instances through `Acquire`/`Release`; a **load spike** grows the pool past `MinSize` up to `MaxSize`; **exhaustion** shows what a caller actually sees when every slot is borrowed and `AcquireTimeoutMs` runs out; **recovery** is where `IdleTimeoutMs` and `IdleTimeoutJitterMs` do their job: extras close in a staggered wave instead of all at once, while the `MinSize` instances stay put the entire time (they're only ever recycled lazily by `MaxLifetimeMs`, on the next `Acquire` or `Release`, never proactively evicted by the housekeeper).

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
    LLease.Discard;   // destroys the slot, pool creates a fresh one next time
    raise;
  end;
  LLease := nil;
end;
```

Non-blocking acquire with backpressure via `TryAcquire` lives in the [Non-blocking acquire](./docs/playbook/05-recipes/try-acquire.md) recipe.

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
| `IdleTimeoutJitterMs` | Cardinal | High(Cardinal) (inherit `ExpirationJitterMs`) | Jitter for `IdleTimeoutMs` specifically: set it once the jitter value approaches or exceeds `IdleTimeoutMs`, otherwise the idle-eviction window collapses toward "anywhere from ~0 to IdleTimeoutMs" |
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

## Adapters

Implement `ITritonAdapter<T>` to pool any resource: `CreateInstance`, `DestroyInstance`, `ValidateOnAcquire`, `ResetOnRelease`, `CanRecycle`, and `Name`. Full contract in the [playbook](./docs/playbook/02-core-concepts/adapter-contract.md).

### Included Adapters

| Adapter | Resource | Unit |
|---------|---------|------|
| `TTritonFireDACAdapter` | `TFDConnection`, any FireDAC driver (PG, MSSQL, MySQL, Oracle…) | `Triton.Adapter.FireDAC` |
| `TTritonNetHTTPAdapter` | `THTTPClient`, Delphi built-in HTTP client, zero extra deps | `Triton.Adapter.NetHTTP` |
| `TTritonSMTPAdapter` | `TIdSMTP`, Indy SMTP with SSL/STARTTLS support | `Triton.Adapter.SMTP` |

---

## Metrics and Observability

`LPool.Snapshot` returns counters, peaks, and latency percentiles (`P95AcquireMs`, `P99AcquireMs`); `OnObservation` emits structured events (timeout, create/validate/reset failures, leaks, housekeeper) to your logging or APM backend. Details and examples in the [playbook](./docs/playbook/04-operations/metrics-and-snapshot.md).

---

## Performance & Benchmarks

Measured at two levels: an isolated microbenchmark of the `Acquire`/`Release` primitive (zero syscalls on the uncontended path, no allocation on the hot path) and a real-world soak (same HTTP server, same database driver, only the pool differs) with **2000 virtual users for 20 minutes**, ~40:1 pool contention, PostgreSQL:

| Metric | Reference pool | **Triton** |
|---|---|---|
| Throughput | 912 req/s | **967 req/s** (+6%) |
| Median latency | 270 ms | **228 ms** (−16%) |
| p95 latency | 2.15 s | **1.83 s** (−15%) |

> Under moderate load the two pools are effectively tied; Triton's advantage shows up under **high contention**, in tail latency and failure rate. Reproduce with `samples/05-benchmark-sqlite` and `samples/06-benchmark-pool-latency`.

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

## Documentation

The full reference lives in the [Playbook](./docs/playbook/README.md), a modular guide covering concepts, adapters, operations and recipes.

| Section | Contents |
|---------|----------|
| [Overview](./docs/playbook/01-overview/README.md) | What Triton is, architecture layers, when to use |
| [Core Concepts](./docs/playbook/02-core-concepts/README.md) | Lease semantics, slot state machine, adapter contract, options |
| [Adapters](./docs/playbook/03-adapters/README.md) | FireDAC, THTTPClient, TIdSMTP, building your own adapter |
| [Operations & Runtime](./docs/playbook/04-operations/README.md) | Observability, metrics, backpressure, leak detection, housekeeper |
| [Recipes](./docs/playbook/05-recipes/README.md) | Ready-to-use patterns for common scenarios |

---

## The Olympian Family

> *Poseidon commands the seas: raw power, the async engine beneath the waves.*
> *Triton, his son, guards the depths: holds the connections that must not be lost.*
> *Hermes runs between all realms: carries messages, faster than any wave.*
> *Hefesto forges in the depths: invisible, tireless, turning raw material into finished work.*
> *Apollo is the god of light and truth: brings everything to light.*

| Project | Myth | Role |
|---------|------|------|
| [**Poseidon**](https://github.com/herlondf/poseidon) | God of the seas | Async-native HTTP framework + I/O engine (IOCP/RIO, io_uring/epoll) |
| **Triton** (this) | Son of Poseidon, guardian of the depths | Generic resource pool (connections, clients, SMTP) |
| [**Hermes**](https://github.com/herlondf/hermes) | Messenger of the gods, guide between realms | Redis client (key-value, pub/sub, messaging) |
| [**Hefesto**](https://github.com/herlondf/hefesto) | Forgemaster of the gods, works unseen | Background jobs (queues, workers, retry, scheduling) |
| [**Apollo**](https://github.com/herlondf/apollo) | God of light and truth, brings things to light | Structured logging (async sinks, OTLP, Seq, Loki, Datadog) |

---

## Contributing

See [CONTRIBUTING.md](./docs/CONTRIBUTING.md) for guidelines on adapters, tests, playbook updates and pull request flow. *(Contributing docs are pt-BR only, per project convention.)*

---

## License

MIT

---

> 🇧🇷 Leia este documento em português: [README.md](./README.md)
