# Mapa de Samples

Os samples compilam independentemente — cada um tem seu próprio `.dproj`.

| Sample | Pasta | Adapter | O que demonstra |
|--------|-------|---------|-----------------|
| 01 | `samples/01-fake-adapter/` | `TFakeAdapter` | Todos os conceitos sem dep externa: WarmUp, Acquire/Release, Discard, backpressure, Snapshot, Shutdown |
| 02 | `samples/02-firedac-postgres/` | `TTritonFireDACAdapter` | Pool de `TFDConnection` PostgreSQL; driver registration; SELECT NOW() |
| 03 | `samples/03-http-client/` | `TTritonNetHTTPAdapter` | Pool de `THTTPClient`; GET sequencial; requests paralelos com `TParallel.For` |
| 04 | `samples/04-smtp-client/` | `TTritonSMTPAdapter` | Pool de `TIdSMTP`; sessão autenticada; NOOP keep-alive; shutdown gracioso |

## Ordem de leitura sugerida

1. **Sample 01** — entender o fluxo sem infraestrutura
2. **Sample 02** — adapter de banco real
3. **Sample 03** — adapter de cliente HTTP (prova que não é pool de banco)
4. **Sample 04** — adapter de protocolo com estado persistente (SMTP)

## Como compilar

```powershell
# via MSBuild direto
msbuild samples\01-fake-adapter\Triton.Sample.Fake.dproj /p:Config=Release /p:Platform=Win32
```

Ou abrir o `.dproj` no RAD Studio e compilar normalmente.
