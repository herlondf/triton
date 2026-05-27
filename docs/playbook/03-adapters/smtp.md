# TIdSMTP Adapter

Unit: `Triton.Adapter.SMTP`  
Pooled resource: `TIdSMTP`  
Dependency: IndyProtocols (bundled with Delphi)  
Runtime dependency: OpenSSL DLLs when `UseSSL` or `UseSTARTTLS` is `True`

## Why pool SMTP sessions?

Each new session costs: TCP connect + TLS handshake + EHLO + AUTH LOGIN.
With the pool, each send costs only DATA + RCPT TO.

## Configuration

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
  LSettings.UseSTARTTLS      := True;
  LSettings.ConnectTimeoutMs := 5000;
  LSettings.DefaultFrom      := 'noreply@example.com';
end;
```

## Authentication types

| Value | Behaviour |
|-------|-----------|
| `satNone` | No authentication (open relay — dev only) |
| `satDefault` | Indy auto-negotiates the best mechanism (LOGIN, PLAIN, etc.) |
| `satSASL` | Caller provides a `TIdSASL` mechanism list on the `TIdSMTP` instance |

## ValidateOnAcquire

Sends `NOOP` to the session. If the server has expired the session (inactivity
timeout), returns `False` and the pool discards the slot and opens a fresh
authenticated session.

## ResetOnRelease

SMTP sessions carry no caller-scoped state — nothing to reset. Always returns `True`.

## Local SMTP server for development

We recommend [Mailpit](https://github.com/axllent/mailpit) or
[smtp4dev](https://github.com/rnwood/smtp4dev) — both accept plain connections
on port 25 without authentication.
