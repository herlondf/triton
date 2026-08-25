unit Triton.Core.Options;

interface

uses
  Triton.Core.Types;

type
  TTritonLeakDetectedProc = reference to procedure(const AMessage: string);
  TTritonObservationProc = reference to procedure(
    const AObservation: TTritonObservation);

  TTritonOptions = record
    MinSize: Integer;
    MaxSize: Integer;
    AcquireTimeoutMs: Cardinal;
    IdleTimeoutMs: Cardinal;
    MaxLifetimeMs: Cardinal;
    ExpirationJitterMs: Cardinal;
    // Jitter applied to IdleTimeoutMs specifically. Default (High(Cardinal))
    // means "not set" — falls back to ExpirationJitterMs, preserving the
    // historical shared-jitter behavior. Set explicitly when IdleTimeoutMs
    // needs a smaller stagger than MaxLifetimeMs: reusing ExpirationJitterMs
    // for both is a footgun once the jitter magnitude approaches or exceeds
    // IdleTimeoutMs — the eviction window collapses to "anywhere from ~0 to
    // IdleTimeoutMs" instead of a small stagger near the boundary.
    IdleTimeoutJitterMs: Cardinal;
    LeakDetectionThresholdMs: Cardinal;
    KeepAliveIntervalMs: Cardinal;
    HousekeeperIntervalMs: Cardinal;
    IdleReusePolicy: TTritonIdleReusePolicy;
    MaxPendingWaiters: Integer;
    ValidateOnAcquire: Boolean;
    ResetOnRelease: Boolean;
    MetricsEnabled: Boolean;
    OnLeakDetected: TTritonLeakDetectedProc;
    OnObservation: TTritonObservationProc;
  end;

function DefaultTritonOptions: TTritonOptions;

implementation

function DefaultTritonOptions: TTritonOptions;
begin
  Result.MinSize := 0;
  Result.MaxSize := 32;
  Result.AcquireTimeoutMs := 5000;
  Result.IdleTimeoutMs := 30000;
  Result.MaxLifetimeMs := 0;
  Result.ExpirationJitterMs := 0;
  Result.IdleTimeoutJitterMs := High(Cardinal); // sentinel: inherit ExpirationJitterMs
  Result.LeakDetectionThresholdMs := 0;
  Result.KeepAliveIntervalMs := 0;
  Result.HousekeeperIntervalMs := 0;
  Result.IdleReusePolicy := irpLIFO;
  Result.MaxPendingWaiters := 0;
  Result.ValidateOnAcquire := True;
  Result.ResetOnRelease := True;
  Result.MetricsEnabled := True;
  Result.OnLeakDetected := nil;
  Result.OnObservation := nil;
end;

end.
