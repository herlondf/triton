unit Triton.Consts;

// All user-visible strings for Triton: exception messages and observation details.
// Centralised here so they can be found, reviewed, and localised in one place.

interface

const

  // -------------------------------------------------------------------------
  // Exception messages  (raised to the caller)
  // -------------------------------------------------------------------------

  STritonAcquireTimeout     = 'Acquire timed out for pool [%s].';

  STritonAdapterRequired    = 'Triton: adapter must not be nil.';
  STritonMaxSizeRequired    = 'Triton: MaxSize must be greater than zero.';
  STritonMinSizeNegative    = 'Triton: MinSize must be >= 0.';
  STritonMinSizeExceedsMax  = 'Triton: MinSize must be <= MaxSize.';
  STritonMaxWaitersNegative = 'Triton: MaxPendingWaiters must be >= 0.';

  // -------------------------------------------------------------------------
  // Observation details  (passed to OnObservation / OnLeakDetected callbacks)
  // -------------------------------------------------------------------------

  STritonObsCreateFailure      = 'Failed to create instance in adapter.';
  STritonObsKeepAliveFailure   = 'Keep-alive probe failed on idle slot.';
  STritonObsHousekeeperFmt     = 'Housekeeper error during idle maintenance: %s: %s';
  STritonObsReplenishFailureFmt = 'Replenish error after validation failure: %s: %s';
  STritonObsResetFailure       = 'ResetOnRelease returned False for released instance.';
  STritonObsRecycleFailure     = 'CanRecycle returned False for released instance.';
  STritonObsValidationFailed   = 'ValidateOnAcquire returned False for obtained slot.';
  STritonObsTimeoutNoSlot      = 'Acquire timed out: no slot available.';
  STritonObsTimeoutSemaphore   = 'Acquire timed out waiting for idle semaphore signal.';
  STritonObsTimeoutValidation  = 'Acquire timed out after validation failure.';
  STritonObsWaiterRejected     = 'Acquire rejected: MaxPendingWaiters limit reached.';

  // -------------------------------------------------------------------------
  // Leak detection message format
  // Fields: pool name, held ms, threshold ms, action, slot ptr, instance ptr
  // -------------------------------------------------------------------------

  STritonLeakFmt           = 'Triton leak | pool=%s | heldMs=%d | thresholdMs=%d | action=%s | slot=0x%s | instance=0x%s';
  STritonLeakActionRelease = 'release';
  STritonLeakActionDiscard = 'discard';

  // -------------------------------------------------------------------------
  // Internal tuning constants
  // AcquireSampleStride    — sample 1 in every N acquires for latency metrics
  // MaxAcquireSampleCount  — circular buffer capacity for those samples
  // -------------------------------------------------------------------------

  TritonAcquireSampleStride    = 32;
  TritonMaxAcquireSampleCount  = 2048;

implementation

end.
