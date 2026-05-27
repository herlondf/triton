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

- `WarmUp(N)` aceita `0 ≤ N ≤ MaxSize`
- Se `CreateInstance` falhar em algum slot, `WarmUp` continua tentando os restantes
- Pode ser chamado mais de uma vez (útil após Shutdown + reinicialização)

## Boa prática

```pascal
// WarmUp com MinSize garante que o pool nunca está vazio
// na primeira requisição
LPool.WarmUp(LOptions.MinSize);
```
