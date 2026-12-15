package sfs3.client.bitswarm.io;

class UdpRequest extends Request
{
    public function new(cid:Int, id:Int, txType:TransportType)
    {
        super(cid, id);
        setTransport(txType);
    }

    public function useMagicByte():Bool
    {
        return usesMagicByte;
    }

    public function setUseMagicByte(value:Bool):Void
    {
        usesMagicByte = value;
    }
}
