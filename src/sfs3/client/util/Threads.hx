package sfs3.client.util;

class Threads {
	public static function run(task:Void->Void):Void {
		#if target.threaded
		sys.thread.Thread.create(task);
		#else
		haxe.Timer.delay(task, 0);
		#end
	}

	/**
	 * Runs a task after the given delay, without blocking the caller.
	 * Targets driven by an event loop use a timer, the others a thread.
	 */
	public static function delay(task:Void->Void, millis:Int):Void {
		#if (target.threaded && !flash && !js && !teavm && !lime)
		sys.thread.Thread.create(() -> {
			Sys.sleep(millis / 1000);
			task();
		});
		#else
		haxe.Timer.delay(task, millis);
		#end
	}

	public static function runInMainThread(task:Void->Void):Void {
		#if target.threaded
		haxe.MainLoop.runInMainThread(task);
		#else
		task();
		#end
	}
}
