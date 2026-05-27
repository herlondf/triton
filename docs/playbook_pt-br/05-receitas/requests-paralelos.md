# Requests Paralelos

Baseado em `samples/03-http-client/Triton.Sample.NetHTTP.dpr`.

Cada thread faz seu próprio `Acquire`. O pool garante que cada thread
recebe um slot exclusivo sem compartilhamento.

## Com TParallel.For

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
        WriteLn(Format('Task %d → erro: %s', [AIndex, E.Message]));
        LLease.Discard;
      end;
    end;
    LLease := nil;
  end
);
```

## Comportamento sob contenção

- Se todas as 8 tasks pedirem ao mesmo tempo e `MaxSize = 5`:
  - 5 tasks recebem slot imediatamente
  - 3 tasks ficam aguardando até `AcquireTimeoutMs`
  - Quando uma task faz `Release`, a próxima na fila recebe o slot

## Calibrando MaxSize para parallelismo

```
MaxSize ideal ≈ threads_concorrentes × (tempo_hold / intervalo_entre_requests)
```

Para 8 threads, hold de 200 ms, intervalo de 500 ms:
`MaxSize ≈ 8 × (200/500) ≈ 4` slots já são suficientes.
