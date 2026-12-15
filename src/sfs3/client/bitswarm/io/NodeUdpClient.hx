package sfs3.client.bitswarm.io;

#if nodejs
import sfs3.client.bitswarm.BitSwarmClient;
import sfs3.client.bitswarm.BitSwarmEvent;
import sfs3.client.bitswarm.SocketState;
import sfs3.client.bitswarm.TransportType;
import sfs3.client.bitswarm.TransportType.TransportTypeTools;
import sfs3.client.bitswarm.rdp.RDPTransport;
import sfs3.client.bitswarm.rdp.TxpMode;
import sfs3.client.bitswarm.rdp.data.EndPoint;
import sfs3.client.controllers.SystemController;
import sfs3.client.core.ApiEvent;
import sfs3.client.core.EventParam;
import sfs3.client.core.IEventListener;
import sfs3.client.entities.data.PlatformStringMap;
import sfs3.client.requests.UdpInitRequest;
import sfs3.client.util.ClientDisconnectionReason;
import haxe.Exception;
import haxe.Timer;
import haxe.io.Bytes;
import js.node.Buffer;
import sfs3.client.bitswarm.rdp.TransportConfig;
import sfs3.client.bitswarm.io.protocol.ProtocolUtils;

class NodeUdpClient extends BaseUdpSocketClient {
	private static final RESPONSE_TIMEOUT:Float = 3.0;
	private static final KEEP_ALIVE_SECONDS:Float = 4.0;

	private var socket:Dynamic;
	private var serverHost:String;
	private var serverPort:Int;
	private var connectionAttemptCount:Int;
	private var maxUdpIdleSecs:Float;
	private var udpKeepAlive:Bool;
	private var lastUdpPacketTime:Float;
	private var udpHandEventListener:IEventListener<ApiEvent>;
	private var rdpTx:RDPTransport;
	private var serverEndPoint:EndPoint;
	private var timeoutTimer:Null<Timer>;
	private var keepAliveTimer:Null<Timer>;

	public function new(bitSwarm:BitSwarmClient) {
		super(bitSwarm);
		connectionAttemptCount = 0;
		maxUdpIdleSecs = 10;
		udpKeepAlive = false;
		lastUdpPacketTime = 0;

		udpHandEventListener = function(evt:ApiEvent) {
			onUdpHandshake(evt);
		};
		bitSwarm.addEventListener(SocketEvent.UdpHandshake, udpHandEventListener);
	}

	override public function connect(host:String, port:Int, timeoutMillis:Int = 0):Void {
		if (socketState != SocketState.Disconnected)
			throw new Exception("Can't connect now, current state is: " + Std.string(socketState));

		this.serverHost = host;
		this.serverPort = port;
		socketState = SocketState.Connecting;

		try {
			var dgram:Dynamic = js.Lib.require("dgram");
			socket = dgram.createSocket("udp4");

			socket.on("message", function(msg:Dynamic, rinfo:Dynamic) {
				onData(msg);
			});

			socket.on("error", function(err:Dynamic) {
				log.warn("UDP socket error: " + Std.string(err));
				disconnect(ClientDisconnectionReason.UNKNOWN, Std.string(err));
			});

			sendInitializationRequest();
		} catch (ex:Exception) {
			log.warn("I/O Error while initializing UDP: " + ex.message);
		}
	}

	override public function disconnect(reason:String = "Manual", errMessage:String = null):Void {
		closeSocketAndCleanUp();

		var params = new PlatformStringMap<Dynamic>();
		params.set(EventParam.DisconnectionReason, reason);
		params.set(EventParam.ErrorMessage, errMessage);
		evtDispatcher.dispatchEvent(new SocketEvent(SocketEvent.Disconnected, params));
	}

	override public function destroy(params:Dynamic):Void {
		if (socketState != SocketState.Disconnected)
			throw new Exception("destroy() should be called only when disconnected.");

		bitSwarm.removeEventListener(SocketEvent.UdpHandshake, udpHandEventListener);
		evtDispatcher.removeAll();
	}

	override public function kill():Void {
		throw new Exception("kill() is not supported for UDP");
	}

	override public function write(data:Bytes, txType:TransportType = null):Void {
		if (txType == null) {
			sendRaw(data);
		} else {
			if (rdpTx != null)
				rdpTx.sendData(data, TransportTypeTools.toRdpMode(txType), serverEndPoint);
			else
				sendRaw(data);
		}
	}

	public function isUdpInited():Bool {
		return rdpTx != null;
	}

	override public function init(params:Dynamic):Void {}

	// ---------------------------------------------------------------------------

	private function sendRaw(data:Bytes):Void {
		if (socket == null) return;
		// Only the bytes of the packet: the buffer behind it can be longer
		var buf = Buffer.hxFromBytes(data);
		socket.send(buf, 0, buf.length, serverPort, serverHost);
	}

	private function sendInitializationRequest():Void {
		var me = bitSwarm.getSmartFox().getMySelf();

		if (me == null) {
			log.warn("UDP Handshake aborted: client is not logged in");
			failHandshake();
			return;
		}

		try {
			var req = new UdpInitRequest(me.getId(), bitSwarm.incTotUdpInitCount());
			req.setTargetController(SystemController.CONTROLLER_ID);
			req.setTransportType(TransportType.UDP);

			connectionAttemptCount++;
			if (connectionAttemptCount > 1)
				log.info("UDP Init Attempt: " + connectionAttemptCount);

			req.execute(bitSwarm.getSmartFox());
			bitSwarm.send(req.getRequest());
		} catch (ex:Exception) {
			log.warn("UDP INIT ERROR: " + ex.message);
		}

		// Start the handshake timeout timer, a failed attempt is retried too
		startTimer();
	}

