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

## E se eu esquecer de chamar Release ou Discard?

O pool ainda recupera o slot: quando a última referência de interface ao
lease cai (o `LLease := nil` acima, ou a variável simplesmente sai de
escopo) sem que `Release`/`Discard` jamais tenham sido chamados, o pool
trata isso como um `Discard` implícito, o recurso é destruído, não fica
perdido silenciosamente. Essa é uma rede de segurança, não um substituto
para chamar `Release`/`Discard` você mesmo: você ainda não vai ter um
stack trace apontando para o `Acquire` responsável, e esse caminho também
é o que faz a detecção de leak (abaixo) disparar mesmo quando o chamador
nunca libera explicitamente. Veja [Detecção de leak](../04-operacao-e-runtime/leak-detection.md)
para o mecanismo completo.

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
