# Adapter THTTPClient

Unidade: `Triton.Adapter.NetHTTP`  
Recurso poolado: `THTTPClient`  
Dependência: `System.Net.HttpClient` (built-in Delphi, zero deps extras)

## Por que pooler clientes HTTP?

`THTTPClient` é barato de criar, mas o OS mantém sockets keep-alive.
Reutilizar clientes poolados deixa o OS reutilizar esses sockets em vez de
pagar TCP + TLS handshake em cada requisição.

## Configuração

```pascal
uses
  Triton.Adapter.NetHTTP;

var
  LSettings: TTritonNetHTTPSettings;
begin
  LSettings := DefaultNetHTTPSettings;

  LSettings.ConnectTimeoutMs  := 5000;
  LSettings.ResponseTimeoutMs := 15000;
  LSettings.UserAgent         := 'MyService/1.0';
  LSettings.AcceptEncoding    := 'gzip, deflate';
  LSettings.MaxRedirects      := 3;
end;
```

## ResetOnRelease

Limpa automaticamente:
- cookies acumulados durante o lease
- `OnValidateServerCertificate` que o caller possa ter atribuído

## Certificados TLS não confiáveis (dev/test)

Atribua `OnValidateServerCertificate` após o `Acquire`. O `ResetOnRelease`
o removerá antes de devolver ao pool.

```pascal
LLease := LPool.Acquire;
LLease.Instance.OnValidateServerCertificate := MeuHandlerDeValidacao;
// ... usa ...
LLease.Release; // handler é limpo aqui
```

## Validação

`ValidateOnAcquire` faz apenas `Assigned(instance)` — não há sessão para provar.
Para um health check ativo, substitua por um `HEAD` ao seu endpoint `/health`.
