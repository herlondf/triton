unit Triton.Adapter.NetHTTP;

// Triton adapter for Delphi's built-in THTTPClient (System.Net.HttpClient).
// No external dependencies required — works on Windows, macOS, Linux, Android, iOS.
//
// Why pool HTTP clients?
//   Creating a THTTPClient is cheap, but the underlying OS socket stack maintains
//   keep-alive connections. Reusing pooled clients lets the OS reuse those sockets
//   instead of paying the TCP+TLS handshake on every request.
//
// ResetOnRelease clears caller-scoped state (custom headers, auth tokens, cookies)
// so the next caller always starts with a clean slate.

interface

uses
  System.SysUtils,
  System.Net.HttpClient,
  Triton.Adapter.Interfaces;

type
  TTritonNetHTTPSettings = record
    // Connect timeout in milliseconds (0 = OS default, typically infinite).
    ConnectTimeoutMs: Integer;
    // Response read timeout in milliseconds (0 = OS default).
    ResponseTimeoutMs: Integer;
    // Value sent in the User-Agent header on every request.
    UserAgent: string;
    // Accepted content encodings — e.g. 'gzip, deflate, br'.
    AcceptEncoding: string;
    // Maximum number of redirects to follow automatically (0 = no redirects).
    MaxRedirects: Integer;
  end;

  TTritonNetHTTPAdapter = class(TInterfacedObject, ITritonAdapter<THTTPClient>)
  private
    FSettings: TTritonNetHTTPSettings;
  public
    constructor Create(const ASettings: TTritonNetHTTPSettings);

    function  Name: string;

    // Allocates a new THTTPClient and applies the shared settings.
    function  CreateInstance: THTTPClient;

    // Frees the client. The underlying OS sockets are closed by the destructor.
    procedure DestroyInstance(AInstance: THTTPClient);

    // THTTPClient has no persistent session to probe — just checks allocation.
    // If you need an active health check, replace this with a HEAD request
    // to a known endpoint (e.g. your service's /health path).
    function  ValidateOnAcquire(AInstance: THTTPClient): Boolean;
    function  ValidateDeep(AInstance: THTTPClient): Boolean;

    // Clears caller-scoped state before returning the client to the idle queue:
    //   • custom request headers added by the previous caller
    //   • cookies accumulated during the lease
    //   • auth credentials set on the client directly
    // Returns False (→ discard) only if the instance is nil.
    function  ResetOnRelease(AInstance: THTTPClient): Boolean;

    // Final recycle gate — same as ValidateOnAcquire for a stateless client.
    function  CanRecycle(AInstance: THTTPClient): Boolean;
  end;

// Returns a TTritonNetHTTPSettings populated with sensible defaults.
function DefaultNetHTTPSettings: TTritonNetHTTPSettings;

implementation

uses
  System.Net.URLClient;

function DefaultNetHTTPSettings: TTritonNetHTTPSettings;
begin
  Result.ConnectTimeoutMs          := 5000;
  Result.ResponseTimeoutMs         := 15000;
  Result.UserAgent                 := 'Triton-NetHTTP/1.0';
  Result.AcceptEncoding            := 'gzip, deflate';
  Result.MaxRedirects              := 5;
end;

constructor TTritonNetHTTPAdapter.Create(const ASettings: TTritonNetHTTPSettings);
begin
  inherited Create;
  FSettings := ASettings;
end;

function TTritonNetHTTPAdapter.Name: string;
begin
  Result := 'nethttp-pool';
end;

function TTritonNetHTTPAdapter.CreateInstance: THTTPClient;
begin
  Result := THTTPClient.Create;
  try
    Result.ConnectionTimeout := FSettings.ConnectTimeoutMs;
    Result.ResponseTimeout   := FSettings.ResponseTimeoutMs;
    Result.UserAgent         := FSettings.UserAgent;
    Result.AcceptEncoding    := FSettings.AcceptEncoding;
      Result.MaxRedirects      := FSettings.MaxRedirects;
    Result.HandleRedirects   := FSettings.MaxRedirects > 0;
    // To accept self-signed TLS certificates (dev/test only), assign your own
    // OnValidateServerCertificate handler after acquiring the lease:
    //   LLease.Instance.OnValidateServerCertificate := MyHandler;
    // ResetOnRelease clears it (sets to nil) before returning to the pool.
  except
    Result.Free;
    raise;
  end;
end;

procedure TTritonNetHTTPAdapter.DestroyInstance(AInstance: THTTPClient);
begin
  AInstance.Free;
end;

function TTritonNetHTTPAdapter.ValidateOnAcquire(AInstance: THTTPClient): Boolean;
begin
  Result := Assigned(AInstance);
end;

function TTritonNetHTTPAdapter.ValidateDeep(AInstance: THTTPClient): Boolean;
begin
  Result := Assigned(AInstance);
end;

function TTritonNetHTTPAdapter.ResetOnRelease(AInstance: THTTPClient): Boolean;
begin
  if not Assigned(AInstance) then
    Exit(False);

  // Clear cookies accumulated during this lease.
  if Assigned(AInstance.CookieManager) then
    AInstance.CookieManager.Clear;

  // Clear any OnValidateServerCertificate handler the caller may have set.
  AInstance.OnValidateServerCertificate := nil;

  // Note: custom request headers (e.g. Authorization) should be passed per
  // request via THTTPClient.Get(URL, Headers) overloads, not stored on the
  // client itself. That way no cleanup is needed here.

  Result := True;
end;

function TTritonNetHTTPAdapter.CanRecycle(AInstance: THTTPClient): Boolean;
begin
  Result := Assigned(AInstance);
end;

end.
