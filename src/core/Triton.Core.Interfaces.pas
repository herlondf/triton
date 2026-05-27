unit Triton.Core.Interfaces;

interface

uses
  Triton.Core.Types,
  Triton.Core.Options,
  Triton.Adapter.Interfaces;

type
  ITritonLease<T: class> = interface
    ['{86C6B3A9-77A8-4806-B100-D9172D72A33A}']
    function GetInstance: T;
    function IsReleased: Boolean;
    procedure Release;
    procedure Discard;
    property Instance: T read GetInstance;
  end;

  ITriton<T: class> = interface
    ['{34874A1D-88E3-4E31-BF16-43A0964F9C4B}']
    function Acquire: ITritonLease<T>;
    function TryAcquire(out ALease: ITritonLease<T>): Boolean; overload;
    function TryAcquire(ATimeoutMs: Cardinal;
      out ALease: ITritonLease<T>): Boolean; overload;
    procedure WarmUp(ACount: Integer);
    procedure EvictIdle;
    procedure Shutdown;
    function Snapshot: TTritonMetricsSnapshot;
    function Options: TTritonOptions;
    function Adapter: ITritonAdapter<T>;
  end;

implementation

end.
