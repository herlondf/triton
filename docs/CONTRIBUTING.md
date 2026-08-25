# Contribuindo com o Triton

## Escopo

O Triton busca ser uma biblioteca Delphi de pool de recursos genérico com foco em:

- thread safety determinístico — sem lock global no caminho de acquire
- lease semantics explícitas — caller sabe quando tem e quando devolveu o recurso
- observabilidade estruturada — eventos, métricas e leak detection sem acoplamento a logger
- adapters desacoplados — o core não conhece o recurso concreto

## Diretrizes técnicas

- preserve a separação entre `core`, `adapter/` (contrato) e `adapters/` (implementações)
- o core (`Triton.Core`) não deve depender de nenhum adapter concreto
- strings de mensagem ficam em `Triton.Consts` — não adicione literais espalhados
- novos adapters vão em `src/adapters/<protocolo>/` com unit própria
- não acople adapter a protocolo concreto sem necessidade (ex.: FireDAC é genérico por DriverID)

## Fluxo sugerido

1. Abra uma issue descrevendo bug, feature ou novo adapter.
2. Faça uma branch a partir de `main`.
3. Adicione ou ajuste testes em `tests/` quando a mudança afetar comportamento do core.
4. Se estiver criando um novo adapter, adicione também um sample em `samples/NN-nome/`.
5. Compile todos os samples afetados para confirmar que não há regressão.
6. Atualize o playbook em `docs/playbook/` (EN) **e** `docs/playbook_pt-br/` (pt-BR) quando a mudança alterar uso, opções ou comportamento observável: os dois idiomas precisam ficar em consonância.
7. Envie um pull request com descrição objetiva do problema e da solução.

## Validação mínima

Sempre que possível, valide:

- build da suite de testes (`tests/Triton.Tests.dpr` — não tem `.dproj`, compile com `dcc32` apontando `-U` pra `src/core`, `src/adapter`, `src/adapters/*` e a source do DUnitX)
- build de todos os samples (`samples/0N-*/`)
- smoke real quando a mudança tocar lease semantics, housekeeper, backpressure ou leak detection

## Adicionando um novo adapter

1. Crie `src/adapters/<protocolo>/Triton.Adapter.<Nome>.pas`
2. Implemente `ITritonAdapter<T>` com os 7 métodos obrigatórios (`Name`, `CreateInstance`, `DestroyInstance`, `ValidateOnAcquire`, `ValidateDeep`, `ResetOnRelease`, `CanRecycle`)
3. Documente os contratos de segurança (`DestroyInstance` nunca propaga exceção, etc.)
4. Crie `samples/NN-<nome>/` com `.dpr` + `.dproj` demonstrando o adapter
5. Adicione entrada em `docs/playbook/03-adapters/` e `docs/playbook_pt-br/03-adapters/`, e no mapa de samples em ambos os idiomas (`docs/playbook/05-recipes/samples-map.md` e `docs/playbook_pt-br/05-receitas/mapa-de-samples.md`)

## Convenções

- documentação em pt-BR
- código e identificadores seguindo o estilo atual do projeto (prefixo `TTriton`, `ITriton`)
- exemplos pequenos no `README`, detalhes no playbook
- commit messages em pt-BR, imperativo, sem ponto final
