program Triton.Benchmark.SQLite;

// Sample 05 — Benchmark SQLite
//
// Compares three connection strategies under concurrent load:
//   1. No Pool     — creates/destroys TFDConnection per operation (baseline)
//   2. FireDAC Pool — FireDAC native Pooled=True (the "before")
//   3. Triton      — Triton lifecycle manager with SQLite adapter (the "after")
//
// Zero external dependencies: SQLite runs in-process via FireDAC (ships with Delphi).
// FConnDelayMs simulates TCP connection establishment cost (representative of a real DB).
// Both pool scenarios warm up before the benchmark starts — the delay is paid once.
//
// Run with F9 (or DP-Build-Run) — results print to console.

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.IOUtils,
  FireDAC.Stan.Def,          // registers FireDAC object factories — required in console apps
  FireDAC.Stan.Pool,         // enables connection pooling (Pooled=True)
  FireDAC.Stan.Async,        // async query support
  FireDAC.UI.Intf,           // UI interface stubs for console
  FireDAC.Phys.SQLiteDef,    // SQLite connection definition
  FireDAC.DApt,              // data adapter factory registration
  FireDAC.Comp.Client,
  FireDAC.Phys.SQLite,       // registers SQLite driver — must be in uses
  Triton.Core,
  Triton.Core.Options,
  Triton.Core.Interfaces,
  Triton.Core.Types,
  Benchmark.SQLite.Adapter,
  Benchmark.SQLite.Runner;

const
  THREADS       = 40;   // concurrent callers — stress FDManager's unlimited model vs Triton hard cap
  OPS_THREAD    = 20;   // operations per thread; total = THREADS * OPS_THREAD
  POOL_SIZE     = 5;    // warm connections (MinSize=MaxSize for Triton; Pool_MaximumItems for FireDAC)
  CONN_DELAY_MS = 50;   // simulated TCP connection cost in ms (set to 0 to remove)

// ---------------------------------------------------------------------------

procedure CreateBenchDb(const AFile: string);
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  i: Integer;
begin
  LConn := TFDConnection.Create(nil);
  try
    LConn.Params.DriverID := 'SQLite';
    LConn.Params.Database := AFile;
    LConn.LoginPrompt := False;
    LConn.Connected := True;
    LQuery := TFDQuery.Create(nil);
    try
      LQuery.Connection := LConn;
      LQuery.SQL.Text := 'CREATE TABLE IF NOT EXISTS bench (id INTEGER PRIMARY KEY)';
      LQuery.ExecSQL;
      LConn.StartTransaction;
      for i := 1 to 1000 do
      begin
        LQuery.SQL.Text := Format('INSERT OR IGNORE INTO bench VALUES (%d)', [i]);
        LQuery.ExecSQL;
      end;
      LConn.Commit;
      LQuery.SQL.Text := 'PRAGMA journal_mode=WAL'; // enables concurrent reads
      LQuery.Open;
      LQuery.Close;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

// ---------------------------------------------------------------------------

procedure PrintHeader;
begin
  WriteLn;
  WriteLn('Triton Benchmark — SQLite in-process');
  WriteLn(StringOfChar('-', 70));
  WriteLn(Format('  Simulated connection cost : %dms', [CONN_DELAY_MS]));
  WriteLn(Format('  Concurrent threads        : %d', [THREADS]));
  WriteLn(Format('  Operations / thread       : %d', [OPS_THREAD]));
  WriteLn(Format('  Total operations          : %d', [THREADS * OPS_THREAD]));
  WriteLn(Format('  Pool size                 : %d  (MinSize=MaxSize for Triton; Pool_MaximumItems for FireDAC)', [POOL_SIZE]));
  WriteLn(StringOfChar('-', 70));
  WriteLn;
  Write('Preparing database... ');
end;

procedure PrintTable(const AResults: TArray<TBenchResult>);
const
  W_NAME =  20;
  W_TPUT =  12;
  W_TOT  =   8;
  W_LAT  =   7;
  W_ERR  =   7;
  W_PEAK =   8;
var
  R: TBenchResult;
  LSep, LPeakStr: string;
