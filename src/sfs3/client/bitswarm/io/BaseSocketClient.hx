package sfs3.client.bitswarm.io;

import sfs3.client.bitswarm.BitSwarmClient;
import sfs3.client.bitswarm.SocketState;
import sfs3.client.bitswarm.TransportType;
import sfs3.client.core.EventDispatcher;
import sfs3.client.core.IEventListener;
import sfs3.client.core.Logger;
import sfs3.client.core.LoggerFactory;
import haxe.io.Bytes;
import sfs3.client.core.ApiEvent;
import sfs3.client.util.concurrent.RLock;

abstract class BaseSocketClient implements ISocketClient {
	private var log:Logger;

	/*
	 * The state is shared by the I/O threads and the caller's thread: every access goes through the lock
	 */
	private var socketState(get, set):SocketState;
	private var currentState:SocketState = SocketState.Disconnected;
	private final stateLock:RLock = new RLock();

	private var evtDispatcher:EventDispatcher;
	private var bitSwarm:BitSwarmClient;

	public function new(bitSwarm:BitSwarmClient) {
		this.log = LoggerFactory.getLogger(Type.getClass(this));
		this.bitSwarm = bitSwarm;
		evtDispatcher = new EventDispatcher(this);
	}

	public function init(params:Dynamic):Void {}

	public function destroy(params:Dynamic):Void {}

	public function addEventListener<T:ApiEvent>(eventType:String, listener:IEventListener<T>):Void {
		evtDispatcher.addEventListener(eventType, listener);
	}

	public function removeEventListener<T:ApiEvent>(eventType:String, listener:IEventListener<T>):Void {
		evtDispatcher.removeEventListener(eventType, listener);
	}

	public function removeAllEventListeners():Void {
		evtDispatcher.removeAll();
	}

	public function getDispatcher():EventDispatcher {
		return evtDispatcher;
	}

	public function connect(host:String, port:Int, timeValue:Int = 0):Void {}

	public function disconnect(reason:String = "Manual", errMessage:String = null):Void {}

	public function kill():Void {}

	public function write(data:Bytes, txType:TransportType = null):Void {}

	public function isConnected():Bool {
		return socketState == SocketState.Connected;
	}

	public function getSocketState():SocketState {
		return socketState;
	}

	private function get_socketState():SocketState {
		stateLock.acquire();
		var state = currentState;
		stateLock.release();

		return state;
	}

	private function set_socketState(state:SocketState):SocketState {
		stateLock.acquire();
		currentState = state;
		stateLock.release();

		return state;
	}

	/*
	 * Moves to the next state only if the current one is the expected one, as a single step.
	 * When two threads try to leave the same state only one of them succeeds.
	 */
	private function compareAndSetState(expected:SocketState, next:SocketState):Bool {
		stateLock.acquire();
		var changed = currentState == expected;

		if (changed)
			currentState = next;

		stateLock.release();

		return changed;
	}
}
