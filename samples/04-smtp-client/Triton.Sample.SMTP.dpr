program Triton.Sample.SMTP;

// Sample 04 — TIdSMTP Pool (Indy)
// Demonstrates that Triton pools any resource — here an authenticated SMTP session.
//
// Why pool SMTP connections?
//   Opening a session costs: TCP connect + TLS handshake + EHLO + AUTH LOGIN.
//   Pooling means each email pays only DATA + RCPT TO — the expensive preamble
//   is paid once per slot and reused across sends.
//
// Requires:
//   • Delphi with IndyProtocols installed (ships with Delphi)
//   • OpenSSL DLLs (libssl / libcrypto) on the system PATH or beside the exe
//     when UseSSL or UseSTARTTLS is True.
//
// Adjust the Settings block before running.

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.TypInfo,
  IdSMTP,
  IdMessage,
  IdEmailAddress,
  Triton.Core,
  Triton.Core.Options,
  Triton.Core.Types,
  Triton.Core.Interfaces,
  Triton.Adapter.SMTP;

procedure Sep(const ATitle: string);
begin
  WriteLn;
  WriteLn('=== ', ATitle, ' ===');
end;

// Builds a minimal TIdMessage ready to send.
// Caller is responsible for freeing the returned object.
function BuildMessage(const AFrom, ATo, ASubject, ABody: string): TIdMessage;
begin
  Result := TIdMessage.Create(nil);
  Result.From.Address   := AFrom;
  Result.Recipients.EMailAddresses := ATo;
  Result.Subject        := ASubject;
  Result.Body.Text      := ABody;
end;

var
  LPool    : ITriton<TIdSMTP>;
  LOptions : TTritonOptions;
  LSettings: TTritonSMTPSettings;
  LLease   : ITritonLease<TIdSMTP>;
  LMsg     : TIdMessage;
  LSnap    : TTritonMetricsSnapshot;
begin
  ReportMemoryLeaksOnShutdown := True;

  // -----------------------------------------------------------------------
  // 1. Adapter settings — one TIdSMTP per pool slot
  // -----------------------------------------------------------------------
  Sep('Adapter settings');

  LSettings := DefaultSMTPSettings;

  LSettings.Host             := '127.0.0.1';  // SMTP server host / IP
  LSettings.Port             := 25;            // 25=plain, 465=SSL, 587=STARTTLS
  LSettings.UserName         := '';            // empty → no authentication
  LSettings.Password         := '';
  LSettings.AuthType         := satNone;       // satNone / satLogin / satPlain
  LSettings.UseSSL           := False;         // True for port 465 (implicit TLS)
  LSettings.UseSTARTTLS      := False;         // True for port 587 (upgrade plain)
  LSettings.ConnectTimeoutMs := 5000;          // TCP connect timeout
  LSettings.DefaultFrom      := 'noreply@example.com';

  WriteLn(Format('SMTP target: %s:%d', [LSettings.Host, LSettings.Port]));

  // -----------------------------------------------------------------------
  // 2. Pool options
  // -----------------------------------------------------------------------
  Sep('Pool options');

  LOptions := DefaultTritonOptions;

  LOptions.MinSize              := 1;      // keep 1 authenticated session warm
  LOptions.MaxSize              := 5;      // never exceed 5 concurrent sessions
  LOptions.AcquireTimeoutMs     := 5000;   // wait up to 5 s for a free slot
  LOptions.IdleTimeoutMs        := 120000; // evict sessions idle for > 2 min
  LOptions.MaxLifetimeMs        := 1800000;// recycle after 30 min (server-side timeout avoidance)
  LOptions.ExpirationJitterMs   := 20000;  // spread recycle ±20 s
  LOptions.MaxPendingWaiters    := 10;     // circuit breaker for burst traffic
  LOptions.ValidateOnAcquire    := True;   // send NOOP before handing session to caller
  LOptions.ResetOnRelease       := False;  // SMTP has no caller-scoped state to reset
  LOptions.IdleReusePolicy      := irpLIFO;  // prefer warm sessions
  LOptions.HousekeeperIntervalMs := 60000; // run eviction every 60 s
  LOptions.LeakDetectionThresholdMs := 30000; // warn if session held > 30 s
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
  //    WarmUp opens MinSize sessions (TCP + AUTH) upfront so the first
  //    send does not pay that cost at request time.
  // -----------------------------------------------------------------------
  Sep('Create + WarmUp');

  try
    LPool := TTriton<TIdSMTP>.New(
      TTritonSMTPAdapter.Create(LSettings),
      LOptions
    );

    LPool.WarmUp(LOptions.MinSize);
    WriteLn(Format('Pool ready. Idle=%d', [LPool.Snapshot.IdleCount]));
  except
    on E: Exception do
    begin
      WriteLn(Format('Could not connect to SMTP server: %s', [E.Message]));
      WriteLn('Tip: start a local SMTP server (e.g. Mailpit, MailHog, smtp4dev).');
      WriteLn;
      WriteLn('Done. Press Enter.');
      ReadLn;
      Exit;
    end;
  end;

  // -----------------------------------------------------------------------
  // 4. Acquire → send → release
  //    Always Discard on error — a broken session must not go back to the pool.
  // -----------------------------------------------------------------------
  Sep('Acquire / Send / Release');

  LLease := LPool.Acquire;
  LMsg   := BuildMessage(
    LSettings.DefaultFrom,
    'recipient@example.com',
    'Hello from Triton',
    'This message was sent through a pooled TIdSMTP session.'
  );
  try
    LLease.Instance.Send(LMsg);
    WriteLn('Message sent successfully.');
    LLease.Release; // session goes back to the idle queue
  except
    on E: Exception do
    begin
      WriteLn(Format('Send failed: %s — discarding session.', [E.Message]));
      LLease.Discard; // broken session — pool will open a new one next time
      raise;
    end;
  end;
  LMsg.Free;
  LLease := nil;

  // -----------------------------------------------------------------------
  // 5. TryAcquire — non-blocking path
  // -----------------------------------------------------------------------
  Sep('TryAcquire (non-blocking)');

  if LPool.TryAcquire(500, LLease) then
  begin
    WriteLn('Got SMTP session within 500 ms.');
    LLease.Release;
    LLease := nil;
  end
  else
    WriteLn('No session available within 500 ms (pool busy or all evicted).');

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
  WriteLn(Format('  Validation fails  : %d',   [LSnap.ValidationFailureCount]));
  WriteLn(Format('  Discards          : %d',   [LSnap.DiscardCount]));
  WriteLn(Format('  Avg acquire ms    : %.2f', [LSnap.AverageAcquireMs]));
  WriteLn(Format('  P95 acquire ms    : %.2f', [LSnap.P95AcquireMs]));
  WriteLn(Format('  P99 acquire ms    : %.2f', [LSnap.P99AcquireMs]));

  // -----------------------------------------------------------------------
  // 7. Shutdown
  // -----------------------------------------------------------------------
  Sep('Shutdown');

  LPool.Shutdown;
  LPool := nil;
  WriteLn('Pool shut down. All SMTP sessions disconnected.');

  WriteLn;
  WriteLn('Done. Press Enter.');
  ReadLn;
end.
