# Samples Map

Each sample compiles independently. Samples 01-05 ship their own `.dproj`;
sample 06 is a plain `.dpr` built the same way the test suite is (`dcc32`
with explicit `-U` unit paths, see [CONTRIBUTING.md](../../CONTRIBUTING.md)).

| Sample | Folder | Adapter | What it demonstrates |
|--------|--------|---------|---------------------|
| 01 | `samples/01-fake-adapter/` | `TFakeAdapter` | All concepts without external deps: WarmUp, Acquire/Release, Discard, backpressure, Snapshot, Shutdown |
| 02 | `samples/02-firedac-postgres/` | `TTritonFireDACAdapter` | `TFDConnection` pool with PostgreSQL; driver registration; SELECT NOW() |
| 03 | `samples/03-http-client/` | `TTritonNetHTTPAdapter` | `THTTPClient` pool; sequential GET; parallel requests with `TParallel.For` |
| 04 | `samples/04-smtp-client/` | `TTritonSMTPAdapter` | `TIdSMTP` pool; authenticated session; NOOP keep-alive; graceful shutdown |
| 05 | `samples/05-benchmark-sqlite/` | `TTritonFireDACAdapter` (SQLite) | Benchmarks no-pool vs. FireDAC's native `Pooled=True` vs. Triton under concurrent load, zero external deps |
| 06 | `samples/06-benchmark-pool-latency/` | `TFakeAdapter` | Isolated `Acquire`/`Release` latency microbenchmark against a zero-I/O fake resource, no DB noise |

## Suggested reading order

1. **Sample 01** — understand the flow without any infrastructure
2. **Sample 02** — real database adapter
3. **Sample 03** — HTTP client adapter (proves Triton is not database-only)
4. **Sample 04** — stateful protocol adapter (SMTP with persistent session)
5. **Samples 05-06** — where the README's Performance & Benchmarks numbers come from

## How to build

```powershell
msbuild samples\01-fake-adapter\Triton.Sample.Fake.dproj /p:Config=Release /p:Platform=Win32
```

Or open any `.dproj` in the RAD Studio IDE.
