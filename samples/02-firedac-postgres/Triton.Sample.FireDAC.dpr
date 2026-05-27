program Triton.Sample.FireDAC;

// Sample 02 — FireDAC / PostgreSQL
// Shows TTritonFireDACAdapter with a real PostgreSQL connection pool.
// Requires: Delphi with FireDAC + a reachable PostgreSQL instance.
//
// Adjust the Settings block below before running.

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.TypInfo,
  System.Variants,
  FireDAC.Comp.Client,
  FireDAC.Phys.PG,        // registers the PostgreSQL driver — must be in uses
  Triton.Core,
  Triton.Core.Options,
  Triton.Core.Types,
  Triton.Core.Interfaces,
  Triton.Adapter.FireDAC;

procedure Sep(const ATitle: string);
begin
  WriteLn;
  WriteLn('=== ', ATitle, ' ===');
end;

var
  LPool    : ITriton<TFDConnection>;
  LOptions : TTritonOptions;
  LSettings: TTritonFireDACConnectionSettings;
  LLease   : ITritonLease<TFDConnection>;
  LSnap    : TTritonMetricsSnapshot;
  LResult  : Variant;
begin
  ReportMemoryLeaksOnShutdown := True;

  // -----------------------------------------------------------------------
  // 1. Adapter settings — one TFDConnection per pool slot
  // -----------------------------------------------------------------------
  Sep('Adapter settings');

  LSettings.DriverID          := 'PG';           // FireDAC driver id: PG / MSSQL / MySQL / Ora
  LSettings.Host              := '127.0.0.1';    // database server host or IP
  LSettings.Port              := 5432;            // standard PostgreSQL port
  LSettings.DatabaseName      := 'postgres';      // target database
  LSettings.UserName          := 'postgres';      // login user
  LSettings.Password          := 'postgres';      // login password
  LSettings.VendorLibPath     := '';              // path to libpq.dll; '' = resolve via system PATH
  LSettings.ConnectTimeoutSec := 5;              // TCP connect timeout in seconds

  WriteLn(Format('Connecting to %s:%d/%s',
    [LSettings.Host, LSettings.Port, LSettings.DatabaseName]));

  // -----------------------------------------------------------------------
  // 2. Pool options
  // -----------------------------------------------------------------------
  Sep('Pool options');

  LOptions := DefaultTritonOptions;

  LOptions.MinSize              := 3;      // keep at least 3 live connections at all times
  LOptions.MaxSize              := 10;     // hard cap — never open more than 10 connections
  LOptions.AcquireTimeoutMs     := 5000;   // wait up to 5 s for a free slot
  LOptions.IdleTimeoutMs        := 60000;  // close connections idle for more than 60 s
  LOptions.MaxLifetimeMs        := 1800000;// recycle connections older than 30 min
  LOptions.ExpirationJitterMs   := 10000;  // spread recycle by up to 10 s (avoids connection storm)
  LOptions.MaxPendingWaiters    := 50;     // return fast error when > 50 threads are waiting
  LOptions.ValidateOnAcquire    := True;   // run SELECT 1 before every hand-off (detects dead conns)
  LOptions.ResetOnRelease       := True;   // ROLLBACK any open transaction on return
  LOptions.IdleReusePolicy      := irpLIFO;  // prefer recently-used connections (better cache hit rate)
  LOptions.HousekeeperIntervalMs := 30000; // run idle eviction + keep-alive every 30 s
  LOptions.LeakDetectionThresholdMs := 10000; // warn if a connection is held more than 10 s
  LOptions.MetricsEnabled       := True;

  LOptions.OnObservation := procedure(const AObs: TTritonObservation)
  begin
    // Forward to your structured logger or APM agent.
    WriteLn(Format('  [obs] %s | %-26s | %s', [
      AObs.PoolName,
      GetEnumName(TypeInfo(TTritonObservationKind), Ord(AObs.Kind)),
      AObs.Detail
    ]));
  end;

  // -----------------------------------------------------------------------
  // 3. Create pool and warm up
  // -----------------------------------------------------------------------
  Sep('Create + WarmUp');

  LPool := TTriton<TFDConnection>.New(
    TTritonFireDACAdapter.Create(LSettings),
    LOptions
  );

  // WarmUp opens MinSize connections upfront so the first requests
  // do not pay the TCP + authentication cost.
  LPool.WarmUp(LOptions.MinSize);
  WriteLn(Format('Pool ready. Idle=%d', [LPool.Snapshot.IdleCount]));

  // -----------------------------------------------------------------------
  // 4. Acquire → query → release
  // -----------------------------------------------------------------------
  Sep('Acquire / Query / Release');

  LLease := LPool.Acquire;
  try
    WriteLn('Connection acquired.');

    // Use LLease.Instance as a plain TFDConnection.
    LResult := LLease.Instance.ExecSQLScalar('SELECT NOW()');
    WriteLn(Format('Server time: %s', [VarToStr(LResult)]));

    LLease.Release; // ResetOnRelease (ROLLBACK) + CanRecycle → back to idle queue
  except
    // If an exception escapes the use block, Discard to avoid recycling a dirty conn.
    LLease.Discard;
    raise;
  end;
  LLease := nil;

  // -----------------------------------------------------------------------
  // 5. TryAcquire — non-blocking path for latency-sensitive callers
  // -----------------------------------------------------------------------
  Sep('TryAcquire (non-blocking)');

  if LPool.TryAcquire(500, LLease) then
  begin
    WriteLn('Got connection within 500 ms.');
    LLease.Release;
    LLease := nil;
  end
  else
    WriteLn('No connection available within 500 ms (pool busy or down).');

  // -----------------------------------------------------------------------
  // 6. Snapshot
  // -----------------------------------------------------------------------
  Sep('Snapshot');

  LSnap := LPool.Snapshot;
  WriteLn(Format('  Idle              : %d',   [LSnap.IdleCount]));
  WriteLn(Format('  Borrowed          : %d',   [LSnap.BorrowedCount]));
  WriteLn(Format('  Created (total)   : %d',   [LSnap.CreatedCount]));
  WriteLn(Format('  Peak borrowed     : %d',   [LSnap.PeakBorrowedCount]));
  WriteLn(Format('  Acquire successes : %d',   [LSnap.AcquireSuccessCount]));
  WriteLn(Format('  Acquire timeouts  : %d',   [LSnap.AcquireTimeoutCount]));
  WriteLn(Format('  Acquire rejected  : %d',   [LSnap.AcquireRejectedCount]));
  WriteLn(Format('  Discards          : %d',   [LSnap.DiscardCount]));
  WriteLn(Format('  Validation fails  : %d',   [LSnap.ValidationFailureCount]));
  WriteLn(Format('  Avg acquire ms    : %.2f', [LSnap.AverageAcquireMs]));
  WriteLn(Format('  P95 acquire ms    : %.2f', [LSnap.P95AcquireMs]));
  WriteLn(Format('  P99 acquire ms    : %.2f', [LSnap.P99AcquireMs]));

  // -----------------------------------------------------------------------
  // 7. Shutdown
  // -----------------------------------------------------------------------
  Sep('Shutdown');

  LPool.Shutdown;
  LPool := nil;
  WriteLn('Pool shut down. All connections closed.');

  WriteLn;
  WriteLn('Done. Press Enter.');
  ReadLn;
end.
