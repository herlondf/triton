# What is Triton

Triton is a generic, thread-safe, high-performance resource pool library for
Delphi. It is not a database connection pool: it pools any expensive-to-create
object — FireDAC connections, HTTP clients, SMTP sessions, PDF generators, etc.

## Core goals

- provide a uniform API via `ITriton<T>` regardless of the pooled resource
- guarantee that each resource is used by exactly one thread at a time
- detect lease leaks and emit structured observations
- never let state from one thread leak to the next (ResetOnRelease)
- be deterministic: small, controlled pool — no silent unbounded growth

## Inspirations

| Reference | What was taken |
|-----------|---------------|
| **HikariCP** | MaxLifetime, LeakDetection, fixed-pool sizing philosophy |
| **Apache Commons Pool 2** | LIFO/FIFO idle policy, Evictor pattern |
| **Npgsql** | Pool as first-class infrastructure, pluggable observability |
| **Go sync.Pool** | Minimalist API, explicit acquire/release |
