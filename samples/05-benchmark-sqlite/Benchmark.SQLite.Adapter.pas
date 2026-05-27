unit Benchmark.SQLite.Adapter;

// Triton adapter for TFDConnection + SQLite.
// Used by the Triton scenario in the benchmark.
// FConnDelayMs simulates TCP connection establishment cost —
// the same delay is applied in all scenarios for a fair comparison.

interface

uses
  System.SysUtils,
  FireDAC.Comp.Client,
  Triton.Adapter.Interfaces;

type
  TTritonSQLiteAdapter = class(TInterfacedObject, ITritonAdapter<TFDConnection>)
  private
    FDbFile: string;
    FConnDelayMs: Integer;
  public
    constructor Create(const ADbFile: string; AConnDelayMs: Integer);
    function  Name: string;
    function  CreateInstance: TFDConnection;
    procedure DestroyInstance(AInstance: TFDConnection);
    function  ValidateOnAcquire(AInstance: TFDConnection): Boolean;
    function  ResetOnRelease(AInstance: TFDConnection): Boolean;
    function  CanRecycle(AInstance: TFDConnection): Boolean;
  end;

implementation

constructor TTritonSQLiteAdapter.Create(const ADbFile: string; AConnDelayMs: Integer);
begin
  inherited Create;
  FDbFile := ADbFile;
  FConnDelayMs := AConnDelayMs;
end;

function TTritonSQLiteAdapter.Name: string;
begin
  Result := 'benchmark.sqlite';
end;

function TTritonSQLiteAdapter.CreateInstance: TFDConnection;
begin
  Sleep(FConnDelayMs); // simulates TCP connection establishment
  Result := TFDConnection.Create(nil);
  try
    Result.Params.DriverID := 'SQLite';
    Result.Params.Database := FDbFile;
    Result.LoginPrompt := False;
    Result.Connected := True;
  except
    Result.Free;
    raise;
  end;
end;

procedure TTritonSQLiteAdapter.DestroyInstance(AInstance: TFDConnection);
begin
  if Assigned(AInstance) then
  begin
    AInstance.Connected := False;
    AInstance.Free;
  end;
end;

function TTritonSQLiteAdapter.ValidateOnAcquire(AInstance: TFDConnection): Boolean;
var
  LQuery: TFDQuery;
begin
  Result := Assigned(AInstance) and AInstance.Connected;
  if not Result then
    Exit;
  LQuery := TFDQuery.Create(nil);
  try
    try
      LQuery.Connection := AInstance;
      LQuery.SQL.Text := 'SELECT 1';
      LQuery.Open;
      LQuery.Close;
      Result := True;
    except
      Result := False;
    end;
  finally
    LQuery.Free;
  end;
end;

function TTritonSQLiteAdapter.ResetOnRelease(AInstance: TFDConnection): Boolean;
begin
  Result := Assigned(AInstance) and AInstance.Connected;
  if not Result then
    Exit;
  try
    if AInstance.InTransaction then
      AInstance.Rollback;
  except
    Result := False;
  end;
end;

function TTritonSQLiteAdapter.CanRecycle(AInstance: TFDConnection): Boolean;
begin
  Result := Assigned(AInstance) and AInstance.Connected;
end;

end.
