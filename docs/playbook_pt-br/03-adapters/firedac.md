# Adapter FireDAC

Unidade: `Triton.Adapter.FireDAC`  
Recurso poolado: `TFDConnection`  
Dependência: FireDAC (incluso no Delphi)

## Configuração

```pascal
uses
  FireDAC.Phys.PG,  // registra o driver — obrigatório no uses da aplicação
  Triton.Adapter.FireDAC;

var
  LSettings: TTritonFireDACConnectionSettings;
begin
  LSettings.DriverID          := 'PG';        // PG / MSSQL / MySQL / Ora / SQLite
  LSettings.Host              := '127.0.0.1';
  LSettings.Port              := 5432;
  LSettings.DatabaseName      := 'mydb';
  LSettings.UserName          := 'app';
  LSettings.Password          := 'secret';
  LSettings.VendorLibPath     := '';           // '' = busca via PATH do sistema
  LSettings.ConnectTimeoutSec := 5;
end;
```

## Observação sobre o driver

O `TTritonFireDACAdapter` não gerencia `TFDPhysPgDriverLink` nem similar.
O registro do driver é responsabilidade da aplicação: basta adicionar a unit
correspondente ao `uses` do programa principal.

| Banco | Unit para o uses |
|-------|-----------------|
| PostgreSQL | `FireDAC.Phys.PG` |
| SQL Server | `FireDAC.Phys.MSSQL` |
| MySQL/MariaDB | `FireDAC.Phys.MySQL` |
| Oracle | `FireDAC.Phys.Oracle` |
| SQLite | `FireDAC.Phys.SQLite` |

## ValidateOnAcquire

Executa `SELECT 1` antes de entregar a conexão. Detecta conexões mortas
(timeout do servidor, restart do banco). Habilite com `LOptions.ValidateOnAcquire := True`.

## ResetOnRelease

Executa `ROLLBACK` em qualquer transação aberta antes de devolver ao pool.
Habilite com `LOptions.ResetOnRelease := True`.
