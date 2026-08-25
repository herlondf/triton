# Mapa de Samples

Os samples compilam independentemente. Os samples 01-05 têm `.dproj` próprio;
o sample 06 é um `.dpr` puro, compilado do mesmo jeito que a suíte de testes
(`dcc32` com `-U` explícito, veja [CONTRIBUTING.md](../../CONTRIBUTING.md)).

| Sample | Pasta | Adapter | O que demonstra |
|--------|-------|---------|-----------------|
| 01 | `samples/01-fake-adapter/` | `TFakeAdapter` | Todos os conceitos sem dep externa: WarmUp, Acquire/Release, Discard, backpressure, Snapshot, Shutdown |
| 02 | `samples/02-firedac-postgres/` | `TTritonFireDACAdapter` | Pool de `TFDConnection` PostgreSQL; driver registration; SELECT NOW() |
| 03 | `samples/03-http-client/` | `TTritonNetHTTPAdapter` | Pool de `THTTPClient`; GET sequencial; requests paralelos com `TParallel.For` |
| 04 | `samples/04-smtp-client/` | `TTritonSMTPAdapter` | Pool de `TIdSMTP`; sessão autenticada; NOOP keep-alive; shutdown gracioso |
| 05 | `samples/05-benchmark-sqlite/` | `TTritonFireDACAdapter` (SQLite) | Benchmark sem pool vs. `Pooled=True` nativo do FireDAC vs. Triton sob carga concorrente, zero dep externa |
| 06 | `samples/06-benchmark-pool-latency/` | `TFakeAdapter` | Microbenchmark de latência isolada de `Acquire`/`Release` contra um recurso fake sem I/O, sem ruído de banco |

## Ordem de leitura sugerida

1. **Sample 01** — entender o fluxo sem infraestrutura
2. **Sample 02** — adapter de banco real
3. **Sample 03** — adapter de cliente HTTP (prova que não é pool de banco)
4. **Sample 04** — adapter de protocolo com estado persistente (SMTP)
5. **Samples 05-06** — de onde vêm os números de Performance & Benchmarks do README

## Como compilar

```powershell
# via MSBuild direto
msbuild samples\01-fake-adapter\Triton.Sample.Fake.dproj /p:Config=Release /p:Platform=Win32
```

Ou abrir o `.dproj` no RAD Studio e compilar normalmente.
