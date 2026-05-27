# Samples Map

Each sample compiles independently — each has its own `.dproj`.

| Sample | Folder | Adapter | What it demonstrates |
|--------|--------|---------|---------------------|
| 01 | `samples/01-fake-adapter/` | `TFakeAdapter` | All concepts without external deps: WarmUp, Acquire/Release, Discard, backpressure, Snapshot, Shutdown |
| 02 | `samples/02-firedac-postgres/` | `TTritonFireDACAdapter` | `TFDConnection` pool with PostgreSQL; driver registration; SELECT NOW() |
| 03 | `samples/03-http-client/` | `TTritonNetHTTPAdapter` | `THTTPClient` pool; sequential GET; parallel requests with `TParallel.For` |
| 04 | `samples/04-smtp-client/` | `TTritonSMTPAdapter` | `TIdSMTP` pool; authenticated session; NOOP keep-alive; graceful shutdown |

## Suggested reading order

1. **Sample 01** — understand the flow without any infrastructure
2. **Sample 02** — real database adapter
3. **Sample 03** — HTTP client adapter (proves Triton is not database-only)
4. **Sample 04** — stateful protocol adapter (SMTP with persistent session)

## How to build

```powershell
msbuild samples\01-fake-adapter\Triton.Sample.Fake.dproj /p:Config=Release /p:Platform=Win32
```

Or open any `.dproj` in the RAD Studio IDE.
