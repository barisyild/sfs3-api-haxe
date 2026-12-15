package sfs3.client.bitswarm.io;

import sfs3.client.requests.IClientRequest;

interface IRequest
{
    public function getControllerId():Int;
    public function setControllerId(targetController:Int):Void;

    public function getId():Int;
    public function setId(id:Int):Void;

    public function getContent():Dynamic;
    public function setContent(obj:Dynamic):Void;

    public function getTransport():TransportType;
    public function setTransport(type:TransportType):Void;

    public function isEncrypted():Bool;
    public function setEncrypted(encrypted:Bool):Void;

    public function isRaw():Bool;
    public function setRaw(value:Bool):Void;

    public function useMagicByte():Bool;
    public function setUseMagicByte(value:Bool):Void;

    public function isTcp():Bool;
    public function isUdp():Bool;

    public function getClientRequest():IClientRequest;
    public function setClientRequest(clientRequest:IClientRequest):Void;
}
