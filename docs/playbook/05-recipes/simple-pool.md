# Simple Pool

Based on `samples/01-fake-adapter/Triton.Sample.Fake.dpr`.

Minimum required to create a working pool with any adapter.

```pascal
uses
  Triton.Core,
  Triton.Core.Options,
  Triton.Core.Interfaces,
  MyAdapter; // implements ITritonAdapter<TMyResource>

var
  LPool   : ITriton<TMyResource>;
  LOptions: TTritonOptions;
  LLease  : ITritonLease<TMyResource>;
begin
  LOptions := DefaultTritonOptions;
  LOptions.MinSize := 2;
  LOptions.MaxSize := 10;

  LPool := TTriton<TMyResource>.New(TMyAdapter.Create, LOptions);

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
