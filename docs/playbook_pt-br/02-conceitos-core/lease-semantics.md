# Lease Semantics

Um **lease** (`ITritonLease<T>`) é o contrato de posse temporária de um recurso.
Enquanto o lease estiver ativo, o recurso pertence exclusivamente à thread que o adquiriu.

## Ciclo de vida

```
LLease := LPool.Acquire;       // pool reserva um slot e entrega ao chamador
try
  LLease.Instance.DoSomething; // usa o recurso via .Instance
  LLease.Release;              // devolve ao pool (ResetOnRelease é chamado antes)
except
  LLease.Discard;              // slot destruído — pool criará um novo no próximo Acquire
  raise;
end;
LLease := nil;                 // não é obrigatório, mas limpa a referência
```

## Release vs Discard

| Ação | Quando usar | O que acontece |
|------|-------------|----------------|
| `Release` | Recurso saudável | `ResetOnRelease` → `CanRecycle` → volta à fila idle |
| `Discard` | Recurso corrompido/quebrado | Slot destruído imediatamente, sem reciclar |

## Regra de ouro

Sempre chame `Discard` dentro do `except`. Devolver ao pool um recurso em estado
inválido contamina a próxima thread que receber esse slot.

## IsReleased

`ITritonLease<T>` expõe uma propriedade `IsReleased` que retorna `True` depois
que `Release` ou `Discard` foi chamado. Útil para guards defensivos:

```pascal
if not LLease.IsReleased then
  LLease.Discard;
```

## Leak detection

Se um lease for mantido além de `LeakDetectionThresholdMs`, o pool emite uma
observação `poLeakDetected` via `OnObservation` **e** chama `OnLeakDetected`
se estiver configurado. Isso não força liberação — é apenas um sinal para o seu logger/APM.
