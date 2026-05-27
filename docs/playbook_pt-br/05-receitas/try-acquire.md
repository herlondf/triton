# TryAcquire (não-bloqueante)

Use `TryAcquire` quando preferir rejeição rápida a uma espera bloqueante.
Ideal para APIs onde um 503 imediato é melhor que um timeout tardio.

## Sem espera (retorno imediato)

```pascal
var LLease: ITritonLease<TMeuRecurso>;
begin
  if LPool.TryAcquire(0, LLease) then
  begin
    try
      LLease.Instance.DoWork;
      LLease.Release;
    except
      LLease.Discard;
      raise;
    end;
    LLease := nil;
  end
  else
    // pool esgotado — retornar 503, usar cache, etc.
end;
```

## Com timeout curto

```pascal
if LPool.TryAcquire(500, LLease) then // espera até 500 ms
begin
  // ...
end
else
  WriteLn('Pool ocupado após 500 ms');
```

## Diferença entre Acquire e TryAcquire

| | `Acquire` | `TryAcquire` |
|-|-----------|-------------|
| Sem slot livre | Bloqueia até `AcquireTimeoutMs` | Retorna `False` |
| Timeout | Lança exceção | Retorna `False` |
| Uso típico | Caminho padrão | Caminho crítico de latência |