	private function onData(msg:Dynamic):Void {
		// A bad datagram is dropped
		try {
			var buf:Buffer = msg;
			if (buf.length == 0)
				return;

			var data = Bytes.ofData(buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.length));
			var isHandshakeData = data.get(0) == ProtocolUtils.HEADER_MAGIC_BYTE;

			/*
			 * Until the handshake is complete we only accept the datagrams marked with the magic byte.
			 * After that the magic byte is no longer expected.
			 */
			if (rdpTx == null) {
				if (isHandshakeData && data.length >= 2)
					triggerOnDataEvent(data.sub(1, data.length - 1), TransportType.UDP);
			} else if (!isHandshakeData) {
				lastUdpPacketTime = Timer.stamp();
				rdpTx.dataReceived(data, serverEndPoint);
			}
		} catch (ex:Exception) {
			log.warn("Error processing UDP datagram, dropped: " + ex.message);
		}
	}

	private function onUdpHandshake(evt:ApiEvent):Void {
		// The response and the timeout may arrive together: only one of them takes the socket out of the Connecting state
		if (!compareAndSetState(SocketState.Connecting, SocketState.Connected))
			throw new Exception("UdpHandshake received in wrong state: " + Std.string(socketState));

		stopTimer();

		this.maxUdpIdleSecs = evt.getParam(SysParam.MaxUdpIdleSecs);
		this.udpKeepAlive = evt.getParam(SysParam.UdpKeepAlive);

		var rdpTxCfg:TransportConfig = evt.getParam(SysParam.RdpCfg);
		rdpTx = new RDPTransport(rdpTxCfg);
		rdpTx.setIncomingDataHandler(function(data:Bytes, sender:EndPoint, mode:TxpMode) {
			triggerOnDataEvent(data, TransportTypeTools.fromRdpMode(mode));
		});
		rdpTx.setOutgoingDataHandler(function(data:Bytes, recipient:EndPoint, mode:TxpMode) {
			sendRaw(data);
		});
		rdpTx.setReliableErrorCallback(function() {
			log.warn("Reliable UDP error!");
			disconnect(ClientDisconnectionReason.UNSTABLE_UDP_CONNECTION, "Reliable error");
		});
		rdpTx.init();

		serverEndPoint = new EndPoint(socket, serverHost);

		var params = new PlatformStringMap<Dynamic>();
		params.set(EventParam.Success, true);
		var initEvt = new BitSwarmEvent(BitSwarmEvent.UDP_CONNECT, params);
		bitSwarm.getDispatcher().dispatchEvent(initEvt);

		lastUdpPacketTime = Timer.stamp();

		keepAliveTimer = new Timer(Std.int(KEEP_ALIVE_SECONDS * 1000));
		keepAliveTimer.run = function() {
			timeoutCheckRunner();
		};

		// The first check runs at once
		timeoutCheckRunner();
	}

	private function startTimer():Void {
		timeoutTimer = new Timer(Std.int(RESPONSE_TIMEOUT * 1000));
		timeoutTimer.run = function() {
			timeoutTimer.stop();
			timeoutTimer = null;
			onTimeout();
		};
	}

	private function stopTimer():Void {
		if (timeoutTimer != null) {
			timeoutTimer.stop();
			timeoutTimer = null;
		}
	}

	private function onTimeout():Void {
		if (socketState != SocketState.Connecting)
			return;

		if (connectionAttemptCount < ProtocolUtils.MAX_UDP_CONN_RETRIES)
			sendInitializationRequest();
		else
			failHandshake();
	}

	/*
	 * The handshake didn't complete: release the socket and notify the failure
	 */
	private function failHandshake():Void {
		if (!compareAndSetState(SocketState.Connecting, SocketState.Disconnected))
			return;

		connectionAttemptCount = 0;
		closeSocketAndCleanUp();

		var params = new PlatformStringMap<Dynamic>();
		params.set(EventParam.Success, false);
		var initEvt = new BitSwarmEvent(BitSwarmEvent.UDP_CONNECT, params);
		bitSwarm.getDispatcher().dispatchEvent(initEvt);
	}

	private function triggerOnDataEvent(data:Bytes, txType:TransportType):Void {
		var evt = new SocketEvent(SocketEvent.DataReceived);
		evt.getParams().set(EventParam.Data, data);
		evt.getParams().set(EventParam.TxType, txType);
		evtDispatcher.dispatchEvent(evt);
	}

	private function timeoutCheckRunner():Void {
		try {
			// Whole seconds
			var elapsed = Math.floor(Timer.stamp() - lastUdpPacketTime);
			if (elapsed > maxUdpIdleSecs) {
				disconnect(ClientDisconnectionReason.UDP_TIMEOUT, null);
				return;
			}
			if (udpKeepAlive && rdpTx != null) {
				rdpTx.sendPing(serverEndPoint);
			}
		} catch (ex:Exception) {
			log.warn(ex.message);
		}
	}

	private function closeSocketAndCleanUp():Void {
		socketState = SocketState.Disconnected;

		stopTimer();
		if (keepAliveTimer != null) {
			keepAliveTimer.stop();
			keepAliveTimer = null;
		}

		if (rdpTx != null)
			rdpTx.destroy();

		try {
			if (socket != null) {
				socket.close();
				socket = null;
				log.info("UDP Socket closed");
			}
		} catch (ex:Exception) {
			log.warn("Error closing UDP socket: " + ex.message);
		}
	}
}
#end
