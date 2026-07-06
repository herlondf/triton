unit Triton.Adapter.SMTP;

// Triton adapter for Indy's TIdSMTP (IndyProtocols — ships with Delphi).
//
// Why pool SMTP clients?
//   Opening a session costs: TCP connect + TLS handshake + EHLO + AUTH LOGIN.
//   Pooling means each email pays only DATA + RCPT TO — the expensive preamble
//   is paid once per slot and reused across sends.
//
// Requires: IdSMTP, IdSSLOpenSSL (OpenSSL DLLs must be reachable at runtime
// when UseSSL or UseSTARTTLS is True).

interface

uses
  System.SysUtils,
  IdSMTP,
  IdSSLOpenSSL,
  Triton.Adapter.Interfaces;

type
  // Maps to TIdSMTPAuthenticationType.
  //   satNone    — open relay, no authentication (dev/test only)
  //   satDefault — Indy auto-negotiates the best mechanism (LOGIN, PLAIN, etc.)
  //   satSASL    — caller provides TIdSASL mechanism list on the TIdSMTP instance
  TTritonSMTPAuthType = (satNone, satDefault, satSASL);

  TTritonSMTPSettings = record
    Host: string;               // SMTP server hostname or IP
    Port: Integer;              // 25 = plain, 465 = SSL, 587 = STARTTLS
    UserName: string;           // login username (empty when satNone)
    Password: string;           // login password (empty when satNone)
    AuthType: TTritonSMTPAuthType;
    UseSSL: Boolean;            // True → implicit TLS on connect (port 465 typically)
    UseSTARTTLS: Boolean;       // True → explicit TLS upgrade via STARTTLS (port 587)
    ConnectTimeoutMs: Integer;  // TCP connect timeout in milliseconds
    // Default sender address applied to every TIdMessage created from this pool.
    // Individual sends may override it on the message object.
    DefaultFrom: string;
  end;

  TTritonSMTPAdapter = class(TInterfacedObject, ITritonAdapter<TIdSMTP>)
  private
    FSettings: TTritonSMTPSettings;
  public
    constructor Create(const ASettings: TTritonSMTPSettings);

    function  Name: string;

    // Allocates a TIdSMTP, configures it, and opens the authenticated session.
    // Raises on connection or authentication failure — pool will not add the slot.
    function  CreateInstance: TIdSMTP;

    // Sends QUIT and frees the client.
    procedure DestroyInstance(AInstance: TIdSMTP);

    // Sends SMTP NOOP to verify the session is still alive on the server side.
    // Returns False if the server has timed out the connection → pool discards and
    // creates a fresh authenticated session on the next acquire.
    function  ValidateOnAcquire(AInstance: TIdSMTP): Boolean;
    function  ValidateDeep(AInstance: TIdSMTP): Boolean;

    function  ResetOnRelease(AInstance: TIdSMTP): Boolean;

    // Final gate: True as long as the client is connected.
    function  CanRecycle(AInstance: TIdSMTP): Boolean;
  end;

// Returns a TTritonSMTPSettings pre-filled with sensible defaults (localhost:25, no auth).
function DefaultSMTPSettings: TTritonSMTPSettings;

implementation

uses
  IdExplicitTLSClientServerBase;

function DefaultSMTPSettings: TTritonSMTPSettings;
begin
  Result.Host             := '127.0.0.1';
  Result.Port             := 25;
  Result.UserName         := '';
  Result.Password         := '';
  Result.AuthType         := satNone;
  Result.UseSSL           := False;
  Result.UseSTARTTLS      := False;
  Result.ConnectTimeoutMs := 5000;
  Result.DefaultFrom      := '';
end;

constructor TTritonSMTPAdapter.Create(const ASettings: TTritonSMTPSettings);
begin
  inherited Create;
  FSettings := ASettings;
end;

function TTritonSMTPAdapter.Name: string;
begin
  Result := Format('smtp[%s:%d]', [FSettings.Host, FSettings.Port]);
end;

function TTritonSMTPAdapter.CreateInstance: TIdSMTP;
var
  LSSLHandler: TIdSSLIOHandlerSocketOpenSSL;
begin
  Result := TIdSMTP.Create(nil);
  try
    Result.Host           := FSettings.Host;
    Result.Port           := FSettings.Port;
    Result.ConnectTimeout := FSettings.ConnectTimeoutMs;
    Result.UseEhlo        := True;
    Result.Username       := FSettings.UserName;
    Result.Password       := FSettings.Password;

    case FSettings.AuthType of
      satNone    : Result.AuthType := TIdSMTPAuthenticationType.satNone;
      satDefault : Result.AuthType := TIdSMTPAuthenticationType.satDefault;
      satSASL    : Result.AuthType := TIdSMTPAuthenticationType.satSASL;
    end;

    if FSettings.UseSSL or FSettings.UseSTARTTLS then
    begin
      LSSLHandler := TIdSSLIOHandlerSocketOpenSSL.Create(Result);
      LSSLHandler.SSLOptions.Method := sslvTLSv1_2;
      Result.IOHandler := LSSLHandler;
      if FSettings.UseSTARTTLS then
        Result.UseTLS := utUseRequireTLS  // STARTTLS — upgrade plain connection
      else
        Result.UseTLS := utUseImplicitTLS; // SSL — encrypted from the first byte
    end;

    Result.Connect;

    if FSettings.AuthType <> satNone then
      Result.Authenticate;

  except
    Result.Free;
    raise;
  end;
end;

procedure TTritonSMTPAdapter.DestroyInstance(AInstance: TIdSMTP);
begin
  try
    if AInstance.Connected then
      AInstance.Disconnect;
  except
    // Best-effort disconnect — ignore errors on shutdown.
  end;
  AInstance.Free;
end;

function TTritonSMTPAdapter.ValidateOnAcquire(AInstance: TIdSMTP): Boolean;
begin
  Result := Assigned(AInstance) and AInstance.Connected;
end;

function TTritonSMTPAdapter.ValidateDeep(AInstance: TIdSMTP): Boolean;
begin
  if not Assigned(AInstance) or not AInstance.Connected then
    Exit(False);
  try
    AInstance.SendCmd('NOOP', [250]);
    Result := True;
  except
    Result := False;
  end;
end;

function TTritonSMTPAdapter.ResetOnRelease(AInstance: TIdSMTP): Boolean;
begin
  // SMTP sessions carry no caller-scoped state — nothing to reset.
  Result := Assigned(AInstance);
end;

function TTritonSMTPAdapter.CanRecycle(AInstance: TIdSMTP): Boolean;
begin
  Result := Assigned(AInstance) and AInstance.Connected;
end;

end.
