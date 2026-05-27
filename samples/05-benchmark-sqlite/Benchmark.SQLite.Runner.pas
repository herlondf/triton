unit Benchmark.SQLite.Runner;

// Benchmark engine and three scenarios:
//   TNoPoolScenario       — creates/destroys TFDConnection per operation (baseline)
//   TFireDACPoolScenario  — FireDAC native pooling (TFDConnection Pooled=True)
//   TTritonScenario       — Triton lifecycle manager with TTritonSQLiteAdapter
//
// RunBenchmark launches AThreads concurrent tasks, synchronises their start,
// collects per-operation latency and returns throughput + percentiles.

interface

uses
  System.SysUtils,
  FireDAC.Comp.Client,
  Triton.Core.Interfaces,
  Triton.Core.Types;

type
  TBenchResult = record
    Name: string;
    TotalMs: Int64;
    OpsPerSec: Double;
    P50, P95, P99: Double;
    Errors: Integer;
    PeakConnections: Integer; // FireDAC only; 0 for other scenarios
  end;

  IBenchScenario = interface
    ['{3FA2B1C0-D4E5-4F60-A7B8-C9D0E1F23456}']
    function  Name: string;
    procedure Setup(APoolSize: Integer; const ADbFile: string; AConnDelayMs: Integer);
    procedure RunOperation;
    procedure Teardown;
  end;

  // Non-reference-counted base — lifetime managed by explicit Free in the caller.
  TBenchBase = class(TObject, IInterface)
  protected
    function QueryInterface(const IID: TGUID; out Obj): HResult; stdcall;
    function _AddRef: Integer; stdcall;
    function _Release: Integer; stdcall;
  end;

  TNoPoolScenario = class(TBenchBase, IBenchScenario)
  private
    FDbFile: string;
    FConnDelayMs: Integer;
  public
    function  Name: string;
    procedure Setup(APoolSize: Integer; const ADbFile: string; AConnDelayMs: Integer);
    procedure RunOperation;
    procedure Teardown;
  end;

  TFireDACPoolScenario = class(TBenchBase, IBenchScenario)
  private
    FConnName: string;
    FPoolSize: Integer;
    FActiveBorrowed: Integer;  // atomic counter — concurrent borrows in flight
    FPeakConnections: Integer; // highest value observed in FActiveBorrowed
  public
    function  PeakConnections: Integer;
    function  Name: string;
    procedure Setup(APoolSize: Integer; const ADbFile: string; AConnDelayMs: Integer);
    procedure RunOperation;
    procedure Teardown;
  end;

  TTritonScenario = class(TBenchBase, IBenchScenario)
  private
    FPool: ITriton<TFDConnection>;
    FSnapshot: TTritonMetricsSnapshot;
  public
    function  Name: string;
    procedure Setup(APoolSize: Integer; const ADbFile: string; AConnDelayMs: Integer);
    procedure RunOperation;
    procedure Teardown;
    function  LastSnapshot: TTritonMetricsSnapshot;
  end;

function RunBenchmark(AScenario: IBenchScenario;
  AThreads, AOpsPerThread: Integer): TBenchResult;

implementation

uses
  System.Classes,
  System.Threading,
  System.SyncObjs,
  System.Diagnostics,
  System.Generics.Collections,
  Triton.Core,
  Triton.Core.Options,
  Benchmark.SQLite.Adapter;

{ TBenchBase }

function TBenchBase.QueryInterface(const IID: TGUID; out Obj): HResult;
begin
  if GetInterface(IID, Obj) then Result := S_OK
  else Result := E_NOINTERFACE;
end;

function TBenchBase._AddRef: Integer;
begin
  Result := -1; // unmanaged — caller owns the lifetime
end;

function TBenchBase._Release: Integer;
begin
  Result := -1; // unmanaged — does NOT free on Release
end;

{ RunBenchmark }

function RunBenchmark(AScenario: IBenchScenario;
  AThreads, AOpsPerThread: Integer): TBenchResult;
