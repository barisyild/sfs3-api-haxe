package sfs3.client.requests;

import haxe.Exception;
import haxe.io.Bytes;
import sfs3.client.ISmartFox;
import sfs3.client.bitswarm.io.DefaultPacketEncrypter;
import sfs3.client.entities.data.PlatformInt64;

/**
 * @internal
 */
@:expose("SFS3.UdpInitRequest")
class UdpInitRequest extends BaseRequest
{
	public static final KEY_HANDSHAKE:String = "h";
	public static final KEY_RDP_CFG:String = "rc";
	public static final KEY_USER:String = "u";
	public static final KEY_N:String = "n";
	public static final KEY_TAG:String = "t";
	public static final KEY_MAX_IDLE_SECS:String = "ms";
	public static final KEY_UDP_KEEPALIVE:String = "uk";

	// "UDPi"
	private static final UDP_INIT_TAG_LABEL:Array<Int> = [0x55, 0x44, 0x50, 0x69];
	private static final UDP_INIT_TAG_SIZE:Int = 16;

	private final uID:Int;
	private final totInitCount:Int;

	/**
	 * @param userId		the id of the current user
	 * @param totInitCount	the number of UDP init requests sent so far by this client, it never repeats
	 */
	public function new(userId:Int, totInitCount:Int)
	{
		super(BaseRequest.UdpInit);

		this.uID = userId;
		this.totInitCount = totInitCount;

		setUseMagicByte(true);
	}

	public function validate(sfs:ISmartFox):Void {}

	public function execute(sfs:ISmartFox):Void
	{
		sfso.putByte(KEY_HANDSHAKE, 0x01);
		sfso.putInt(KEY_USER, uID);
		sfso.putLong(KEY_N, PlatformInt64.ofInt(totInitCount));
		sfso.putByteArray(KEY_TAG, getUdpInitTag(sfs.getUdpToken(), uID, totInitCount).getData());
	}

	/*
	 * Proves to the server that this request comes from the owner of the session:
	 * the first AES block of [label (4 bytes) | user id (int32) | init count (int64)], encrypted with the UDP token
	 */
	private function getUdpInitTag(udpToken:String, userId:Int, initCount:Int):Bytes
	{
		if (udpToken == null)
			throw new Exception("UDP token not available: UDP requires SmartFoxServer 3 v3.1.0 or later");

		var key = Bytes.ofHex(udpToken);
		var block = Bytes.alloc(UDP_INIT_TAG_SIZE);

		for (i in 0...UDP_INIT_TAG_LABEL.length)
			block.set(i, UDP_INIT_TAG_LABEL[i]);

		writeInt32(block, 4, userId);

		// The counter is a 64 bit value on the wire, its high word stays at zero
		writeInt32(block, 12, initCount);

		var encrypted = DefaultPacketEncrypter.aesCbc(true, key, Bytes.alloc(UDP_INIT_TAG_SIZE), block.getData());
		return Bytes.ofData(encrypted).sub(0, UDP_INIT_TAG_SIZE);
	}

	// Big endian
	private static function writeInt32(target:Bytes, pos:Int, value:Int):Void
	{
		target.set(pos, (value >>> 24) & 0xFF);
		target.set(pos + 1, (value >>> 16) & 0xFF);
		target.set(pos + 2, (value >>> 8) & 0xFF);
		target.set(pos + 3, value & 0xFF);
	}
}
