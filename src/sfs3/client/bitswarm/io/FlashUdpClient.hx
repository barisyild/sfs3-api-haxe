package sfs3.client.bitswarm.io;

#if (air || (openfl && !html5 && !flash))
import sfs3.client.bitswarm.BitSwarmClient;
import sfs3.client.bitswarm.BitSwarmEvent;
import sfs3.client.bitswarm.SocketState;
import sfs3.client.bitswarm.TransportType;
import sfs3.client.core.ApiEvent;
import sfs3.client.core.EventParam;
import sfs3.client.core.IEventListener;
import sfs3.client.requests.UdpInitRequest;
import sfs3.client.controllers.SystemController;
import sfs3.client.util.ClientDisconnectionReason;
import haxe.Exception;
import haxe.io.Bytes;
import haxe.Timer;
import flash.events.DatagramSocketDataEvent;
import flash.events.Event;
import flash.events.IOErrorEvent;
import flash.net.DatagramSocket;
import sfs3.client.bitswarm.rdp.TransportConfig;

import sfs3.client.bitswarm.rdp.RDPTransport;
import sfs3.client.bitswarm.rdp.data.EndPoint;
import sfs3.client.bitswarm.rdp.TxpMode;
import sfs3.client.bitswarm.TransportType.TransportTypeTools;
import sfs3.client.entities.data.PlatformStringMap;
import sfs3.client.bitswarm.io.protocol.ProtocolUtils;

class FlashUdpClient extends BaseUdpSocketClient {
	private static final RESPONSE_TIMEOUT:Int = 3000; // ms
	private static final KEEP_ALIVE_SECONDS:Float = 4.0;

	private var udpSocket:DatagramSocket;
	private var serverHost:String;
	private var serverPort:Int;
	private var connectionAttemptCount:Int;
	private var maxUdpIdleSecs:Int;
	private var udpKeepAlive:Bool;
	private var lastUdpPacketTime:Float;

	private var udpTimeoutTimer:Timer;
	private var timeoutCheckTimer:Timer;

	private var udpHandEventListener:IEventListener<ApiEvent>;

	private var rdpTx:RDPTransport;
	private var serverEndPoint:EndPoint;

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
			udpSocket = new DatagramSocket();
			udpSocket.addEventListener(DatagramSocketDataEvent.DATA, onData);
			udpSocket.addEventListener(IOErrorEvent.IO_ERROR, onIOError);
			udpSocket.bind(); // bind to any local port
			udpSocket.receive(); // start listening

