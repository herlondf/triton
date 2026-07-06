unit Triton.Tests.Fakes;

interface

uses
  System.SysUtils,
  Triton.Adapter.Interfaces;

type
  TTritonTestResource = class
  private
    FId: Integer;
    FValidOnAcquire: Boolean;
    FResetSucceeds: Boolean;
    FRecycleAllowed: Boolean;
  public
    constructor Create(AId: Integer; AValidOnAcquire, AResetSucceeds,
      ARecycleAllowed: Boolean);
    property Id: Integer read FId;
    property ValidOnAcquire: Boolean read FValidOnAcquire write FValidOnAcquire;
    property ResetSucceeds: Boolean read FResetSucceeds write FResetSucceeds;
    property RecycleAllowed: Boolean read FRecycleAllowed write FRecycleAllowed;
  end;

  TTritonTestAdapter = class(TInterfacedObject, ITritonAdapter<TTritonTestResource>)
  private
    FCreateCount: Integer;
    FDestroyCount: Integer;
    FValidateCount: Integer;
    FResetCount: Integer;
    FRecycleCount: Integer;
    FCreateRaiseIds: TArray<Integer>;
    FInvalidCreateIds: TArray<Integer>;
    FResetFailIds: TArray<Integer>;
    FRecycleBlockIds: TArray<Integer>;
    function IdInSet(AId: Integer; const AValues: TArray<Integer>): Boolean;
  public
    constructor Create(const ACreateRaiseIds: array of Integer;
      const AInvalidCreateIds: array of Integer;
      const AResetFailIds: array of Integer;
      const ARecycleBlockIds: array of Integer);
    function Name: string;
    function CreateInstance: TTritonTestResource;
    procedure DestroyInstance(AInstance: TTritonTestResource);
    function ValidateOnAcquire(AInstance: TTritonTestResource): Boolean;
    function ValidateDeep(AInstance: TTritonTestResource): Boolean;
    function ResetOnRelease(AInstance: TTritonTestResource): Boolean;
    function CanRecycle(AInstance: TTritonTestResource): Boolean;
    property CreateCount: Integer read FCreateCount;
    property DestroyCount: Integer read FDestroyCount;
    property ValidateCount: Integer read FValidateCount;
    property ResetCount: Integer read FResetCount;
    property RecycleCount: Integer read FRecycleCount;
  end;

implementation

uses
  System.SyncObjs;

procedure CopyIntegers(const ASource: array of Integer; out ADest: TArray<Integer>);
var
  LIndex: Integer;
begin
  SetLength(ADest, Length(ASource));
  for LIndex := 0 to High(ASource) do
    ADest[LIndex] := ASource[LIndex];
end;

constructor TTritonTestResource.Create(AId: Integer; AValidOnAcquire,
  AResetSucceeds, ARecycleAllowed: Boolean);
begin
  inherited Create;
  FId := AId;
  FValidOnAcquire := AValidOnAcquire;
  FResetSucceeds := AResetSucceeds;
  FRecycleAllowed := ARecycleAllowed;
end;

function TTritonTestAdapter.CanRecycle(AInstance: TTritonTestResource): Boolean;
begin
  TInterlocked.Increment(FRecycleCount);
  Result := Assigned(AInstance) and AInstance.RecycleAllowed;
end;

constructor TTritonTestAdapter.Create(const ACreateRaiseIds: array of Integer;
  const AInvalidCreateIds: array of Integer;
  const AResetFailIds: array of Integer;
  const ARecycleBlockIds: array of Integer);
begin
  inherited Create;
  CopyIntegers(ACreateRaiseIds, FCreateRaiseIds);
  CopyIntegers(AInvalidCreateIds, FInvalidCreateIds);
  CopyIntegers(AResetFailIds, FResetFailIds);
  CopyIntegers(ARecycleBlockIds, FRecycleBlockIds);
end;

function TTritonTestAdapter.CreateInstance: TTritonTestResource;
var
  LId: Integer;
begin
  LId := TInterlocked.Increment(FCreateCount);
  if IdInSet(LId, FCreateRaiseIds) then
    raise Exception.CreateFmt('Falha fake de create para id=%d.', [LId]);
  Result := TTritonTestResource.Create(
    LId,
    not IdInSet(LId, FInvalidCreateIds),
    not IdInSet(LId, FResetFailIds),
    not IdInSet(LId, FRecycleBlockIds));
end;

procedure TTritonTestAdapter.DestroyInstance(AInstance: TTritonTestResource);
begin
  TInterlocked.Increment(FDestroyCount);
  AInstance.Free;
end;

function TTritonTestAdapter.IdInSet(AId: Integer;
  const AValues: TArray<Integer>): Boolean;
var
  LValue: Integer;
begin
  for LValue in AValues do
    if LValue = AId then
      Exit(True);
  Result := False;
end;

function TTritonTestAdapter.Name: string;
begin
  Result := 'fake-test-adapter';
end;

function TTritonTestAdapter.ResetOnRelease(
  AInstance: TTritonTestResource): Boolean;
begin
  TInterlocked.Increment(FResetCount);
  Result := Assigned(AInstance) and AInstance.ResetSucceeds;
end;

function TTritonTestAdapter.ValidateOnAcquire(
  AInstance: TTritonTestResource): Boolean;
begin
  TInterlocked.Increment(FValidateCount);
  Result := Assigned(AInstance) and AInstance.ValidOnAcquire;
end;

function TTritonTestAdapter.ValidateDeep(
  AInstance: TTritonTestResource): Boolean;
begin
  TInterlocked.Increment(FValidateCount);
  Result := Assigned(AInstance) and AInstance.ValidOnAcquire;
end;

end.