begin
  LSep := StringOfChar('-', W_NAME + W_TPUT + W_TOT + W_LAT * 3 + W_ERR + W_PEAK + 16);
  WriteLn;
  WriteLn(Format('%-*s  %*s  %*s  %*s  %*s  %*s  %*s  %*s',
    [W_NAME, 'Scenario',
     W_TPUT, 'Throughput',
     W_TOT,  'Total',
     W_LAT,  'P50',
     W_LAT,  'P95',
     W_LAT,  'P99',
     W_ERR,  'Errors',
     W_PEAK, 'PeakConn']));
  WriteLn(LSep);
  for R in AResults do
  begin
    if R.PeakConnections > 0 then
      LPeakStr := IntToStr(R.PeakConnections)
    else
      LPeakStr := '-';
    WriteLn(Format('%-*s  %*d op/s  %*.1f s  %*d ms  %*d ms  %*d ms  %*d  %*s',
      [W_NAME, R.Name,
       W_TPUT - 5, Round(R.OpsPerSec),
       W_TOT  - 2, R.TotalMs / 1000.0,
       W_LAT  - 3, Round(R.P50),
       W_LAT  - 3, Round(R.P95),
       W_LAT  - 3, Round(R.P99),
       W_ERR,      R.Errors,
       W_PEAK,     LPeakStr]));
  end;
  WriteLn(LSep);
  WriteLn;
  WriteLn('PeakConn: peak concurrent connections observed during the run.');
  WriteLn('  FireDAC Pool_MaximumItems=' + IntToStr(POOL_SIZE) + ' limits idle connections only —');
  WriteLn('  active connections are unbounded; PeakConn shows the real total created.');
  WriteLn('  Triton MaxSize=' + IntToStr(POOL_SIZE) + ' is a hard cap (idle + borrowed); excess threads queue.');
end;

procedure PrintTritonSnapshot(const ASnap: TTritonMetricsSnapshot);
begin
  WriteLn;
  WriteLn('Triton Snapshot');
  WriteLn(StringOfChar('-', 36));
  WriteLn(Format('  Created total    : %6d',   [ASnap.CreatedCount]));
  WriteLn(Format('  Peak borrowed    : %6d',   [ASnap.PeakBorrowedCount]));
  WriteLn(Format('  Acquire timeouts : %6d',   [ASnap.AcquireTimeoutCount]));
  WriteLn(Format('  Discards total   : %6d',   [ASnap.DiscardCount]));
  WriteLn(Format('  Avg acquire ms   : %9.2f', [ASnap.AverageAcquireMs]));
  WriteLn(Format('  P95 acquire ms   : %9.2f', [ASnap.P95AcquireMs]));
  WriteLn(Format('  P99 acquire ms   : %9.2f', [ASnap.P99AcquireMs]));
  WriteLn(StringOfChar('-', 36));
  WriteLn;
  WriteLn('Triton ran with ValidateOnAcquire=False and ResetOnRelease=False');
  WriteLn('(maximum throughput mode). Enable both in production for resilience.');
end;

// ---------------------------------------------------------------------------

var
  LDbFile: string;
  LNoPool: TNoPoolScenario;
  LFDPool: TFireDACPoolScenario;
  LTriton: TTritonScenario;
  LResults: TArray<TBenchResult>;
  LTritonSnap: TTritonMetricsSnapshot;
begin
  ReportMemoryLeaksOnShutdown := True;

  PrintHeader;

  LDbFile := TPath.Combine(TPath.GetTempPath, 'pool4d_bench.sqlite');
  try
    CreateBenchDb(LDbFile);
    WriteLn('done.');
    WriteLn;

    SetLength(LResults, 3);

    LNoPool := TNoPoolScenario.Create;
    try
      Write('  [1/3] No Pool (baseline)... ');
      LNoPool.Setup(POOL_SIZE, LDbFile, CONN_DELAY_MS);
      LResults[0] := RunBenchmark(LNoPool, THREADS, OPS_THREAD);
      LNoPool.Teardown;
      WriteLn(Format('done  (%d ms total)', [LResults[0].TotalMs]));
    finally
      LNoPool.Free;
    end;

    LFDPool := TFireDACPoolScenario.Create;
    try
      Write('  [2/3] FireDAC Pool...       ');
      try
        LFDPool.Setup(POOL_SIZE, LDbFile, CONN_DELAY_MS);
        LResults[1] := RunBenchmark(LFDPool, THREADS, OPS_THREAD);
        LFDPool.Teardown;
        WriteLn(Format('done  (%d ms total)', [LResults[1].TotalMs]));
      except
        on E: Exception do
        begin
          LResults[1].Name := 'FireDAC Pool (CRASHED)';
          LResults[1].Errors := -1;
          WriteLn('CRASHED: ' + E.Message);
        end;
      end;
    finally
      LFDPool.Free;
    end;

    LTriton := TTritonScenario.Create;
    try
      Write('  [3/3] Triton...             ');
      LTriton.Setup(POOL_SIZE, LDbFile, CONN_DELAY_MS);
      LResults[2] := RunBenchmark(LTriton, THREADS, OPS_THREAD);
      LTriton.Teardown;
      LTritonSnap := LTriton.LastSnapshot;
      WriteLn(Format('done  (%d ms total)', [LResults[2].TotalMs]));
    finally
      LTriton.Free;
    end;

    PrintTable(LResults);
    PrintTritonSnapshot(LTritonSnap);

  finally
    if TFile.Exists(LDbFile) then TFile.Delete(LDbFile);
    if TFile.Exists(LDbFile + '-wal') then TFile.Delete(LDbFile + '-wal');
    if TFile.Exists(LDbFile + '-shm') then TFile.Delete(LDbFile + '-shm');
  end;

  WriteLn;
  WriteLn('Press Enter to exit.');
  ReadLn;
end.
