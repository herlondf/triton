# O que é o Triton

Triton é uma biblioteca Delphi de pool de recursos genérico, thread-safe e de
alto desempenho. Não é um pool de conexão de banco: é um pool para qualquer
objeto caro de criar — conexões FireDAC, clientes HTTP, sessões SMTP, etc.

## Objetivos centrais

- oferecer uma API uniforme via `ITriton<T>` independente do recurso poolado
- garantir que cada recurso seja usado por exatamente uma thread por vez
- detectar vazamentos de lease e emitir observações estruturadas
- nunca deixar estado de uma thread vazar para a próxima (ResetOnRelease)
- ser determinístico: pool pequeno e controlado, sem crescimento silencioso

## Inspirações

| Referência | O que foi absorvido |
|------------|---------------------|
| **HikariCP** | MaxLifetime, LeakDetection, filosofia de pool pequeno |
| **Apache Commons Pool 2** | Políticas LIFO/FIFO, padrão Evictor |
| **Npgsql** | Pool como infraestrutura central, não utilitário |
| **Go sync.Pool** | API minimalista, acquire/release explícito |
