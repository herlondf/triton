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

Se uma exceção escapar sem `Discard`, a última referência de interface do
lease ainda cai quando a variável sai de escopo, e a rede de segurança do
pool recupera o slot como um `Discard` implícito (veja [Lease Semantics](../02-conceitos-core/lease-semantics.md)),
em vez de contaminar o pool com um recurso deixado em estado possivelmente
inválido (transação aberta, cursor pendente). Mas depender dessa rede
significa perder o ponto de chamada de `LLease.Discard` num stack trace e
qualquer chance de logar a falha específica antes do recurso ser destruído;
chame `Discard` explicitamente para que o slot seja recuperado de forma
imediata e observável, não só quando a referência de interface for coletada.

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
