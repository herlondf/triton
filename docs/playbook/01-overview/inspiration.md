# Inspiration

Triton didn't come out of a vacuum. Each design choice has an origin: mature pooling libraries in other ecosystems, adapted for Delphi.

| Library | What was taken |
|---------|---------------|
| [HikariCP](https://github.com/brettwooldridge/HikariCP) | `LeakDetectionThreshold`, `MaxLifetime`, keep-alive, fixed-pool sizing guidance |
| [Apache Commons Pool 2](https://commons.apache.org/proper/commons-pool/) | FIFO/LIFO idle policy, evictor pattern, maintenance outside hot path |
| [Npgsql](https://github.com/npgsql/npgsql) | Pool as first-class infrastructure, pluggable observability |
| [Go sync.Pool](https://pkg.go.dev/sync) | Hot path design reference (per-core sharding considered, not adopted) |
| [ASP.NET Core ObjectPool](https://learn.microsoft.com/en-us/aspnet/core/performance/objectpool) | Explicit `Create` / `Return` lifecycle with reset policy |
