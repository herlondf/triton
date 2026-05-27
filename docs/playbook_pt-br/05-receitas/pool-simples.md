# Pool Simples

Baseado em `samples/01-fake-adapter/Triton.Sample.Fake.dpr`.

Mínimo necessário para criar um pool funcional com qualquer adapter.

```pascal
uses
  Triton.Core,
  Triton.Core.Options,
  Triton.Core.Interfaces,
  MeuAdapter; // implementa ITritonAdapter<TMeuRecurso>

var
  LPool   : ITriton<TMeuRecurso>;
  LOptions: TTritonOptions;
  LLease  : ITritonLease<TMeuRecurso>;
begin
  LOptions := DefaultTritonOptions;
  LOptions.MinSize := 2;
  LOptions.MaxSize := 10;

  LPool := TTriton<TMeuRecurso>.New(TMeuAdapter.Create, LOptions);

  LLease := LPool.Acquire;
  try
    LLease.Instance.DoWork;
    LLease.Release;
  except
    LLease.Discard;
    raise;
  end;
  LLease := nil;

  LPool.Shutdown;
  LPool := nil;
end;
```
