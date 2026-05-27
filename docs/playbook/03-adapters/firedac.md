# FireDAC Adapter

Unit: `Triton.Adapter.FireDAC`  
Pooled resource: `TFDConnection`  
Dependency: FireDAC (bundled with Delphi)

## Configuration

```pascal
uses
  FireDAC.Phys.PG,  // registers the driver — required in the application uses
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
  LSettings.VendorLibPath     := '';           // '' = resolve via system PATH
  LSettings.ConnectTimeoutSec := 5;
end;
```

## Driver registration note

`TTritonFireDACAdapter` does not manage `TFDPhysPgDriverLink` or similar.
Driver registration is the application's responsibility: just add the
corresponding unit to the main program's `uses`.

| Database | Unit to add |
|----------|------------|
| PostgreSQL | `FireDAC.Phys.PG` |
| SQL Server | `FireDAC.Phys.MSSQL` |
| MySQL/MariaDB | `FireDAC.Phys.MySQL` |
| Oracle | `FireDAC.Phys.Oracle` |
| SQLite | `FireDAC.Phys.SQLite` |

## ValidateOnAcquire

Runs `SELECT 1` before handing the connection to the caller. Detects dead
connections (server timeout, database restart). Enable with `LOptions.ValidateOnAcquire := True`.

## ResetOnRelease

Executes `ROLLBACK` on any open transaction before returning to the pool.
Enable with `LOptions.ResetOnRelease := True`.
