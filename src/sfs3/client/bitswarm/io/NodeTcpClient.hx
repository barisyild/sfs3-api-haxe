package sfs3.client.bitswarm.io;

// WARNING: AI Generated and Not Tested
#if nodejs
import sfs3.client.ConfigData;
import sfs3.client.bitswarm.BitSwarmClient;
import sfs3.client.bitswarm.SocketState;
import sfs3.client.bitswarm.TransportType;
import sfs3.client.core.EventParam;
import sfs3.client.util.ClientDisconnectionReason;
import sfs3.client.bitswarm.io.SocketEvent as SFSocketEvent;
import haxe.Exception;
import haxe.io.Bytes;
import js.node.Buffer;
import js.node.Net;
import js.node.net.Socket;
import sfs3.client.entities.data.Queue;
import sfs3.client.entities.data.PlatformStringMap;

/**
 * TCP client for Node.js using hxnodejs (async, non-blocking).
 * Event-driven like FlashTcpClient. Net.Socket keeps the packets it can't send at once and sends them in order,
 * the queue here only holds what is written before the connection is up.
 */
class NodeTcpClient extends BaseSocketClient {
	private var outPacketQ:Queue<Bytes>;
	private var tcpSocket:Socket;
	private var serverHost:String;
	private var serverPort:Int;
	private var cfg:ConfigData;

	public function new(bitSwarm:BitSwarmClient) {
		super(bitSwarm);
		outPacketQ = new Queue<Bytes>();
		cfg = bitSwarm.getSmartFox().getConfig();
	}

	override public function connect(host:String, port:Int, timeoutMillis:Int = 0):Void {
		if (socketState != SocketState.Disconnected)
			throw new Exception("Can't connect now, current state is: " + Std.string(socketState));

		serverHost = host;
		serverPort = port;
		socketState = SocketState.Connecting;

		try {
			tcpSocket = Net.connect(serverPort, serverHost, onConnect);
			tcpSocket.on("data", onData);
			tcpSocket.on("close", onClose);
			tcpSocket.on("error", onError);
			tcpSocket.on("timeout", onConnectTimeout);
			tcpSocket.setNoDelay(cfg.useTcpNoDelay);

			// Inactivity timeout: until the connection is up it works as a connection timeout
			if (timeoutMillis > 0)
				tcpSocket.setTimeout(timeoutMillis);
		} catch (ex:Dynamic) {
			handleError(Std.string(ex));
		}
	}

	private function onConnect():Void {
		// The timeout was for the connection only
		tcpSocket.setTimeout(0);

		socketState = SocketState.Connected;
		var evt = new SFSocketEvent(SFSocketEvent.Connected);
		evtDispatcher.dispatchEvent(evt);
		flushWriteQueue();
	}

	private function onConnectTimeout():Void {
		if (socketState == SocketState.Connecting)
			handleError("Connection timed out");
	}

	private function onData(chunk:Dynamic):Void {
		if (socketState != SocketState.Connected || tcpSocket == null)
			return;
		try {
			var data:Bytes = null;
			if (Std.isOfType(chunk, Buffer)) {
				data = (cast chunk : Buffer).hxToBytes();
			} else if (Std.isOfType(chunk, String)) {
				data = Bytes.ofString(cast chunk);
			} else {
				return;
			}
			if (data.length > 0) {
				var evt = new SFSocketEvent(SFSocketEvent.DataReceived);
				evt.getParams().set(EventParam.Data, data);
				evtDispatcher.dispatchEvent(evt);
			}
		} catch (ex:Dynamic) {
			log.warn("Node TCP Read Error: " + Std.string(ex));
			if (socketState != SocketState.Disconnected)
				disconnect(ClientDisconnectionReason.UNKNOWN, Std.string(ex));
		}
	}

	private function onClose(hadError:Bool):Void {
		if (socketState != SocketState.Disconnected)
			disconnect(ClientDisconnectionReason.UNKNOWN, hadError ? "Connection closed with error" : "Connection closed by remote host");
	}

	private function onError(err:Dynamic):Void {
		var msg = (err != null && Reflect.hasField(err, "message")) ? Reflect.field(err, "message") : Std.string(err);

		// An error on an open connection is a disconnection, only a failed connection attempt is a connection error
		if (socketState == SocketState.Connected) {
			log.warn("Node TCP Error: " + msg);
			disconnect(ClientDisconnectionReason.UNKNOWN, msg);
		} else if (socketState == SocketState.Connecting)
			handleError(msg);
	}

	/*
	 * The connection attempt failed
	 */
	private function handleError(msg:String):Void {
		closeSocket();
		log.warn("Connection to " + serverHost + ":" + serverPort + " failed -- Cause: " + msg);
		var evt = new SFSocketEvent(SFSocketEvent.Error);
		evt.getParams().set(EventParam.ErrorMessage, msg);
		evtDispatcher.dispatchEvent(evt);
	}

	override public function destroy(params:Dynamic):Void {
		super.destroy(params);
		closeSocket();
		evtDispatcher.removeAll();
	}

	override public function disconnect(reason:String = "Manual", errMessage:String = null):Void {
		if (socketState == SocketState.Disconnected)
			throw new Exception("TCP connection is already closed");
		closeSocket();
		var params = new PlatformStringMap<Dynamic>();
		params.set(EventParam.DisconnectionReason, reason);
		params.set(EventParam.ErrorMessage, errMessage);
		evtDispatcher.dispatchEvent(new SFSocketEvent(SFSocketEvent.Disconnected, params));
	}

	override public function kill():Void {
		try {
			if (tcpSocket != null)
				tcpSocket.destroy();
		} catch (ex:Dynamic) {
			log.warn("Unexpected socket error: " + Std.string(ex));
		}
	}

	override public function write(data:Bytes, txType:TransportType = null):Void {
		outPacketQ.push(data);
		flushWriteQueue();
	}

	/*
	 * Hands every queued packet to the socket, once each and in the order they were queued.
	 */
	private function flushWriteQueue():Void {
		while (tcpSocket != null && socketState == SocketState.Connected) {
			var packet:Null<Bytes> = outPacketQ.dequeue();
			if (packet == null)
				return;
			if (packet.length == 0)
				continue;

			tcpSocket.write(Buffer.hxFromBytes(packet), onWritten);
		}
	}

	private function onWritten(?err:Dynamic):Void {
		if (err == null)
			return;

		log.warn("Node TCP Write Error: " + Std.string(err));
		if (socketState != SocketState.Disconnected)
			disconnect(ClientDisconnectionReason.UNKNOWN, Std.string(err));
	}

	private function closeSocket():Void {
		socketState = SocketState.Disconnected;
		try {
			if (tcpSocket != null) {
				tcpSocket.removeAllListeners();
				tcpSocket.destroy();
				tcpSocket = null;
				log.info("Node TCP Socket closed");
			}
		} catch (ex:Dynamic) {
			log.warn("Error closing Node TCP socket: " + Std.string(ex));
		}
	}
}
#end
