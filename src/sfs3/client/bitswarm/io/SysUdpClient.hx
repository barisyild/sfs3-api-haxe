package sfs3.client.bitswarm.io;

#if (!flash && !js)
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
import sfs3.client.util.Threads;
import sys.net.Host;
import sys.net.UdpSocket;
import sfs3.client.bitswarm.rdp.RDPTransport;
import sfs3.client.bitswarm.rdp.data.EndPoint;
import sfs3.client.bitswarm.rdp.TxpMode;
import sfs3.client.bitswarm.TransportType.TransportTypeTools;
import sys.net.UdpSocket;
import sys.net.Address;
import sfs3.client.util.concurrent.BlockingQueue;
import haxe.Timer;
import sfs3.client.entities.data.PlatformStringMap;
import sfs3.client.bitswarm.rdp.TransportConfig;
import sfs3.client.bitswarm.io.protocol.ProtocolUtils;

class SysUdpClient extends BaseUdpSocketClient {
	private static final READ_BUFF_SIZE:Int = 4096;
	private static final RESPONSE_TIMEOUT:Int = 3000; // Wait response for max 3 seconds (ms)
	private static final KEEP_ALIVE_SECONDS:Int = 4; // Keep-alive interval

	private var outPacketQ:BlockingQueue<Bytes>;

	// private var udpSocket:DatagramSocket; // TODO: RDP-backed socket
	private var udpSocket:UdpSocket;


	private var serverAddr:Address;
	private var serverHost:String;
	private var serverPort:Int;
	private var connectionAttemptCount:Int;
	private var maxUdpIdleSecs:Int;
	private var udpKeepAlive:Bool;
	private var lastUdpPacketTime:Float;

	private var udpHandEventListener:IEventListener<ApiEvent>;

	private var rdpTx:RDPTransport;
	private var serverEndPoint:EndPoint;

