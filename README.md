# Triton

> *Filho de Poseidon, guardião das profundezas: retém o que não pode se perder.*

<p align="center">
  <img src="docs/logo.png" alt="Triton" width="200">
</p>

<p align="center">
  <strong>Pool de recursos genérico e de alto desempenho para Delphi</strong><br>
  Semântica de lease, backpressure, LIFO/FIFO, métricas estruturadas e adapters plugáveis.
</p>

<p align="center">
  <a href="./LICENSE"><img src="https://img.shields.io/badge/licença-MIT-green?style=flat-square" alt="Licença MIT"></a>
  <img src="https://img.shields.io/badge/Delphi-12%2B-red?style=flat-square" alt="Delphi 12+">
  <img src="https://img.shields.io/badge/testes-30%20passando-brightgreen?style=flat-square" alt="30 testes passando">
</p>

<p align="center">
  <a href="./docs/playbook_pt-br/README.md">Playbook</a> •
  <a href="./docs/CONTRIBUTING.md">Contribuindo</a>
</p>

---

Triton é uma biblioteca Delphi para pooling de recursos orientada à produção. Foi criada para substituir implementações legadas que sofrem de locks globais de escrita no caminho quente, crescimento ilimitado e ausência de observabilidade nativa. Inspirado em [HikariCP](https://github.com/brettwooldridge/HikariCP), [Apache Commons Pool 2](https://commons.apache.org/proper/commons-pool/) e [Npgsql](https://github.com/npgsql/npgsql), Triton leva essas mesmas ideias a sério no Delphi.

---

## Por que o Triton?

Pools Delphi legados tipicamente:

- Adquirem e selecionam itens dentro de um **lock global de escrita**: todas as threads serializam na criação
- Fazem **busca linear O(n)** para encontrar um item ocioso
- Não têm **`MaxSize` real**: sob carga, o pool simplesmente cresce sem parar
- Não oferecem **backpressure**: threads se acumulam sem disjuntor
- Misturam **infraestrutura de pool com política específica do recurso**
- Não têm **métricas nativas**: não é possível observar o que está acontecendo

O Triton resolve todos esses pontos separando o core do pool da política do adapter, garantindo reserva atômica do slot e oferecendo observabilidade estruturada desde o início.

---

## Funcionalidades Principais

| Funcionalidade | Descrição |
|----------------|-----------|
| **Lease atômico** | Um slot é reservado antes de qualquer instância ser entregue ao chamador; dois leases nunca compartilham o mesmo recurso |
| **Backpressure** | `MaxPendingWaiters` rejeita tentativas de acquire quando a fila de espera está cheia, devolvendo uma falha rápida em vez de travar |
| **WarmUp** | Pré-aloca um número configurado de recursos antes do servidor começar a aceitar tráfego |
| **LIFO / FIFO** | Política de reutilização de idle configurável: LIFO favorece conexões usadas mais recentemente ("quentes"); FIFO garante equidade |
| **Semântica de lease** | O chamador recebe um `ITritonLease<T>`; chamar `Release` recicla, `Discard` destrói |
| **ValidateOnAcquire** | O adapter executa um health check antes de entregar o recurso; conexões falhas são substituídas de forma transparente |
| **ResetOnRelease** | O adapter limpa o estado do recurso (ex.: rollback) antes de devolvê-lo à fila ociosa |
| **Detecção de leak** | Leases mantidos por mais tempo que `LeakDetectionThresholdMs` emitem uma observação estruturada e incrementam um contador |
| **Keep-alive** | Manutenção em background sonda conexões ociosas periodicamente para mantê-las saudáveis |
| **Housekeeper** | Worker interno leve executa evicção e keep-alive fora do caminho quente |
| **Métricas estruturadas** | `Snapshot()` retorna um `TTritonMetricsSnapshot` completo com contadores, picos e percentis |
| **Observabilidade plugável** | `OnObservation` emite eventos estruturados em caminhos lentos e de falha, sem acoplamento a nenhum backend de log |
| **Core genérico** | `TTriton<T>` funciona com qualquer tipo de recurso via `ITritonAdapter<T>` tipado |

---

## Arquitetura

O Triton é organizado em três camadas: o core não conhece conexões, transações ou drivers; o adapter decide como criar, validar, resetar e destruir o recurso.

```
Samples / Testes
       │
       ▼
   Adapters          ← políticas por tipo de recurso (FireDAC, THTTPClient, TIdSMTP, custom…)
       │
       ▼
 Base do adapter     ← contrato ITritonAdapter<T> de hooks de lifecycle
       │
       ▼
    Core             ← concorrência, slot state machine, fila, capacidade, métricas
```

Detalhes de cada camada no [playbook](./docs/playbook_pt-br/01-visao-geral/arquitetura-em-camadas.md).

---

## O Ciclo de Vida do Pool em Ação

<p align="center">
  <img src="docs/pool-lifecycle-animation_pt-br.svg" alt="Animação do ciclo de vida de um pool Triton: warm-up, acquire/release normal, crescimento sob pico de carga, esgotamento e recuperação escalonada por ociosidade" width="960"/>
</p>

Cinco fases, um loop de 36 segundos: o **warm-up** cria as `MinSize` instâncias de uma vez; o **fluxo normal** faz as mesmas instâncias girarem entre `Acquire`/`Release`; um **pico de carga** cresce o pool além do `MinSize` até o `MaxSize`; o **esgotamento** mostra o que o caller realmente vê quando todo slot está emprestado e o `AcquireTimeoutMs` se esgota; a **recuperação** é onde `IdleTimeoutMs` e `IdleTimeoutJitterMs` entram em ação: as extras fecham em onda escalonada em vez de todas de uma vez, enquanto as instâncias de `MinSize` ficam paradas o tempo todo (só são recicladas de forma preguiçosa pelo `MaxLifetimeMs`, no próximo `Acquire` ou `Release`, nunca evictadas proativamente pelo housekeeper).

---

## Início Rápido

### 1. Defina um adapter para o seu recurso

```delphi
uses Triton.Core, Triton.Adapter.Interfaces;

type
  TMeuAdapter = class(TInterfacedObject, ITritonAdapter<TMeuConector>)
  public
    function  CreateInstance: TMeuConector;
    procedure DestroyInstance(AInstance: TMeuConector);
    function  ValidateOnAcquire(AInstance: TMeuConector): Boolean;
    function  ResetOnRelease(AInstance: TMeuConector): Boolean;
    function  CanRecycle(AInstance: TMeuConector): Boolean;
    function  Name: string;
  end;
```

### 2. Crie e aqueça o pool

```delphi
uses Triton.Core, Triton.Core.Options;

var
  LOptions: TTritonOptions;
  LPool: ITriton<TMeuConector>;
begin
  LOptions := DefaultTritonOptions;
  LOptions.MinSize               := 5;
  LOptions.MaxSize               := 20;
  LOptions.AcquireTimeoutMs      := 3000;
  LOptions.IdleTimeoutMs         := 60000;
  LOptions.MaxLifetimeMs         := 1800000;
  LOptions.MaxPendingWaiters     := 50;
  LOptions.ValidateOnAcquire     := True;
  LOptions.ResetOnRelease        := True;
  LOptions.IdleReusePolicy       := irpLIFO;
  LOptions.HousekeeperIntervalMs := 30000;

  LPool := TTriton<TMeuConector>.New(TMeuAdapter.Create, LOptions);
  LPool.WarmUp(LOptions.MinSize);
end;
```

### 3. Adquira e libere

```delphi
var
  LLease: ITritonLease<TMeuConector>;
begin
  LLease := LPool.Acquire;
  try
    ExecutarOperacao(LLease.Instance);
    LLease.Release;   // reseta estado e devolve à fila ociosa
  except
    LLease.Discard;   // destrói o slot, pool cria um novo na próxima vez
    raise;
  end;
  LLease := nil;
end;
```

Acquire não-bloqueante, com backpressure via `TryAcquire`, está na receita [Acquire não-bloqueante](./docs/playbook_pt-br/05-receitas/try-acquire.md) do playbook.

---

## Referência de Configuração

| Opção | Tipo | Padrão | Descrição |
|-------|------|--------|-----------|
| `MinSize` | Integer | 0 | Mínimo de recursos ociosos mantidos |
| `MaxSize` | Integer | 32 | Máximo de recursos que o pool pode criar |
| `AcquireTimeoutMs` | Cardinal | 5000 | Tempo máximo de espera por um recurso disponível (ms) |
| `IdleTimeoutMs` | Cardinal | 30000 | Tempo máximo que um recurso pode ficar ocioso antes de ser evictado (ms) |
| `MaxLifetimeMs` | Cardinal | 0 | Tempo de vida máximo de qualquer recurso (ms); 0 = desativado |
| `ExpirationJitterMs` | Cardinal | 0 | Jitter aleatório subtraído do lifetime para evitar expiração sincronizada |
| `IdleTimeoutJitterMs` | Cardinal | High(Cardinal) (herda `ExpirationJitterMs`) | Jitter específico do `IdleTimeoutMs`: configure quando o valor do jitter se aproximar ou ultrapassar o `IdleTimeoutMs`, senão a janela de evicção por ociosidade colapsa pra "em qualquer ponto entre ~0 e IdleTimeoutMs" |
| `LeakDetectionThresholdMs` | Cardinal | 0 | Emite observação se um lease ficar aberto além deste tempo (0 = desativado) |
| `KeepAliveIntervalMs` | Cardinal | 0 | Com que frequência sondar recursos ociosos (0 = desativado) |
| `HousekeeperIntervalMs` | Cardinal | 0 | Com que frequência o worker em background executa manutenção (0 = desativado) |
| `IdleReusePolicy` | Enum | `irpLIFO` | `irpLIFO` (mais recente primeiro) ou `irpFIFO` |
| `MaxPendingWaiters` | Integer | 0 | Máximo de threads aguardando um recurso; 0 = ilimitado |
| `ValidateOnAcquire` | Boolean | True | Executa `adapter.ValidateOnAcquire` antes de entregar o recurso |
| `ResetOnRelease` | Boolean | True | Executa `adapter.ResetOnRelease` antes de devolver o recurso ao idle |
| `MetricsEnabled` | Boolean | True | Coleta percentis de latência de acquire e picos detalhados |
| `OnLeakDetected` | Callback | nil | Chamado quando um possível leak de lease é detectado |
| `OnObservation` | Callback | nil | Recebe eventos estruturados `TTritonObservation` |

---

## Adapters

Implemente `ITritonAdapter<T>` para fazer o pool funcionar com qualquer recurso: `CreateInstance`, `DestroyInstance`, `ValidateOnAcquire`, `ResetOnRelease`, `CanRecycle` e `Name`. Contrato completo no [playbook](./docs/playbook_pt-br/02-conceitos-core/adapter-contract.md).

### Adapters Incluídos

| Adapter | Recurso | Unit |
|---------|---------|------|
| `TTritonFireDACAdapter` | `TFDConnection`, qualquer driver FireDAC (PG, MSSQL, MySQL, Oracle…) | `Triton.Adapter.FireDAC` |
| `TTritonNetHTTPAdapter` | `THTTPClient`, cliente HTTP built-in do Delphi, zero deps extras | `Triton.Adapter.NetHTTP` |
| `TTritonSMTPAdapter` | `TIdSMTP`, Indy SMTP com suporte a SSL/STARTTLS | `Triton.Adapter.SMTP` |

---

## Métricas e Observabilidade

`LPool.Snapshot` retorna contadores, picos e percentis de latência (`P95AcquireMs`, `P99AcquireMs`); `OnObservation` emite eventos estruturados (timeout, falha de create/validate/reset, leak, housekeeper) para o seu backend de log ou APM. Detalhes e exemplos no [playbook](./docs/playbook_pt-br/04-operacao-e-runtime/metricas-e-snapshot.md).

---

## Performance & Benchmarks

Medido em dois níveis: um microbenchmark isolado da primitiva `Acquire`/`Release` (zero syscalls no caminho sem contenção, hot path sem alocação) e um soak de mundo real (mesmo servidor HTTP, mesmo driver de banco, só o pool muda) com **2000 usuários virtuais por 20 minutos**, ~40:1 de contenção, PostgreSQL:

| Métrica | Pool de referência | **Triton** |
|---|---|---|
| Throughput | 912 req/s | **967 req/s** (+6%) |
| Latência mediana | 270 ms | **228 ms** (−16%) |
| p95 | 2,15 s | **1,83 s** (−15%) |

> Sob carga moderada os dois pools empatam; a vantagem do Triton aparece sob **alta contenção**, na cauda de latência e na taxa de falha. Reprodução em `samples/05-benchmark-sqlite` e `samples/06-benchmark-pool-latency`.

---

## Inspirações

| Biblioteca | O que foi aproveitado |
|------------|----------------------|
| [HikariCP](https://github.com/brettwooldridge/HikariCP) | `LeakDetectionThreshold`, `MaxLifetime`, keep-alive, guia de sizing com pool fixo |
| [Apache Commons Pool 2](https://commons.apache.org/proper/commons-pool/) | Política FIFO/LIFO, padrão Evictor, manutenção fora do caminho quente |
| [Npgsql](https://github.com/npgsql/npgsql) | Pool como infraestrutura de primeira classe, observabilidade plugável |
| [Go sync.Pool](https://pkg.go.dev/sync) | Referência de design do hot path (sharding por core considerado, não adotado) |
| [ASP.NET Core ObjectPool](https://learn.microsoft.com/en-us/aspnet/core/performance/objectpool) | Lifecycle explícito de `Create` / `Return` com política de reset |

---

## Documentação

A referência completa está no [Playbook](./docs/playbook_pt-br/README.md), um guia modular cobrindo conceitos, adapters, operação e receitas.

| Seção | Conteúdo |
|-------|----------|
| [Visão geral](./docs/playbook_pt-br/01-visao-geral/README.md) | O que é o Triton, arquitetura em camadas, quando usar |
| [Conceitos core](./docs/playbook_pt-br/02-conceitos-core/README.md) | Lease semantics, slot state machine, adapter contract, opções |
| [Adapters](./docs/playbook_pt-br/03-adapters/README.md) | FireDAC, THTTPClient, TIdSMTP, criando seu adapter |
| [Operação e runtime](./docs/playbook_pt-br/04-operacao-e-runtime/README.md) | Observabilidade, métricas, backpressure, leak detection, housekeeper |
| [Receitas](./docs/playbook_pt-br/05-receitas/README.md) | Padrões prontos para cenários comuns |

---

## A Família Olímpica

> *Poseidon comanda os mares: poder bruto, a engine assíncrona sob as ondas.*
> *Triton, seu filho, guarda as profundezas: retém as conexões que não podem se perder.*
> *Hermes percorre todos os reinos: carrega mensagens, mais rápido que qualquer onda.*
> *Hefesto forja nas profundezas: invisível, incansável, transformando matéria bruta em obra acabada.*
> *Apollo é o deus da luz e da verdade: traz tudo à luz.*

| Projeto | Mito | Papel |
|---------|------|-------|
| [**Poseidon**](https://github.com/herlondf/poseidon) | Deus dos mares | Framework HTTP assíncrono nativo + engine de I/O (IOCP/RIO, io_uring/epoll) |
| **Triton** (esta) | Filho de Poseidon, guardião das profundezas | Pool de recursos genérico (conexões, clientes, SMTP) |
| [**Hermes**](https://github.com/herlondf/hermes) | Mensageiro dos deuses, guia entre os reinos | Cliente Redis (chave-valor, pub/sub, mensageria) |
| [**Hefesto**](https://github.com/herlondf/hefesto) | Forjador dos deuses, trabalha nas sombras | Jobs em background (filas, workers, retry, agendamento) |
| [**Apollo**](https://github.com/herlondf/apollo) | Deus da luz e da verdade, traz as coisas à luz | Logging estruturado (sinks assíncronos, OTLP, Seq, Loki, Datadog) |

---

## Contribuindo

Veja [CONTRIBUTING.md](./docs/CONTRIBUTING.md) com diretrizes sobre adapters, testes, atualização do playbook e fluxo de pull request.

---

## Licença

MIT

---

> 🇺🇸 Read this document in English: [README_en.md](./README_en.md)