var
  LLatencies: TArray<Int64>;
  LErrors: Integer;
  LTasks: TArray<ITask>;
  LStartGate: TEvent;
  LTotalWatch: TStopwatch;
  i, LTotal: Integer;
begin
  LTotal := AThreads * AOpsPerThread;
  SetLength(LLatencies, LTotal);
  LErrors := 0;
  SetLength(LTasks, AThreads);

  LStartGate := TEvent.Create(nil, True, False, ''); // manual reset, initially closed
  try
    for i := 0 to AThreads - 1 do
    begin
      var LIdx := i; // captured by the closure per iteration (Delphi 10.3+)
      LTasks[i] := TTask.Create(procedure
        var
          j: Integer;
          LWatch: TStopwatch;
        begin
          LStartGate.WaitFor(INFINITE); // all threads start together
          for j := 0 to AOpsPerThread - 1 do
          begin
            LWatch := TStopwatch.StartNew;
            try
              AScenario.RunOperation;
            except
              TInterlocked.Increment(LErrors);
            end;
            LWatch.Stop;
            LLatencies[LIdx * AOpsPerThread + j] := LWatch.ElapsedMilliseconds;
          end;
        end);
      LTasks[i].Start;
    end;

    LTotalWatch := TStopwatch.StartNew;
    LStartGate.SetEvent; // release all threads simultaneously
    TTask.WaitForAll(LTasks);
    LTotalWatch.Stop;
  finally
    LStartGate.Free;
  end;

  TArray.Sort<Int64>(LLatencies);

  Result.Name := AScenario.Name;
  Result.TotalMs := LTotalWatch.ElapsedMilliseconds;
  if LTotalWatch.ElapsedMilliseconds > 0 then
    Result.OpsPerSec := LTotal / (LTotalWatch.ElapsedMilliseconds / 1000.0)
  else
    Result.OpsPerSec := 0;
  Result.P50 := LLatencies[Round(0.50 * (LTotal - 1))];
  Result.P95 := LLatencies[Round(0.95 * (LTotal - 1))];
  Result.P99 := LLatencies[Round(0.99 * (LTotal - 1))];
  Result.Errors := LErrors;
  if (AScenario as TObject) is TFireDACPoolScenario then
    Result.PeakConnections := ((AScenario as TObject) as TFireDACPoolScenario).PeakConnections
  else
    Result.PeakConnections := 0;
end;

{ TNoPoolScenario }

function TNoPoolScenario.Name: string;
begin
  Result := 'No Pool (baseline)';
end;

procedure TNoPoolScenario.Setup(APoolSize: Integer; const ADbFile: string;
  AConnDelayMs: Integer);
begin
  FDbFile := ADbFile;
  FConnDelayMs := AConnDelayMs;
end;

procedure TNoPoolScenario.RunOperation;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
begin
  Sleep(FConnDelayMs); // connection cost paid on every operation
  LConn := TFDConnection.Create(nil);
  try
    LConn.Params.DriverID := 'SQLite';
    LConn.Params.Database := FDbFile;
    LConn.LoginPrompt := False;
    LConn.Connected := True;
    LQuery := TFDQuery.Create(nil);
    try
      LQuery.Connection := LConn;
      LQuery.SQL.Text := 'SELECT count(*) FROM bench';
      LQuery.Open;
      LQuery.Close;
    finally
      LQuery.Free;
    end;
  finally
    LConn.Free;
  end;
end;

procedure TNoPoolScenario.Teardown;
begin
  // nothing to clean up
end;

{ TFireDACPoolScenario }

function TFireDACPoolScenario.Name: string;
begin
  Result := 'FireDAC Pool';
end;

procedure TFireDACPoolScenario.Setup(APoolSize: Integer; const ADbFile: string;
  AConnDelayMs: Integer);
var
  LParams: TStringList;
  i: Integer;
  LConn: TFDConnection;
