unit Triton.Adapter.FireDAC;

// Generic FireDAC connection pool adapter.
//
// Usage:
//   1. In your project, include the FireDAC driver unit for your database:
//        uses FireDAC.Phys.PG;     // PostgreSQL
//        uses FireDAC.Phys.MSSQL;  // SQL Server
//        uses FireDAC.Phys.MySQL;  // MySQL / MariaDB
//      FireDAC auto-registers the driver when the unit is loaded.
//
//   2. Fill a TTritonFireDACConnectionSettings and pass it to the adapter:
//        var S: TTritonFireDACConnectionSettings;
//        S.DriverID       := 'PG';
//        S.Host           := '127.0.0.1';
//        S.Port           := 5432;
//        S.DatabaseName   := 'mydb';
//        S.UserName       := 'app';
//        S.Password       := 'secret';
//        S.VendorLibPath  := '';   // leave empty to resolve via system PATH
//        S.ConnectTimeoutSec := 5;
//        Pool := TTriton<TFDConnection>.Create(TTritonFireDACAdapter.Create(S), Opts);

interface

uses
  System.SysUtils,
  FireDAC.Comp.Client,
  Triton.Adapter.Interfaces;

const
  // Bounds how long a validation round-trip (SELECT 1) can hang before FireDAC
  // cancels it. Without this, a connection the database silently dropped (no
  // RST — a middlebox/proxy just stops routing packets) blocks on the OS-level
  // TCP timeout, which can be minutes, not seconds: cycling through even a
  // handful of these during Acquire/WarmUp can blow way past AcquireTimeoutMs.
  CTritonValidateCmdTimeoutMs = 5000;

type
  TTritonFireDACConnectionSettings = record
    DriverID: string;          // FireDAC driver id: 'PG', 'MSSQL', 'MySQL', 'Ora', etc.
    Host: string;
    Port: Integer;
    DatabaseName: string;
    UserName: string;
    Password: string;
    VendorLibPath: string;     // path to client DLL; empty = let FireDAC use system PATH
    ConnectTimeoutSec: Integer;
  end;

  TTritonFireDACAdapter = class(TInterfacedObject, ITritonAdapter<TFDConnection>)
  private
    FSettings: TTritonFireDACConnectionSettings;
    procedure ConfigureConnection(AConnection: TFDConnection);
  public
    constructor Create(const ASettings: TTritonFireDACConnectionSettings);
    function Name: string;
    function CreateInstance: TFDConnection;
    procedure DestroyInstance(AInstance: TFDConnection);
    function ValidateOnAcquire(AInstance: TFDConnection): Boolean;
    function ValidateDeep(AInstance: TFDConnection): Boolean;
    function ResetOnRelease(AInstance: TFDConnection): Boolean;
    function CanRecycle(AInstance: TFDConnection): Boolean;
  end;

implementation

uses
  FireDAC.Stan.Def,
  FireDAC.Stan.Async,
  FireDAC.Stan.Param,
  FireDAC.DApt;

procedure TTritonFireDACAdapter.ConfigureConnection(AConnection: TFDConnection);
begin
  AConnection.LoginPrompt := False;
  AConnection.Params.Clear;
  AConnection.Params.DriverID             := FSettings.DriverID;
  AConnection.Params.Values['Server']     := FSettings.Host;
  AConnection.Params.Values['Port']       := IntToStr(FSettings.Port);
  AConnection.Params.Values['Database']   := FSettings.DatabaseName;
  AConnection.Params.Values['User_Name']  := FSettings.UserName;
  AConnection.Params.Values['Password']   := FSettings.Password;
  AConnection.Params.Values['LoginTimeout'] := IntToStr(FSettings.ConnectTimeoutSec);
  if FSettings.VendorLibPath <> '' then
    AConnection.Params.Values['VendorLib'] := FSettings.VendorLibPath;
  AConnection.ResourceOptions.SilentMode  := True;
  AConnection.UpdateOptions.LockWait      := False;
end;

constructor TTritonFireDACAdapter.Create(
  const ASettings: TTritonFireDACConnectionSettings);
begin
  inherited Create;
  FSettings := ASettings;
end;

function TTritonFireDACAdapter.CreateInstance: TFDConnection;
begin
  Result := TFDConnection.Create(nil);
  try
    ConfigureConnection(Result);
    Result.Connected := True;
  except
    Result.Free;
    raise;
  end;
end;

procedure TTritonFireDACAdapter.DestroyInstance(AInstance: TFDConnection);
begin
  if not Assigned(AInstance) then
    Exit;
  if AInstance.Connected then
    AInstance.Connected := False;
  AInstance.Free;
end;

function TTritonFireDACAdapter.CanRecycle(AInstance: TFDConnection): Boolean;
begin
  Result := Assigned(AInstance) and AInstance.Connected;
end;

function TTritonFireDACAdapter.Name: string;
begin
  Result := Format('firedac.%s[%s:%d/%s]',
    [FSettings.DriverID, FSettings.Host, FSettings.Port, FSettings.DatabaseName]);
end;

function TTritonFireDACAdapter.ResetOnRelease(AInstance: TFDConnection): Boolean;
begin
  Result := Assigned(AInstance);
  if not Result then
    Exit(False);
  try
    if AInstance.InTransaction then
      AInstance.Rollback;
    Result := AInstance.Connected;
  except
    Result := False;
  end;
end;

function TTritonFireDACAdapter.ValidateOnAcquire(AInstance: TFDConnection): Boolean;
var
  LPrevTimeout: Integer;
begin
  // AInstance.Connected is a local flag — it reflects whether Connect was
  // called, not whether the server still has the socket open. A database
  // that reaps idle connections leaves the flag True on a dead connection;
  // a real round-trip is the only way to catch that before handing the slot
  // to a caller (see ValidateDeep below for the same reasoning).
  Result := Assigned(AInstance) and AInstance.Connected;
  if not Result then
    Exit;

  LPrevTimeout := AInstance.ResourceOptions.CmdExecTimeout;
  AInstance.ResourceOptions.CmdExecTimeout := CTritonValidateCmdTimeoutMs;
  try
    try
      AInstance.ExecSQLScalar('SELECT 1');
    except
      Result := False;
    end;
  finally
    AInstance.ResourceOptions.CmdExecTimeout := LPrevTimeout;
  end;
end;

function TTritonFireDACAdapter.ValidateDeep(AInstance: TFDConnection): Boolean;
var
  LPrevTimeout: Integer;
begin
  Result := Assigned(AInstance) and AInstance.Connected;
  if not Result then Exit;
  LPrevTimeout := AInstance.ResourceOptions.CmdExecTimeout;
  AInstance.ResourceOptions.CmdExecTimeout := CTritonValidateCmdTimeoutMs;
  try
    try
      AInstance.ExecSQLScalar('SELECT 1');
    except
      Result := False;
    end;
  finally
    AInstance.ResourceOptions.CmdExecTimeout := LPrevTimeout;
  end;
end;

end.
