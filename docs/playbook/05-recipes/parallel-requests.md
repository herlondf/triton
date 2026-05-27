# Parallel Requests

Based on `samples/03-http-client/Triton.Sample.NetHTTP.dpr`.

Each thread calls its own `Acquire`. The pool guarantees that each thread
receives an exclusive slot with no sharing.

## With TParallel.For

```pascal
uses System.Threading;

TParallel.For(1, 8,
  procedure(AIndex: Integer)
  var
    LLease: ITritonLease<THTTPClient>;
    LResp : IHTTPResponse;
  begin
    LLease := LPool.Acquire;
    try
      LResp := LLease.Instance.Get('https://api.example.com/data');
      WriteLn(Format('Task %d → HTTP %d', [AIndex, LResp.StatusCode]));
      LLease.Release;
    except
      on E: Exception do
      begin
        WriteLn(Format('Task %d → error: %s', [AIndex, E.Message]));
        LLease.Discard;
      end;
    end;
    LLease := nil;
  end
);
```

## Behaviour under contention

- If all 8 tasks request at the same time and `MaxSize = 5`:
  - 5 tasks receive a slot immediately
  - 3 tasks wait up to `AcquireTimeoutMs`
  - When a task calls `Release`, the next task in queue receives the slot

## Sizing MaxSize for parallelism

```
Ideal MaxSize ≈ concurrent_threads × (hold_time / request_interval)
```

For 8 threads, 200 ms hold, 500 ms interval:
`MaxSize ≈ 8 × (200/500) ≈ 4` slots are already sufficient.
