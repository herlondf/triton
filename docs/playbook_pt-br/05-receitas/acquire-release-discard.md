# Acquire, Release e Discard

## Padrão obrigatório

```pascal
LLease := LPool.Acquire; // bloqueia até AcquireTimeoutMs
try
  // usa LLease.Instance normalmente
  LLease.Instance.ExecuteQuery('SELECT 1');

  LLease.Release; // devolve ao pool saudável
except
  LLease.Discard; // destrói — não recicla recurso corrompido
  raise;
end;
LLease := nil;
```

## Por que o try/except é obrigatório

Se uma exceção escapar sem `Discard`, o lease fica como variável local
que será coletada pelo GC da interface — o pool vai receber de volta um
recurso possivelmente em estado inválido (transação aberta, cursor pendente).

## Acquire com timeout

`Acquire` espera até `AcquireTimeoutMs` ms. Se expirar, lança `ETritonAcquireTimeout`.

```pascal
try
  LLease := LPool.Acquire;
except
  on E: ETritonAcquireTimeout do
  begin
    // retornar 503 ou tentar rota alternativa
    raise;
  end;
end;
```

## Discard vs Release

```pascal
// Release: recurso saudável → ResetOnRelease → CanRecycle → fila idle
LLease.Release;

// Discard: recurso comprometido → DestroyInstance → pool cria novo na próxima vez
L1.Instance.Healthy := False;
LLease.Discard;
```
