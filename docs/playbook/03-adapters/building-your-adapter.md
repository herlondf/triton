# Building Your Own Adapter

Implement `ITritonAdapter<T>` by extending `TInterfacedObject`.

## Minimum template

```pascal
unit MyAdapter;

interface

uses
  Triton.Adapter.Interfaces;

type
  TMyResource = class
    // your resource here
  end;

  TMyAdapter = class(TInterfacedObject, ITritonAdapter<TMyResource>)
  public
    function  Name: string;
    function  CreateInstance: TMyResource;
    procedure DestroyInstance(AInstance: TMyResource);
    function  ValidateOnAcquire(AInstance: TMyResource): Boolean;
    function  ValidateDeep(AInstance: TMyResource): Boolean;
    function  ResetOnRelease(AInstance: TMyResource): Boolean;
    function  CanRecycle(AInstance: TMyResource): Boolean;
  end;

implementation

function TMyAdapter.Name: string;
begin
  Result := 'my-pool';
end;

function TMyAdapter.CreateInstance: TMyResource;
begin
  Result := TMyResource.Create;
  // expensive initialization here (connect, auth, alloc)
end;

procedure TMyAdapter.DestroyInstance(AInstance: TMyResource);
begin
  try
    // cleanup (disconnect, free handles)
  except
    // never propagate exceptions here
  end;
  AInstance.Free;
end;

function TMyAdapter.ValidateOnAcquire(AInstance: TMyResource): Boolean;
begin
  Result := Assigned(AInstance) { and AInstance.IsConnected };
end;

function TMyAdapter.ValidateDeep(AInstance: TMyResource): Boolean;
begin
  // periodic keep-alive probe, only called by the housekeeper on idle slots
  // when KeepAliveIntervalMs > 0; can afford to be more expensive than
  // ValidateOnAcquire (e.g. an actual round-trip instead of a flag check)
  Result := Assigned(AInstance) { and AInstance.IsConnected };
end;

function TMyAdapter.ResetOnRelease(AInstance: TMyResource): Boolean;
begin
  // clear caller state (rollback, clear headers, etc.)
  Result := Assigned(AInstance);
end;

function TMyAdapter.CanRecycle(AInstance: TMyResource): Boolean;
begin
  Result := Assigned(AInstance) { and AInstance.IsHealthy };
end;

end.
```

## Checklist

- [ ] `DestroyInstance` never propagates exceptions
- [ ] `ValidateOnAcquire`, `ValidateDeep`, `ResetOnRelease`, `CanRecycle` never propagate exceptions
- [ ] `CreateInstance` may raise — the pool captures it and discards the slot
- [ ] Caller state is always cleared in `ResetOnRelease`
- [ ] Resource is properly freed in `DestroyInstance`
