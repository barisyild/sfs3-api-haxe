package sfs3.client.util.concurrent;

class CopyOnWriteArray<T> {
	var items:Array<T> = [];
	final lock = new RLock();

	public var length(get, never):Int;

	public function new() {}

	inline function get_length():Int {
		return items.length;
	}

	public function contains(x:T):Bool {
		return items.indexOf(x) > -1;
	}

	public function add(x:T):Void {
		lock.acquire();
		final next = items.copy();
		next.push(x);
		items = next;
		lock.release();
	}

	public function remove(x:T):Bool {
		lock.acquire();
		final index = items.indexOf(x);
		if (index == -1) {
			lock.release();
			return false;
		}
		final next = items.copy();
		next.splice(index, 1);
		items = next;
		lock.release();
		return true;
	}

	public inline function iterator():Iterator<T> {
		return items.iterator();
	}
}
