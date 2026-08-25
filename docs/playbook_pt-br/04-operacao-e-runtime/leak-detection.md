# Leak Detection

O pool monitora quanto tempo cada lease está ativo. Quando um lease ultrapassa
`LeakDetectionThresholdMs`, o pool emite `poLeakDetected` via `OnObservation`.

## Configuração

```pascal
LOptions.LeakDetectionThresholdMs := 10000; // avisa se lease durar mais de 10 s
```

## O que a observação contém

```
pool=firedac[127.0.0.1:5432/mydb] | heldMs=15243 | thresholdMs=10000
| action=borrowed | slot=0x00A1B2C3 | instance=0x00D4E5F6
```

## O que o pool faz ao detectar

Apenas emite a observação — **não força liberação**. O lease continua válido.
A decisão de forçar timeout ou não pertence à aplicação.

## O único caso que isso NÃO cobre — e como o pool se protege mesmo assim

`poLeakDetected` (e `OnLeakDetected`) só disparam a partir de `Release`/`Discard`
— eles reportam um lease que ficou preso tempo demais e *depois* foi liberado.
Um caller que nunca chama nenhum dos dois (uma exceção que pula um
`try/finally`, uma variável de interface que simplesmente sai de escopo) larga
a última referência silenciosamente, sem nenhum `Release`/`Discard` pra pendurar
a observação.

Mesmo nesse caso o pool recupera o slot — `TTritonLease<T>._Release` detecta
um slot ainda anexado quando a última referência desaparece e trata isso como
um `Discard` implícito, então o recurso subjacente é destruído e
`poLeakDetected`/`OnLeakDetected` disparam mesmo assim (quando
`LeakDetectionThresholdMs` está configurado), em vez do pool perder
silenciosamente uma unidade de capacidade para sempre. Isso é uma rede de
segurança, não um substituto para chamar `Release`/`Discard` você mesmo — você
ainda não recebe um stack trace apontando pro `Acquire` culpado, só o fato de
que algo assim aconteceu.

## Causas comuns

| Causa | Como identificar |
|-------|-----------------|
| Exceção sem `Discard` no except | Verificar se todo código de uso tem try/except |
| Operação lenta (query pesada) | Ajustar threshold para refletir SLA real |
| Thread travada esperando I/O | Verificar deadlocks ou timeouts de banco/HTTP |
| Threshold muito baixo | Calibrar threshold para o tempo esperado da operação |

## Callback OnLeakDetected

Um segundo callback dedicado dispara a cada leak detectado — separado de `OnObservation`:

```pascal
LOptions.OnLeakDetected := procedure(const AMessage: string)
begin
  APM.Incident('pool.leak', AMessage);
end;
```

`OnObservation` recebe o `TTritonObservation` estruturado completo (kind, nome
do pool, detail) para todo tipo de evento; `OnLeakDetected` recebe só a string
da mensagem formatada, e apenas para `poLeakDetected`. Use `OnLeakDetected`
quando quiser um alerta focado sem filtrar todo o stream de observações.

## Boas práticas

- Defina `LeakDetectionThresholdMs` como 2× o tempo esperado da operação
- Trate `poLeakDetected` como P1 de qualidade — indica código incorreto
- Em produção, envie para APM com stack trace do thread (via seu logger)
