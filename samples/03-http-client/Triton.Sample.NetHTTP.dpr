program Triton.Sample.NetHTTP;

// Sample 03 — THTTPClient Pool
// Shows that Triton is a generic resource pool, not a DB-only connection pool.
// Pools Delphi's built-in THTTPClient (System.Net.HttpClient) — zero extra deps.
//
// Key insight: THTTPClient reuse avoids TCP + TLS handshake overhead on every
// request. The pool ensures each client is used by one thread at a time and
// that caller-scoped state (headers, cookies) is cleared on release.
//
// Adjust BaseURL before running. Any HTTP/HTTPS endpoint works.

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.TypInfo,
  System.Threading,
  System.Net.HttpClient,
  Triton.Core,
  Triton.Core.Options,
  Triton.Core.Types,
  Triton.Core.Interfaces,
  Triton.Adapter.NetHTTP;

const
  // Replace with any reachable HTTP endpoint.
  // httpbin.org/get echoes the request back as JSON — handy for inspection.
  BaseURL = 'https://httpbin.org/get';

procedure Sep(const ATitle: string);
begin
  WriteLn;
  WriteLn('=== ', ATitle, ' ===');
end;

var
  LPool    : ITriton<THTTPClient>;
  LOptions : TTritonOptions;
  LSettings: TTritonNetHTTPSettings;
  LLease   : ITritonLease<THTTPClient>;
  LResp    : IHTTPResponse;
  LSnap    : TTritonMetricsSnapshot;
begin
  ReportMemoryLeaksOnShutdown := True;

  // -----------------------------------------------------------------------
  // 1. Adapter settings — applied to every THTTPClient in the pool
  // -----------------------------------------------------------------------
  Sep('Adapter settings');

  LSettings := DefaultNetHTTPSettings;

  LSettings.ConnectTimeoutMs          := 5000;   // TCP connect timeout
  LSettings.ResponseTimeoutMs         := 15000;  // response read timeout
  LSettings.UserAgent                 := 'MyService/2.0 Triton';
  LSettings.AcceptEncoding            := 'gzip, deflate';
  LSettings.MaxRedirects              := 3;

  WriteLn('HTTP settings configured.');

  // -----------------------------------------------------------------------
  // 2. Pool options
  // -----------------------------------------------------------------------
  Sep('Pool options');

  LOptions := DefaultTritonOptions;

  LOptions.MinSize              := 2;      // keep 2 warm clients at all times
  LOptions.MaxSize              := 8;      // never exceed 8 concurrent clients
  LOptions.AcquireTimeoutMs     := 3000;   // wait up to 3 s for a free slot
  LOptions.IdleTimeoutMs        := 120000; // evict after 2 min of inactivity
  LOptions.MaxLifetimeMs        := 600000; // recycle client after 10 min (avoids stale sockets)
  LOptions.ExpirationJitterMs   := 15000;  // spread recycle ±15 s
  LOptions.MaxPendingWaiters    := 20;     // circuit breaker: reject when > 20 threads waiting
  LOptions.ValidateOnAcquire    := False;  // Assigned() check only — no HEAD round-trip
  LOptions.ResetOnRelease       := True;   // clear cookies + custom headers on return
  LOptions.IdleReusePolicy      := irpLIFO;  // prefer recently-used clients (warm OS sockets)
  LOptions.HousekeeperIntervalMs := 60000; // run idle eviction every 60 s
  LOptions.LeakDetectionThresholdMs := 8000; // warn if a client is held more than 8 s
  LOptions.MetricsEnabled       := True;

  LOptions.OnObservation := procedure(const AObs: TTritonObservation)
  begin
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

  LPool := TTriton<THTTPClient>.New(
    TTritonNetHTTPAdapter.Create(LSettings),
    LOptions
  );

  // Pre-creates MinSize clients so first callers don't pay the init cost.
  LPool.WarmUp(LOptions.MinSize);
  WriteLn(Format('Pool ready. Idle=%d', [LPool.Snapshot.IdleCount]));

  // -----------------------------------------------------------------------
  // 4. Acquire → GET → Release
  //    Always use try/except: on error call Discard, not Release.
  // -----------------------------------------------------------------------
  Sep('Acquire / GET / Release');

  LLease := LPool.Acquire;
  try
    WriteLn(Format('Client acquired (ptr=0x%p).', [Pointer(LLease.Instance)]));

    LResp := LLease.Instance.Get(BaseURL);
    WriteLn(Format('GET %s → HTTP %d', [BaseURL, LResp.StatusCode]));
    WriteLn(Format('Content-Length: %d bytes', [Length(LResp.ContentAsString)]));

    LLease.Release; // ResetOnRelease → clear cookies/headers → back to idle queue
  except
    on E: Exception do
    begin
      WriteLn(Format('Request failed: %s — discarding client.', [E.Message]));
      LLease.Discard; // bypasses recycle; pool will create a fresh client next time
      raise;
    end;
  end;
  LLease := nil;

  // -----------------------------------------------------------------------
  // 5. Parallel requests — shows why pooling matters
  //    Each TTask acquires its own client; they run concurrently without
  //    sharing state. The pool serializes access when all slots are busy.
  // -----------------------------------------------------------------------
  Sep('Parallel requests (4 concurrent)');

  TParallel.For(1, 4,
    procedure(AIndex: Integer)
    var
      LParallelLease: ITritonLease<THTTPClient>;
      LParallelResp : IHTTPResponse;
    begin
      LParallelLease := LPool.Acquire;
      try
        LParallelResp := LParallelLease.Instance.Get(BaseURL);
        WriteLn(Format('  Task %d → HTTP %d', [AIndex, LParallelResp.StatusCode]));
        LParallelLease.Release;
      except
        on E: Exception do
        begin
          WriteLn(Format('  Task %d → error: %s', [AIndex, E.Message]));
          LParallelLease.Discard;
        end;
      end;
      LParallelLease := nil;
    end
  );

  // -----------------------------------------------------------------------
  // 6. TryAcquire — non-blocking path for latency-sensitive callers
  // -----------------------------------------------------------------------
  Sep('TryAcquire (non-blocking)');

  if LPool.TryAcquire(500, LLease) then
  begin
    WriteLn('Got client within 500 ms.');
    LLease.Release;
    LLease := nil;
  end
  else
    WriteLn('No client available within 500 ms.');

  // -----------------------------------------------------------------------
  // 7. Snapshot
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
  // 8. Shutdown
  // -----------------------------------------------------------------------
  Sep('Shutdown');

  LPool.Shutdown;
  LPool := nil;
  WriteLn('Pool shut down. All HTTP clients freed.');

  WriteLn;
  WriteLn('Done. Press Enter.');
  ReadLn;
end.
