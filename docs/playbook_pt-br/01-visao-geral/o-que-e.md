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

Nada disso nasceu no vácuo: veja [Inspirações](./inspiracoes.md) para as
bibliotecas de outros ecossistemas que moldaram esses objetivos e o que foi
aproveitado de cada uma.
