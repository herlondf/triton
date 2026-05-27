# Adapter TIdSMTP

Unidade: `Triton.Adapter.SMTP`  
Recurso poolado: `TIdSMTP`  
Dependência: IndyProtocols (incluso no Delphi)  
Dependência de runtime: OpenSSL DLLs quando `UseSSL` ou `UseSTARTTLS` for `True`

## Por que pooler sessões SMTP?

Cada sessão nova paga: TCP connect + TLS handshake + EHLO + AUTH LOGIN.
Com o pool, cada envio paga apenas DATA + RCPT TO.

## Configuração

```pascal
uses
  Triton.Adapter.SMTP;

var
  LSettings: TTritonSMTPSettings;
begin
  LSettings := DefaultSMTPSettings;

  LSettings.Host             := 'smtp.example.com';
  LSettings.Port             := 587;           // 25=plain, 465=SSL, 587=STARTTLS
  LSettings.UserName         := 'noreply@example.com';
  LSettings.Password         := 'secret';
  LSettings.AuthType         := satDefault;    // satNone / satDefault / satSASL
  LSettings.UseSTARTTLS      := True;          // upgrade plain → TLS
  LSettings.ConnectTimeoutMs := 5000;
  LSettings.DefaultFrom      := 'noreply@example.com';
end;
```

## Tipos de autenticação

| Valor | Comportamento |
|-------|---------------|
| `satNone` | Sem autenticação (open relay — dev only) |
| `satDefault` | Indy negocia automaticamente LOGIN ou PLAIN |
| `satSASL` | Caller fornece lista de mecanismos `TIdSASL` no `TIdSMTP` |

## ValidateOnAcquire

Envia `NOOP` à sessão. Se o servidor tiver expirado a sessão (timeout de inatividade),
retorna `False` e o pool descarta o slot e abre uma nova sessão autenticada.

## ResetOnRelease

Sessões SMTP não carregam estado do caller — nada a limpar. Retorna sempre `True`.

## Servidor local para desenvolvimento

Recomendamos [Mailpit](https://github.com/axllent/mailpit) ou
[smtp4dev](https://github.com/rnwood/smtp4dev) — ambos aceitam conexão plain
na porta 25 sem autenticação.