	public function new(bitSwarm:BitSwarmClient) {
		super(bitSwarm);
		outPacketQ = new BlockingQueue<Bytes>();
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
			udpSocket = new UdpSocket();
			udpSocket.setBlocking(true);

			serverAddr = new Address();
			serverAddr.host = new Host(serverHost).ip;
			serverAddr.port = serverPort;

			// Start reader / writer via thread pool executor
			Threads.run(function():Void {
				readLoop();
			});
			Threads.run(function():Void {
				writeLoop();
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
			throw new Exception("destroy() should be called only when disconnected. Current state is: " + Std.string(socketState));

		bitSwarm.removeEventListener(SocketEvent.UdpHandshake, udpHandEventListener);
		evtDispatcher.removeAll();
	}

	override public function kill():Void {
		throw new Exception("kill() is not supported for UDP");
	}

	/*
	 * Bypasses RDP entirely — raw UDP write
	 */
	override public function write(data:Bytes, txType:TransportType = null):Void {
		if (txType == null) {
			// Direct queue push (bypass RDP)
			outPacketQ.add(data);
		} else {
			if (rdpTx != null) {
				rdpTx.sendData(data, TransportTypeTools.toRdpMode(txType), serverEndPoint);
			} else {
				outPacketQ.add(data);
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
		} catch (ex:Exception) {
			log.warn("UDP INIT ERROR: " + ex.message);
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
			outPacketQ.add(data);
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

		// Update timestamp
		lastUdpPacketTime = Timer.stamp();

		// Periodic timeout / keep-alive check, the first one runs at once
		Threads.run(function():Void {
			while (socketState == SocketState.Connected) {
				timeoutCheckRunner();
				Sys.sleep(KEEP_ALIVE_SECONDS);
			}
		});
	}

	private function startTimer():Void {
		Threads.run(function():Void {
			Sys.sleep(RESPONSE_TIMEOUT / 1000.0);
			try {
				onTimeout();
			} catch (ex:Exception) {
				log.warn(ex.message);
			}
		});
	}

	private function stopTimer():Void {}

	private function onTimeout():Void {
		// Only act if still waiting for handshake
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

	/*
	 * Blocking I/O — runs in dedicated thread via thread pool
	 */
	private function readLoop():Void {
		var readBuff = Bytes.alloc(READ_BUFF_SIZE);

		// Receives the address of each sender: it must not be the one we send to, or a stray datagram would redirect our packets
		var senderAddr = new Address();

		while (socketState != SocketState.Disconnected) {
			var readBytes:Int;

			try {
				readBytes = udpSocket.readFrom(readBuff, 0, READ_BUFF_SIZE, senderAddr);
			} catch (eof:haxe.io.Eof) {
				// This is how an empty datagram is reported: nothing to process
				continue;
			} catch (ex:Exception) {
				// Closing the socket on our side ends up here too, that is not an error
				if (socketState != SocketState.Disconnected) {
					log.warn("UDP socket error: " + ex.message);
					disconnect(ClientDisconnectionReason.UNKNOWN, ex.message);
				}
				break;
			}

			if (readBytes < 0)
				break;

			// A bad datagram is dropped, it doesn't stop the loop
			try {
				if (readBytes > 0) {
					var isHandshakeData = readBuff.get(0) == ProtocolUtils.HEADER_MAGIC_BYTE;

					/*
					 * Until the handshake is complete we only accept the datagrams marked with the magic byte.
					 * After that the magic byte is no longer expected.
					 */
					if (rdpTx == null) {
						if (isHandshakeData && readBytes >= 2)
							triggerOnDataEvent(readBuff.sub(1, readBytes - 1), TransportType.UDP);
					} else if (!isHandshakeData) {
						lastUdpPacketTime = Timer.stamp();
						rdpTx.dataReceived(readBuff.sub(0, readBytes), serverEndPoint);
					}
				}
			} catch (ex:Exception) {
				log.warn("Error processing UDP datagram, dropped: " + ex.message);
			}
		}

		log.info("Exiting UDP Read Loop");
	}

	/*
	 * Blocking I/O — runs in dedicated thread via thread pool
	 */
	private function writeLoop():Void {
		while (true) {
			try {
				// Waits for the next packet, in the order they were queued
				var packet:Null<Bytes> = outPacketQ.take();

				if (packet == null) {
					Sys.sleep(0.01);
					continue;
				}

				// Empty bytes = shutdown signal
				if (packet.length == 0)
					break;

				udpSocket.sendTo(packet, 0, packet.length, serverAddr);
			} catch (ex:Exception) {
				if (socketState != SocketState.Disconnected) {
					log.warn("UDP Write Error: " + ex.message + ", State: " + Std.string(socketState));
					disconnect(ClientDisconnectionReason.UNKNOWN, ex.message);
				}
				break;
			}
		}

		log.info("Exiting UDP Write Loop");
	}

	private function triggerOnDataEvent(data:Bytes, txType:TransportType):Void {
		var evt = new SocketEvent(SocketEvent.DataReceived);
		evt.getParams().set(EventParam.Data, data);
		evt.getParams().set(EventParam.TxType, txType);
		evtDispatcher.dispatchEvent(evt);
	}

	/*
	 * Periodic check: disconnect if server has been idle too long,
	 * and send keep-alive ping if requested.
	 */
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
		} catch (ex:Exception) {
			log.warn(ex.message);
		}
	}

	/*
	 * Close socket and cancel all scheduled tasks.
	 * The read-loop exits on exception from the closed socket.
	 * The write-loop is woken up via an empty packet sentinel.
	 */
	private function closeSocketAndCleanUp():Void {
		socketState = SocketState.Disconnected;

		if (rdpTx != null)
			rdpTx.destroy();

		try {
			if (udpSocket != null) {
				udpSocket.close();
				log.info("UDP Socket closed");
			}

			// Sentinel: empty bytes wakes up blocking writeLoop
			outPacketQ.add(Bytes.alloc(0));
		} catch (ex:Exception) {
			log.warn("Error closing UDP socket: " + ex.message);
		}
	}
}
#end
