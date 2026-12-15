package sfs3.client.util.concurrent;

class RLock {
	#if target.threaded
	final mutex = new sys.thread.Mutex();
	#end

	public function new() {}

	public inline function acquire():Void {
		#if target.threaded
		mutex.acquire();
		#end
	}

	public inline function release():Void {
		#if target.threaded
		mutex.release();
		#end
	}

	public function execute<T>(func:Void->T):T {
		var result:Null<T> = null;
		acquire();
		try {
			result = func();
		} catch (ex:haxe.Exception) {
			release();
			throw ex;
		}
		release();
		return result;
	}
}
