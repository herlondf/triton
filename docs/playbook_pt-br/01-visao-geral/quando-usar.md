# Quando usar

## Use Triton quando

- sua aplicação abre o mesmo tipo de recurso repetidamente em múltiplas threads
- o custo de criação do recurso é alto (TCP connect, TLS handshake, autenticação)
- você precisa de backpressure controlado (rejeitar fila quando lotado)
- observabilidade é requisito (P95/P99 de acquire, leak detection, eventos estruturados)
- quer reutilizar sockets keep-alive de clientes HTTP ou sessões SMTP autenticadas

## Não use Triton quando

- o recurso é stateless e barato de criar (ex.: `TStringList`, `TMemoryStream`)
- você tem uma única thread acessando o recurso
- o objeto não suporta reset entre usos (ex.: componente VCL com estado de UI)

## Exemplos de recursos que fazem sentido pooler

| Recurso | Custo que o pool elimina |
|---------|--------------------------|
| `TFDConnection` | TCP connect + autenticação PostgreSQL/SQL Server |
| `THTTPClient` | TCP connect + TLS handshake + DNS resolve |
| `TIdSMTP` | TCP connect + TLS + EHLO + AUTH LOGIN |
| Gerador de PDF | Carregamento de DLL + alocação de buffer |
| Parser XML/JSON | Alocação de estruturas internas |
| Script engine | Inicialização do interpretador |
