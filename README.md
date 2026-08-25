# Triton

> *Filho de Poseidon, guardião das profundezas — retém o que não pode se perder.*

<p align="center">
  <img src="docs/logo.png" alt="Triton" width="200">
</p>

<p align="center">
  <strong>Pool de recursos genérico e de alto desempenho para Delphi</strong><br>
  Semântica de lease, backpressure, LIFO/FIFO, métricas estruturadas e adapters plugáveis.
</p>

<p align="center">
  <a href="./LICENSE">MIT</a> •
  <a href="./docs/playbook_pt-br/README.md">Playbook</a> •
  <a href="./docs/CONTRIBUTING.md">Contribuindo</a>
</p>

---

Triton é uma biblioteca Delphi para pooling de recursos orientada à produção. Foi criada para substituir implementações legadas que sofrem de locks globais de escrita no caminho quente, crescimento ilimitado e ausência de observabilidade nativa. Inspirado em [HikariCP](https://github.com/brettwooldridge/HikariCP), [Apache Commons Pool 2](https://commons.apache.org/proper/commons-pool/) e [Npgsql](https://github.com/npgsql/npgsql), Triton leva essas mesmas ideias a sério no Delphi.

---

## Por que o Triton?

Pools Delphi legados tipicamente:

- Adquirem e selecionam itens dentro de um **lock global de escrita** — todas as threads serializam na criação
- Fazem **busca linear O(n)** para encontrar um item ocioso
- Não têm **`MaxSize` real** — sob carga, o pool simplesmente cresce sem parar
- Não oferecem **backpressure** — threads se acumulam sem disjuntor
- Misturam **infraestrutura de pool com política específica do recurso**
- Não têm **métricas nativas** — não é possível observar o que está acontecendo

O Triton resolve todos esses pontos separando o core do pool da política do adapter, garantindo reserva atômica do slot e oferecendo observabilidade estruturada desde o início.

---

## Funcionalidades Principais

| Funcionalidade | Descrição |
|----------------|-----------|
| **Lease atômico** | Um slot é reservado antes de qualquer instância ser entregue ao chamador — dois leases nunca compartilham o mesmo recurso |
| **Backpressure** | `MaxPendingWaiters` rejeita tentativas de acquire quando a fila de espera está cheia, devolvendo uma falha rápida em vez de travar |
| **WarmUp** | Pré-aloca um número configurado de recursos antes do servidor começar a aceitar tráfego |
| **LIFO / FIFO** | Política de reutilização de idle configurável — LIFO favorece conexões usadas mais recentemente ("quentes"); FIFO garante equidade |
| **Semântica de lease** | O chamador recebe um `ITritonLease<T>`; chamar `Release` recicla, `Discard` destrói |
| **ValidateOnAcquire** | O adapter executa um health check antes de entregar o recurso; conexões falhas são substituídas de forma transparente |
| **ResetOnRelease** | O adapter limpa o estado do recurso (ex.: rollback) antes de devolvê-lo à fila ociosa |
| **Detecção de leak** | Leases mantidos por mais tempo que `LeakDetectionThresholdMs` emitem uma observação estruturada e incrementam um contador |
| **Keep-alive** | Manutenção em background sonda conexões ociosas periodicamente para mantê-las saudáveis |
| **Housekeeper** | Worker interno leve executa evicção e keep-alive fora do caminho quente |
| **Métricas estruturadas** | `Snapshot()` retorna um `TTritonMetricsSnapshot` completo com contadores, picos e percentis |
| **Observabilidade plugável** | `OnObservation` emite eventos estruturados em caminhos lentos e de falha — sem acoplamento a nenhum backend de log |
| **Core genérico** | `TTriton<T>` funciona com qualquer tipo de recurso via `ITritonAdapter<T>` tipado |

---

## Arquitetura

O Triton é organizado em três camadas. Cada camada depende apenas da camada abaixo.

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

**O core não conhece conexões, transações ou drivers.** Ele coordena estado de slot, concorrência, capacidade, filas de espera, timeouts, lifetimes e métricas. O adapter decide como criar, validar, resetar e destruir o recurso.

---

## O Ciclo de Vida do Pool em Ação

<p align="center">
  <img src="docs/pool-lifecycle-animation_pt-br.svg" alt="Animação do ciclo de vida de um pool Triton: warm-up, acquire/release normal, crescimento sob pico de carga, esgotamento e recuperação escalonada por ociosidade" width="960"/>
</p>

Cinco fases, um loop de 36 segundos: o **warm-up** cria as `MinSize` instâncias de uma vez; o **fluxo normal** faz as mesmas instâncias girarem entre `Acquire`/`Release`; um **pico de carga** cresce o pool além do `MinSize` até o `MaxSize`; o **esgotamento** mostra o que o caller realmente vê quando todo slot está emprestado e o `AcquireTimeoutMs` se esgota; a **recuperação** é onde `IdleTimeoutMs` e `IdleTimeoutJitterMs` entram em ação — as extras fecham em onda escalonada em vez de todas de uma vez, enquanto as instâncias de `MinSize` ficam paradas o tempo todo (só são recicladas de forma preguiçosa pelo `MaxLifetimeMs`, no próximo `Acquire` ou `Release`, nunca evictadas proativamente pelo housekeeper).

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
    LLease.Discard;   // destrói o slot — pool cria um novo na próxima vez
    raise;
  end;
  LLease := nil;
end;
```

### 4. Acquire não-bloqueante (com backpressure)

```delphi
var
  LLease: ITritonLease<TMeuConector>;
begin
  if not LPool.TryAcquire(500, LLease) then
  begin
    // pool esgotado — retornar 503, usar fallback, etc.
    Exit;
  end;
  try
    ExecutarOperacao(LLease.Instance);
    LLease.Release;
  except
    LLease.Discard;
    raise;
  end;
  LLease := nil;
end;
```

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
| `IdleTimeoutJitterMs` | Cardinal | High(Cardinal) (herda `ExpirationJitterMs`) | Jitter específico do `IdleTimeoutMs` — configure quando o valor do jitter se aproximar ou ultrapassar o `IdleTimeoutMs`, senão a janela de evicção por ociosidade colapsa pra "em qualquer ponto entre ~0 e IdleTimeoutMs" |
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

## Contrato do Adapter

Implemente `ITritonAdapter<T>` para fazer o pool funcionar com qualquer recurso:

| Método | Responsabilidade |
|--------|-----------------|
| `CreateInstance` | Alocar e conectar um novo recurso |
| `DestroyInstance` | Liberar o recurso com segurança |
| `ValidateOnAcquire` | Health check antes da entrega (ex.: `SELECT 1`) |
| `ResetOnRelease` | Limpar o estado antes do reuso (ex.: `ROLLBACK`) |
| `CanRecycle` | Retornar `False` para descartar em vez de reciclar |
| `Name` | Nome legível do adapter para diagnóstico |

### Adapters Incluídos

| Adapter | Recurso | Unit |
|---------|---------|------|
| `TTritonFireDACAdapter` | `TFDConnection` — qualquer driver FireDAC (PG, MSSQL, MySQL, Oracle…) | `Triton.Adapter.FireDAC` |
| `TTritonNetHTTPAdapter` | `THTTPClient` — cliente HTTP built-in do Delphi, zero deps extras | `Triton.Adapter.NetHTTP` |
| `TTritonSMTPAdapter` | `TIdSMTP` — Indy SMTP com suporte a SSL/STARTTLS | `Triton.Adapter.SMTP` |

---

## Métricas e Observabilidade

`LPool.Snapshot` retorna um `TTritonMetricsSnapshot`:

```delphi
var S := LPool.Snapshot;
WriteLn('Ociosos  : ', S.IdleCount);
WriteLn('Em uso   : ', S.BorrowedCount);
WriteLn('P95 acq  : ', S.P95AcquireMs:0:2, 'ms');
WriteLn('Rejeitados: ', S.AcquireRejectedCount);
WriteLn('Leaks    : ', S.LeakDetectedCount);
```

Para observabilidade orientada a eventos, configure `OnObservation`:

```delphi
LOptions.OnObservation := procedure(const AObs: TTritonObservation)
begin
  // encaminhe para o seu backend de log/tracing
  Logger.Warn('[%s] %s: %s', [
    AObs.PoolName,
    GetEnumName(TypeInfo(TTritonObservationKind), Ord(AObs.Kind)),
    AObs.Detail
  ]);
end;
```

Tipos de observação emitidos pelo core:

| Tipo | Quando |
|------|--------|
| `poAcquireTimeout` | Acquire expirou aguardando um slot |
| `poAcquireRejected` | Cota de `MaxPendingWaiters` atingida |
| `poCreateFailure` | O adapter falhou ao criar uma nova instância |
| `poValidationFailure` | `ValidateOnAcquire` retornou `False` |
| `poResetFailure` | `ResetOnRelease` lançou exceção |
| `poRecycleFailure` | `CanRecycle` retornou `False` ou lançou exceção |
| `poKeepAliveFailure` | Sonda de keep-alive falhou |
| `poLeakDetected` | Lease mantido além de `LeakDetectionThresholdMs` |
| `poHousekeeperFailure` | Ciclo de manutenção em background lançou exceção |

---

## Build

O projeto usa Delphi 12 (RAD Studio). Sem dependências externas de runtime além da RTL do Delphi — os adapters requerem apenas o que encapsulam (FireDAC, IndyProtocols).

Abra qualquer `.dproj` diretamente no IDE do Delphi, ou compile via MSBuild:

```powershell
msbuild samples\01-fake-adapter\Triton.Sample.Fake.dproj /p:Config=Release /p:Platform=Win32
```

---

## Testes

A suite DUnitX fica em `tests/` e cobre 24 casos de teste:

- Lifecycle do core (criar, adquirir, liberar, descartar, shutdown)
- Timeout e rejeição sob concorrência
- `MaxLifetimeMs`, `ExpirationJitterMs`, `IdleTimeoutMs`
- `WarmUp`, `EvictIdle`, `KeepAlive`
- Threshold de detecção de leak e callback
- `IdleReusePolicy` (FIFO e LIFO)
- Falha de create, falha de validação, falha de reset, falha de recycle
- Eventos estruturados `OnObservation`
- Worker em background do Housekeeper

```powershell
msbuild tests\Triton.Tests.dproj /p:Config=Release /p:Platform=Win32
```

---

## Performance & Benchmarks

O Triton é medido em dois níveis: um **microbenchmark de pool** que estressa só a primitiva de acquire/release, e um **soak de mundo real** que troca o Triton por outro pool sob uma carga idêntica de HTTP + banco.

### Primitiva de pool (microbenchmark)

Um laço apertado de `Acquire`/`Release` em N threads sobre um recurso fake (sem I/O) isola o custo do pool em si — o lock futex de 3 estados e a free-list de leases. É aqui que o design compensa: um acquire/release sem contenção é um store atômico puro, com **zero syscalls** (o lock só acorda o futex quando há de fato um waiter parado), e o hot path **não aloca nada** (leases são recicladas, não alocadas no heap a cada acquire).

### Soak de mundo real (mesmo servidor, mesmo driver — só o pool muda)

Para medir o pool isolado do resto da pilha, o **mesmo** servidor HTTP e o **mesmo** driver de banco (ADRConnection) foram rodados com dois pools — Triton e um pool de referência maduro — sob uma carga idêntica de CRUD + ping via [k6](https://k6.io). Só a primitiva de pool muda entre as rodadas, então qualquer diferença é do pool.

Rodada de endurance — **2000 usuários virtuais, 20 minutos**, ~40:1 de contenção (pool de 50), PostgreSQL:

| Métrica | Pool de referência | **Triton** |
|---|---|---|
| Requests servidos | 1.122.415 | **1.189.696** |
| Throughput | 912 req/s | **967 req/s** (+6%) |
| Falhas | 3,01% | **2,77%** |
| Latência mediana | 270 ms | **228 ms** (−16%) |
| p95 | 2,15 s | **1,83 s** (−15%) |
| Crashes / access violations | nenhum | nenhum |

Os dois pools ficaram de pé a rodada inteira — mais de **um milhão de requests cada** — com zero crashes e zero access violations sob churn sustentado.

Lendo os números com honestidade: sob carga **moderada** os dois pools praticamente empatam. A carga de CRUD é DB-bound, então o overhead do pool (microssegundos) fica mascarado pela latência da query (milissegundos). A diferença aparece sob **alta contenção** — quanto mais threads disputam um slot, mais o lock de 3 estados e o acquire sem alocação pesam, e o Triton abre vantagem em throughput, cauda de latência e taxa de falha.

> **Resumo:** em baixa concorrência o Triton empata com um pool enxuto (ambos são dominados pelo recurso, não pelo pool). A vantagem dele é a **cauda sob saturação** e o **comportamento previsível sob churn sustentado**.

Para reproduzir: `samples/06-benchmark-pool-latency` mede a latência de acquire/release da primitiva, e `samples/05-benchmark-sqlite` roda o pool por trás de um recurso SQLite real. O soak ponta-a-ponta troca o pool por trás de um serviço HTTP e o dirige com um gerador de carga ([k6](https://k6.io)).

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

## Contribuindo

Veja [CONTRIBUTING.md](./docs/CONTRIBUTING.md) com diretrizes sobre adapters, testes, atualização do playbook e fluxo de pull request.

---

## Documentação

A referência completa está no [Playbook](./docs/playbook_pt-br/README.md) — um guia modular cobrindo conceitos, adapters, operação e receitas.

| Seção | Conteúdo |
|-------|----------|
| [Visão geral](./docs/playbook_pt-br/01-visao-geral/README.md) | O que é o Triton, arquitetura em camadas, quando usar |
| [Conceitos core](./docs/playbook_pt-br/02-conceitos-core/README.md) | Lease semantics, slot state machine, adapter contract, opções |
| [Adapters](./docs/playbook_pt-br/03-adapters/README.md) | FireDAC, THTTPClient, TIdSMTP, criando seu adapter |
| [Operação e runtime](./docs/playbook_pt-br/04-operacao-e-runtime/README.md) | Observabilidade, métricas, backpressure, leak detection, housekeeper |
| [Receitas](./docs/playbook_pt-br/05-receitas/README.md) | Padrões prontos para cenários comuns |

---

## A Família Olímpica

> *Poseidon comanda os mares — poder bruto, a engine assíncrona sob as ondas.*
> *Triton, seu filho, guarda as profundezas — retém as conexões que não podem se perder.*
> *Hermes percorre todos os reinos — carrega mensagens, mais rápido que qualquer onda.*
> *Hefesto forja nas profundezas — invisível, incansável, transformando matéria bruta em obra acabada.*
> *Apollo é o deus da luz e da verdade — traz tudo à luz.*

| Projeto | Mito | Papel |
|---------|------|-------|
| [**Poseidon**](https://github.com/herlondf/poseidon) | Deus dos mares | Framework HTTP assíncrono nativo + engine de I/O — IOCP/RIO, io_uring/epoll |
| **Triton** (esta) | Filho de Poseidon, guardião das profundezas | Pool de recursos genérico — conexões, clientes, SMTP |
| [**Hermes**](https://github.com/herlondf/hermes) | Mensageiro dos deuses, guia entre os reinos | Cliente Redis — chave-valor, pub/sub, mensageria |
| [**Hefesto**](https://github.com/herlondf/hefesto) | Forjador dos deuses, trabalha nas sombras | Jobs em background — filas, workers, retry, agendamento |
| [**Apollo**](https://github.com/herlondf/apollo) | Deus da luz e da verdade, traz as coisas à luz | Logging estruturado — sinks assíncronos, OTLP, Seq, Loki, Datadog |

---

## Licença

MIT

---

> 🇺🇸 Read this document in English: [README_en.md](./README_en.md)
