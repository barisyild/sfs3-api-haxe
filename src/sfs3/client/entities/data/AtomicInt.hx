package sfs3.client.entities.data;

#if (!js && target.atomics)
class AtomicInt {
	final atom:haxe.atomic.AtomicInt;

	public var value(get, set):Int;

	public function new(value:Int) {
		atom = new haxe.atomic.AtomicInt(value);
	}

	inline function get_value():Int {
		return atom.load();
	}

	inline function set_value(value:Int):Int {
		return atom.store(value);
	}

	public inline function incrementAndGet():Int {
		return atom.add(1) + 1;
	}
}
#elseif target.threaded
import sys.thread.Mutex;

class AtomicInt {
	final mutex = new Mutex();
	var current:Int;

	public var value(get, set):Int;

	public function new(value:Int) {
		current = value;
	}

	function get_value():Int {
		mutex.acquire();
		final v = current;
		mutex.release();
		return v;
	}

	function set_value(value:Int):Int {
		mutex.acquire();
		current = value;
		mutex.release();
		return value;
	}

	public function incrementAndGet():Int {
		mutex.acquire();
		final v = ++current;
		mutex.release();
		return v;
	}
}
#else
class AtomicInt {
	public var value:Int;

	public function new(value:Int) {
		this.value = value;
	}

	public inline function incrementAndGet():Int {
		return ++value;
	}
}
#end