			sendInitializationRequest();
		} catch (ex:Dynamic) {
			handleError(Std.string(ex));
		}
	}

	private function onData(e:DatagramSocketDataEvent):Void {
		// A bad datagram is dropped
		try {
			var ba = e.data;
			var data = Bytes.ofData(ba);
			if (data.length == 0)
				return;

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
		} catch (ex:Dynamic) {
			log.warn("Error processing UDP datagram, dropped: " + Std.string(ex));
		}
	}

	private function onIOError(e:IOErrorEvent):Void {
		if (socketState != SocketState.Disconnected) {
			log.warn("UDP socket error: " + e.text);
			disconnect(ClientDisconnectionReason.UNKNOWN, e.text);
		}
	}

	private function handleError(msg:String):Void {
		socketState = SocketState.Disconnected;
		log.warn("UDP connection to " + serverHost + ":" + serverPort + " failed -- Cause: " + msg);

		var evt = new SocketEvent(SocketEvent.Error);
		evt.getParams().set(EventParam.ErrorMessage, msg);
		evtDispatcher.dispatchEvent(evt);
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
			throw new Exception("destroy() should only be called when disconnected. Current state: " + Std.string(socketState));

		bitSwarm.removeEventListener(SocketEvent.UdpHandshake, udpHandEventListener);
		evtDispatcher.removeAll();
	}

	override public function kill():Void {
		throw new Exception("kill() is not supported for UDP");
	}

	/*
	 * For Flash, write() sends directly via DatagramSocket (event-driven, no queue needed)
	 */
	override public function write(data:Bytes, txType:TransportType = null):Void {
		if (udpSocket == null)
			return;

		if (txType == null) {
			if (socketState != SocketState.Connected && socketState != SocketState.Connecting)
				return;
			try {
				udpSocket.send(data.getData(), 0, data.length, serverHost, serverPort);
			} catch (ex:Dynamic) {
				log.warn("Flash UDP Write Error: " + Std.string(ex));
				if (socketState != SocketState.Disconnected)
					disconnect(ClientDisconnectionReason.UNKNOWN, Std.string(ex));
			}
		} else {
			if (socketState != SocketState.Connected)
				return;
			if (rdpTx != null) {
				rdpTx.sendData(data, TransportTypeTools.toRdpMode(txType), serverEndPoint);
			} else {
				write(data, null);
			}
		}
	}

	public function isUdpInited():Bool {
		return rdpTx != null;
	}

	// ---------------------------------------------------------------------------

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
		} catch (ex:Dynamic) {
			log.warn("UDP INIT ERROR: " + Std.string(ex));
		}

		// Start the handshake timeout timer, a failed attempt is retried too
		startTimer();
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
			write(data, null); // Send natively via Flash socket
		});
		rdpTx.setReliableErrorCallback(function() {
			log.warn("Reliable UDP error!");
			disconnect(ClientDisconnectionReason.UNSTABLE_UDP_CONNECTION, "Reliable error");
		});
		rdpTx.init();

		serverEndPoint = new EndPoint(udpSocket, serverHost);

        var params = new PlatformStringMap<Dynamic>();
        params.set(EventParam.Success, true);
		var initEvt = new BitSwarmEvent(BitSwarmEvent.UDP_CONNECT, params);
		bitSwarm.getDispatcher().dispatchEvent(initEvt);

		lastUdpPacketTime = Timer.stamp();

		// Periodic timeout / keep-alive check using haxe.Timer (Flash-friendly)
		timeoutCheckTimer = new Timer(Std.int(KEEP_ALIVE_SECONDS * 1000));
		timeoutCheckTimer.run = function() {
			timeoutCheckRunner();
		};

		// The first check runs at once
		timeoutCheckRunner();
	}

	private function startTimer():Void {
		udpTimeoutTimer = Timer.delay(function() {
			try {
				onTimeout();
			} catch (ex:Dynamic) {
				log.warn(Std.string(ex));
			}
		}, RESPONSE_TIMEOUT);
	}

	private function stopTimer():Void {
		if (udpTimeoutTimer != null) {
			udpTimeoutTimer.stop();
			udpTimeoutTimer = null;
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
			var elapsed = Math.floor(haxe.Timer.stamp() - lastUdpPacketTime);

			if (elapsed > maxUdpIdleSecs) {
				disconnect(ClientDisconnectionReason.UDP_TIMEOUT, null);
				return;
			}

			if (udpKeepAlive && rdpTx != null) {
				rdpTx.sendPing(serverEndPoint);
			}
		} catch (ex:Dynamic) {
			log.warn(Std.string(ex));
		}
	}

	private function closeSocketAndCleanUp():Void {
		socketState = SocketState.Disconnected;

		stopTimer();

		if (timeoutCheckTimer != null) {
			timeoutCheckTimer.stop();
			timeoutCheckTimer = null;
		}

		if (rdpTx != null)
			rdpTx.destroy();

		try {
			if (udpSocket != null) {
				udpSocket.removeEventListener(DatagramSocketDataEvent.DATA, onData);
				udpSocket.removeEventListener(IOErrorEvent.IO_ERROR, onIOError);
				udpSocket.close();
				log.info("UDP Socket closed");
			}
		} catch (ex:Dynamic) {
			log.warn("Error closing UDP socket: " + Std.string(ex));
		}
	}
}
#end