begin
  FConnName := 'TritonBench';
  FPoolSize := APoolSize;

  // Register a named connection def — required for Pooled=True in FDManager
  LParams := TStringList.Create;
  try
    LParams.Values['Database'] := ADbFile;
    LParams.Values['Pooled'] := 'True';
    LParams.Values['Pool_MaximumItems'] := IntToStr(APoolSize);
    LParams.Values['LoginPrompt'] := 'False';
    FDManager.AddConnectionDef(FConnName, 'SQLite', LParams);
  finally
    LParams.Free;
  end;

  // Warm up: pre-connect and return to fill the pool
  for i := 1 to APoolSize do
  begin
    Sleep(AConnDelayMs);
    LConn := TFDConnection.Create(nil);
    try
      LConn.ConnectionDefName := FConnName;
      LConn.Connected := True;
      LConn.Connected := False; // returns physical connection to pool
    finally
      LConn.Free;
    end;
  end;
end;

function TFireDACPoolScenario.PeakConnections: Integer;
begin
  Result := FPeakConnections;
end;

procedure TFireDACPoolScenario.RunOperation;
var
  LConn: TFDConnection;
  LQuery: TFDQuery;
  LActive, LPeak: Integer;
begin
  LConn := TFDConnection.Create(nil);
  try
    LConn.ConnectionDefName := FConnName;
    LConn.Connected := True; // borrows from FD pool — no upper limit on active connections

    // track peak concurrent connections in flight
    LActive := TInterlocked.Increment(FActiveBorrowed);
    repeat
      LPeak := FPeakConnections;
      if LActive <= LPeak then Break;
    until TInterlocked.CompareExchange(FPeakConnections, LActive, LPeak) = LPeak;

    try
      LQuery := TFDQuery.Create(nil);
      try
        LQuery.Connection := LConn;
        LQuery.SQL.Text := 'SELECT count(*) FROM bench';
        LQuery.Open;
        LQuery.Close;
      finally
        LQuery.Free;
      end;
    finally
      TInterlocked.Decrement(FActiveBorrowed);
    end;
  finally
    LConn.Free; // Free returns connection to FD pool (Pooled=True)
  end;
end;

procedure TFireDACPoolScenario.Teardown;
begin
  FDManager.CloseConnectionDef(FConnName);  // releases all idle pooled connections
  FDManager.DeleteConnectionDef(FConnName);
end;

{ TTritonScenario }

function TTritonScenario.Name: string;
begin
  Result := 'Triton';
end;

procedure TTritonScenario.Setup(APoolSize: Integer; const ADbFile: string;
  AConnDelayMs: Integer);
var
  LOptions: TTritonOptions;
begin
  LOptions := DefaultTritonOptions;
  LOptions.MinSize := APoolSize;
  LOptions.MaxSize := APoolSize; // hard cap — threads queue when exhausted
  LOptions.AcquireTimeoutMs := 15000;
  LOptions.MetricsEnabled := True;

  FPool := TTriton<TFDConnection>.New(
    TTritonSQLiteAdapter.Create(ADbFile, AConnDelayMs), LOptions);
  FPool.WarmUp(APoolSize); // pre-creates APoolSize connections, paying delay upfront
end;

procedure TTritonScenario.RunOperation;
var
  LLease: ITritonLease<TFDConnection>;
  LQuery: TFDQuery;
begin
  LLease := FPool.Acquire;
  LQuery := TFDQuery.Create(nil);
  try
    try
      LQuery.Connection := LLease.Instance;
      LQuery.SQL.Text := 'SELECT count(*) FROM bench';
      LQuery.Open;
      LQuery.Close;
    finally
      LQuery.Free;
    end;
    LLease.Release;
  except
    LLease.Discard;
    raise;
  end;
  LLease := nil;
end;

procedure TTritonScenario.Teardown;
begin
  FSnapshot := FPool.Snapshot;
  FPool.Shutdown;
  FPool := nil;
end;

function TTritonScenario.LastSnapshot: TTritonMetricsSnapshot;
begin
  Result := FSnapshot;
end;

end.
