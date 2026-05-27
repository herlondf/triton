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
LOptions.OnLeakDetected := procedure(const AObs: TTritonObservation)
begin
  APM.Incident('pool.leak', AObs.Detail);
end;
```

Ambos os callbacks recebem o mesmo `TTritonObservation`. Use `OnLeakDetected` quando
quiser um alerta focado sem filtrar todo o stream de observações.

## Boas práticas

- Defina `LeakDetectionThresholdMs` como 2× o tempo esperado da operação
- Trate `poLeakDetected` como P1 de qualidade — indica código incorreto
- Em produção, envie para APM com stack trace do thread (via seu logger)
