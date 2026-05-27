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
