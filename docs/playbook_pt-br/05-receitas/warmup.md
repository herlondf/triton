# WarmUp

`WarmUp(N)` pré-cria N slots antes de qualquer `Acquire`, eliminando o custo
de inicialização do caminho da primeira requisição real.

```pascal
LPool := TTriton<TFDConnection>.New(TMeuAdapter.Create, LOptions);

// Pré-abre MinSize conexões — paga TCP + auth agora, não na primeira request
LPool.WarmUp(LOptions.MinSize);

WriteLn(Format('Pool pronto. Idle=%d', [LPool.Snapshot.IdleCount]));
```

## Quando usar

- **Sempre** em aplicações de servidor: elimina latência de cold-start na primeira requisição
- Serviços que recebem picos de tráfego logo após o deploy
- Pools com recursos caros de inicializar (TLS + autenticação)

## Limites

- `WarmUp(N)` limita `N` a `MaxSize` silenciosamente, se você passar mais que isso
- Se `CreateInstance` lançar exceção em algum slot, `WarmUp` **não** engole o erro:
  a exceção propaga para o chamador e o warm-up para ali. Os slots já criados
  até esse ponto não ficam vazando (a rede de segurança do lease os descarta,
  veja [Lease Semantics](../02-conceitos-core/lease-semantics.md)), mas voltam
  descartados, não mantidos
- Pode ser chamado mais de uma vez (útil após Shutdown + reinicialização)

## Boa prática

```pascal
// WarmUp com MinSize garante que o pool nunca está vazio
// na primeira requisição
LPool.WarmUp(LOptions.MinSize);
```
