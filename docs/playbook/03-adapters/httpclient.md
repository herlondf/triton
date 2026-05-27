# THTTPClient Adapter

Unit: `Triton.Adapter.NetHTTP`  
Pooled resource: `THTTPClient`  
Dependency: `System.Net.HttpClient` (Delphi built-in, zero extra deps)

## Why pool HTTP clients?

`THTTPClient` is cheap to create, but the OS maintains keep-alive sockets.
Reusing pooled clients lets the OS reuse those sockets instead of paying a
TCP + TLS handshake on every request.

## Configuration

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

Clears automatically:
- cookies accumulated during the lease
- `OnValidateServerCertificate` handler the caller may have set

## Untrusted TLS certificates (dev/test only)

Assign `OnValidateServerCertificate` after `Acquire`. `ResetOnRelease` will
clear it before returning to the pool.

```pascal
LLease := LPool.Acquire;
LLease.Instance.OnValidateServerCertificate := MyValidationHandler;
// ... use ...
LLease.Release; // handler is cleared here
```

## Validation

`ValidateOnAcquire` performs only an `Assigned(instance)` check — there is no
persistent session to probe. For an active health check, replace it with a
`HEAD` request to your service's `/health` endpoint.
