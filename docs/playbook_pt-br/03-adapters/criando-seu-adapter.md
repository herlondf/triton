# Criando seu Adapter

Implemente `ITritonAdapter<T>` herdando de `TInterfacedObject`.

## Template mínimo

```pascal
unit MeuAdapter;

interface

uses
  Triton.Adapter.Interfaces;

type
  TMeuRecurso = class
    // seu recurso aqui
  end;

  TMeuAdapter = class(TInterfacedObject, ITritonAdapter<TMeuRecurso>)
  public
    function  Name: string;
    function  CreateInstance: TMeuRecurso;
    procedure DestroyInstance(AInstance: TMeuRecurso);
    function  ValidateOnAcquire(AInstance: TMeuRecurso): Boolean;
    function  ResetOnRelease(AInstance: TMeuRecurso): Boolean;
    function  CanRecycle(AInstance: TMeuRecurso): Boolean;
  end;

implementation

function TMeuAdapter.Name: string;
begin
  Result := 'meu-pool';
end;

function TMeuAdapter.CreateInstance: TMeuRecurso;
begin
  Result := TMeuRecurso.Create;
  // inicialização cara aqui (connect, auth, alloc)
end;

procedure TMeuAdapter.DestroyInstance(AInstance: TMeuRecurso);
begin
  try
    // cleanup (disconnect, free handles)
  except
    // nunca propague exceção aqui
  end;
  AInstance.Free;
end;

function TMeuAdapter.ValidateOnAcquire(AInstance: TMeuRecurso): Boolean;
begin
  Result := Assigned(AInstance) { and AInstance.IsConnected };
end;

function TMeuAdapter.ResetOnRelease(AInstance: TMeuRecurso): Boolean;
begin
  // limpar estado do caller (rollback, limpar headers, etc.)
  Result := Assigned(AInstance);
end;

function TMeuAdapter.CanRecycle(AInstance: TMeuRecurso): Boolean;
begin
  Result := Assigned(AInstance) { and AInstance.IsHealthy };
end;

end.
```

## Checklist

- [ ] `DestroyInstance` nunca propaga exceção
- [ ] `ValidateOnAcquire`, `ResetOnRelease`, `CanRecycle` nunca propagam exceção
- [ ] `CreateInstance` pode lançar — o pool captura e não adiciona o slot
- [ ] Estado do caller é sempre limpo em `ResetOnRelease`
- [ ] Recurso é liberado corretamente em `DestroyInstance`
