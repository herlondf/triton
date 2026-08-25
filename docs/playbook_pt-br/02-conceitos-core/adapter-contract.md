# Adapter Contract

O adapter (`ITritonAdapter<T>`) é a única peça que você escreve para ensinar
o pool a criar, validar e destruir o seu recurso.

## Interface

```pascal
ITritonAdapter<T: class> = interface
  function  Name: string;
  function  CreateInstance: T;
  procedure DestroyInstance(AInstance: T);
  function  ValidateOnAcquire(AInstance: T): Boolean;
  function  ValidateDeep(AInstance: T): Boolean;
  function  ResetOnRelease(AInstance: T): Boolean;
  function  CanRecycle(AInstance: T): Boolean;
end;
```

## Responsabilidade de cada hook

| Hook | Quando é chamado | Retorno |
|------|-----------------|---------|
| `Name` | Ao criar o pool (usado em logs/obs) | Nome descritivo do pool |
| `CreateInstance` | Quando o pool precisa de um slot novo | Nova instância do recurso |
| `DestroyInstance` | Ao evictar ou descartar um slot | — (void) |
| `ValidateOnAcquire` | Antes de entregar ao caller (se `ValidateOnAcquire=True`) | `False` → pool descarta e tenta o próximo |
| `ValidateDeep` | Sonda de keep-alive do housekeeper em slots ociosos (se `KeepAliveIntervalMs>0`) | `False` → slot é descartado como falha de keep-alive |
| `ResetOnRelease` | Ao receber o slot de volta (se `ResetOnRelease=True`) | `False` → pool descarta em vez de reciclar |
| `CanRecycle` | Última verificação antes de colocar na fila idle | `False` → pool descarta |

`ValidateOnAcquire` e `ValidateDeep` são propositalmente separados: `ValidateOnAcquire`
roda a cada empréstimo e deve ser barato (ex.: checar uma flag `Connected` ou rodar um
`SELECT 1` trivial), enquanto `ValidateDeep` só roda periodicamente em background e
pode se dar ao luxo de uma checagem mais cara.

## API pública do pool (`ITriton<T>`)

Além de `Acquire` / `TryAcquire` / `WarmUp` / `Shutdown`, o pool expõe:

| Método / Propriedade | Descrição |
|----------------------|-----------|
| `Snapshot` | Retorna cópia atômica do `TTritonMetricsSnapshot` |
| `EvictIdle` | Dispara evicção idle manualmente (mesma lógica do housekeeper) |
| `Options` | Visão read-only das `TTritonOptions` usadas na criação |
| `Adapter` | Referência ao `ITritonAdapter<T>` usado na criação |

`EvictIdle` é útil em testes ou quando você quer controle manual de evicção
sem o housekeeper rodando.

## Contrato de segurança

- `CreateInstance` pode lançar exceção — o pool não adicionará o slot
- `DestroyInstance` nunca deve lançar exceção — use try/except internamente
- `ValidateOnAcquire`, `ValidateDeep`, `ResetOnRelease` e `CanRecycle` nunca devem lançar exceção
