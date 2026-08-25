# Inspirações

O Triton não nasceu no vácuo. Cada peça de design tem uma origem: bibliotecas de pooling maduras em outros ecossistemas, adaptadas pro Delphi.

| Biblioteca | O que foi aproveitado |
|------------|----------------------|
| [HikariCP](https://github.com/brettwooldridge/HikariCP) | `LeakDetectionThreshold`, `MaxLifetime`, keep-alive, guia de sizing com pool fixo |
| [Apache Commons Pool 2](https://commons.apache.org/proper/commons-pool/) | Política FIFO/LIFO, padrão Evictor, manutenção fora do caminho quente |
| [Npgsql](https://github.com/npgsql/npgsql) | Pool como infraestrutura de primeira classe, observabilidade plugável |
| [Go sync.Pool](https://pkg.go.dev/sync) | Referência de design do hot path (sharding por core considerado, não adotado) |
| [ASP.NET Core ObjectPool](https://learn.microsoft.com/en-us/aspnet/core/performance/objectpool) | Lifecycle explícito de `Create` / `Return` com política de reset |
