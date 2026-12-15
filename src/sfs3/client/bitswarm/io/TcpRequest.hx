package sfs3.client.bitswarm.io;
class TcpRequest extends Request
{
    public function new(cid:Int, id:Int)
    {
        super(cid, id);
        setTransport(TransportType.TCP);
    }

    // The magic byte only exists in UDP datagrams
    public function useMagicByte():Bool
    {
        return false;
    }

    public function setUseMagicByte(value:Bool):Void {}
}
