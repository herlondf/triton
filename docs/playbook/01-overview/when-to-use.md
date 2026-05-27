# When to Use

## Use Triton when

- your application opens the same type of resource repeatedly across multiple threads
- resource creation is expensive (TCP connect, TLS handshake, authentication)
- you need controlled backpressure (reject queue when exhausted)
- observability is a requirement (P95/P99 acquire latency, leak detection, structured events)
- you want to reuse HTTP keep-alive sockets or authenticated SMTP sessions

## Do not use Triton when

- the resource is stateless and cheap to create (e.g. `TStringList`, `TMemoryStream`)
- only a single thread accesses the resource
- the object cannot be reset between uses (e.g. a VCL component with UI state)

## Examples of resources worth pooling

| Resource | Cost eliminated by the pool |
|---------|-----------------------------|
| `TFDConnection` | TCP connect + PostgreSQL/SQL Server authentication |
| `THTTPClient` | TCP connect + TLS handshake + DNS resolve |
| `TIdSMTP` | TCP connect + TLS + EHLO + AUTH LOGIN |
| PDF generator | DLL load + buffer allocation |
| XML/JSON parser | Internal structure allocation |
| Script engine | Interpreter initialization |
