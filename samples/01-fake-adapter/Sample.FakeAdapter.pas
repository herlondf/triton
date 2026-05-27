unit Sample.FakeAdapter;

// Minimal adapter for sample purposes — no external dependency required.
// Replace TFakeResource with your real resource (TFDConnection, THTTPClient, etc.)
// and implement the five adapter hooks accordingly.

interface

uses
  System.SysUtils,
  System.SyncObjs,
  Triton.Adapter.Interfaces;

type
  // The resource being pooled. In production this would be a DB connection,
  // an HTTP client, a Redis handle, etc.
  TFakeResource = class
  private
    FId: Integer;
    FHealthy: Boolean;
  public
    constructor Create(AId: Integer);
    procedure DoWork; // placeholder for real operation
    property Id: Integer read FId;
    property Healthy: Boolean read FHealthy write FHealthy;
  end;

  TFakeAdapter = class(TInterfacedObject, ITritonAdapter<TFakeResource>)
  private
    class var FNextId: Integer;
  public
    function  Name: string;
    // Called by the pool to allocate a new resource slot.
    function  CreateInstance: TFakeResource;
    // Called when the pool permanently removes a slot (idle timeout, max lifetime, shutdown).
    procedure DestroyInstance(AInstance: TFakeResource);
    // Health check before handing the resource to the caller.
    // Return False → pool discards the slot and tries the next one.
    function  ValidateOnAcquire(AInstance: TFakeResource): Boolean;
    // Cleanup hook called before returning the resource to the idle queue.
    // Return False → pool discards instead of recycling.
    function  ResetOnRelease(AInstance: TFakeResource): Boolean;
    // Final gate: can this resource go back to the idle queue?
    function  CanRecycle(AInstance: TFakeResource): Boolean;
  end;

implementation

constructor TFakeResource.Create(AId: Integer);
begin
  inherited Create;
  FId      := AId;
  FHealthy := True;
end;

procedure TFakeResource.DoWork;
begin
  // Simulate real work (query, HTTP call, etc.)
  Sleep(1);
end;

function TFakeAdapter.Name: string;
begin
  Result := 'fake-pool';
end;

function TFakeAdapter.CreateInstance: TFakeResource;
begin
  Result := TFakeResource.Create(TInterlocked.Increment(FNextId));
  WriteLn(Format('  [adapter] created resource id=%d', [Result.Id]));
end;

procedure TFakeAdapter.DestroyInstance(AInstance: TFakeResource);
begin
  WriteLn(Format('  [adapter] destroyed resource id=%d', [AInstance.Id]));
  AInstance.Free;
end;

function TFakeAdapter.ValidateOnAcquire(AInstance: TFakeResource): Boolean;
begin
  Result := Assigned(AInstance) and AInstance.Healthy;
end;

function TFakeAdapter.ResetOnRelease(AInstance: TFakeResource): Boolean;
begin
  // Clean caller-left state (rollback open transactions, reset cursors, etc.)
  Result := Assigned(AInstance) and AInstance.Healthy;
end;

function TFakeAdapter.CanRecycle(AInstance: TFakeResource): Boolean;
begin
  Result := Assigned(AInstance) and AInstance.Healthy;
end;

end.
