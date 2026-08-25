unit Triton.Core.AsyncPool.Tests;

interface

uses
  DUnitX.TestFramework;

type
  {$M+}
  [TestFixture]
  TTritonAsyncPoolTests = class
  public
    [Test]
    procedure DrainExpired_RetriesPendingAgainstGlobalPool_BeforeTimeout;
  end;
  {$M-}

implementation

uses
  System.SysUtils,
  Triton.Core,
  Triton.Core.Interfaces,
  Triton.Core.Options,
  Triton.Core.AsyncPool,
  Triton.Tests.Fakes;

procedure TTritonAsyncPoolTests.DrainExpired_RetriesPendingAgainstGlobalPool_BeforeTimeout;
var
  LAdapter: TTritonTestAdapter;
  LOptions: TTritonOptions;
  LPool: ITriton<TTritonTestResource>;
  LAsyncPool: TTritonAsyncPool<TTritonTestResource>;
  LHolder: ITritonLease<TTritonTestResource>;
  LSucceeded: Boolean;
  LFailed: Boolean;
  LServedLease: ITritonLease<TTritonTestResource>;
begin
  // Regression test: a pending AsyncAcquire request used to be served only
  // by a Release() flowing back through the SAME per-core wrapper, or by
  // timing out. A slot returned straight to the global ITriton<T> (bypassing
  // TTritonAsyncPool.Release entirely) was invisible to it except by
  // eventually expiring — even though capacity was free the whole time.
  LAdapter := TTritonTestAdapter.Create([], [], [], []);
  LOptions := DefaultTritonOptions;
  LOptions.MaxSize := 1;
  LPool := TTriton<TTritonTestResource>.New(LAdapter, LOptions);

  // Occupy the only slot directly on the global pool.
  LHolder := LPool.Acquire;

  LAsyncPool := TTritonAsyncPool<TTritonTestResource>.Create(LPool, 2, 5000, 10);
  try
    LSucceeded := False;
    LFailed := False;
    LServedLease := nil;
    Assert.IsFalse(LAsyncPool.AsyncAcquire(0,
      procedure(ALease: ITritonLease<TTritonTestResource>)
      begin
        LSucceeded := True;
        LServedLease := ALease;
      end,
      procedure
      begin
        LFailed := True;
      end),
      'No slot is free anywhere yet — AsyncAcquire must enqueue, not serve immediately.');

    // Release straight on the global pool, NOT via LAsyncPool.Release — the
    // per-core wrapper only finds out about this through DrainExpired.
    LHolder.Release;
    LHolder := nil;

    LAsyncPool.DrainExpired;

    Assert.IsTrue(LSucceeded,
      'DrainExpired should retry pending requests against the global pool ' +
      'on every sweep, not only expire them once the timeout elapses.');
    Assert.IsFalse(LFailed);
    Assert.IsNotNull(LServedLease);
    LServedLease.Release;
  finally
    LAsyncPool.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTritonAsyncPoolTests);

end.
