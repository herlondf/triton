unit Triton.Adapter.Interfaces;

interface

type
  ITritonAdapter<T: class> = interface
    ['{6B9A8E4D-6788-4A53-AB2B-B899D698C11F}']
    function Name: string;
    function CreateInstance: T;
    procedure DestroyInstance(AInstance: T);
    function ValidateOnAcquire(AInstance: T): Boolean;
    function ValidateDeep(AInstance: T): Boolean;
    function ResetOnRelease(AInstance: T): Boolean;
    function CanRecycle(AInstance: T): Boolean;
  end;

implementation

end.
