unit Triton.Core.Types;

interface

type
  TTritonSlotState = (
    psIdle,
    psReserved,
    psBorrowed,
    psEvicting,
    psDisposed
  );

  TTritonIdleReusePolicy = (
    irpFIFO,
    irpLIFO
  );

  TTritonObservationKind = (
    poAcquireTimeout,
    poAcquireRejected,
    poCreateFailure,
    poValidationFailure,
    poResetFailure,
    poRecycleFailure,
    poKeepAliveFailure,
    poLeakDetected,
    poHousekeeperFailure
  );

  TTritonObservation = record
    Kind: TTritonObservationKind;
    PoolName: string;
    Detail: string;
  end;

  TTritonMetricsSnapshot = record
    CreatedCount: Int64;
    BorrowedCount: Int64;
    IdleCount: Int64;
    WaitingCount: Int64;
    PeakCreatedCount: Int64;
    PeakBorrowedCount: Int64;
    PeakWaitingCount: Int64;
    AcquireSuccessCount: Int64;
    AcquireTimeoutCount: Int64;
    AcquireRejectedCount: Int64;
    CreateFailureCount: Int64;
    LeakDetectedCount: Int64;
    KeepAliveSuccessCount: Int64;
    KeepAliveFailureCount: Int64;
    DiscardCount: Int64;
    DiscardByCallerCount: Int64;
    DiscardByShutdownCount: Int64;
    DiscardByLifetimeCount: Int64;
    DiscardByValidationCount: Int64;
    DiscardByResetFailureCount: Int64;
    DiscardByRecycleFailureCount: Int64;
    DiscardByKeepAliveFailureCount: Int64;
    ValidationFailureCount: Int64;
    ResetFailureCount: Int64;
    AverageAcquireMs: Double;
    P95AcquireMs: Double;
    P99AcquireMs: Double;
  end;

implementation

end.
