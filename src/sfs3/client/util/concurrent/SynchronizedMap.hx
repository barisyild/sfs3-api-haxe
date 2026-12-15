package sfs3.client.util.concurrent;

import haxe.Constraints.IMap;
import haxe.ds.IntMap;
import haxe.ds.StringMap;

@:forward
abstract SynchronizedMap<K, V>(SynchronizedMapImpl<K, V>) {
	inline function new(impl:SynchronizedMapImpl<K, V>) {
		this = impl;
	}

	public static inline function newStringMap<V>():SynchronizedMap<String, V> {
		return new SynchronizedMap<String, V>(new SynchronizedMapImpl<String, V>(new StringMap<V>()));
	}

	public static inline function newIntMap<V>():SynchronizedMap<Int, V> {
		return new SynchronizedMap<Int, V>(new SynchronizedMapImpl<Int, V>(new IntMap<V>()));
	}

	@:arrayAccess
	inline function arrayGet(k:K):Null<V> {
		return this.get(k);
	}

	@:arrayAccess
	inline function arraySet(k:K, v:V):V {
		this.set(k, v);
		return v;
	}
}

private class SynchronizedMapImpl<K, V> {
	final items:IMap<K, V>;
	final lock = new RLock();

	public var length(get, never):Int;

	public function new(items:IMap<K, V>) {
		this.items = items;
	}

	function get_length():Int {
		lock.acquire();
		var count = 0;
		for (_ in items)
			count++;
		lock.release();
		return count;
	}

	public function get(k:K):Null<V> {
		lock.acquire();
		final v = items.get(k);
		lock.release();
		return v;
	}

	public function set(k:K, v:V):Void {
		lock.acquire();
		items.set(k, v);
		lock.release();
	}

	public function exists(k:K):Bool {
		lock.acquire();
		final found = items.exists(k);
		lock.release();
		return found;
	}

	public function remove(k:K):Bool {
		lock.acquire();
		final removed = items.remove(k);
		lock.release();
		return removed;
	}

	public function keys():Iterator<K> {
		lock.acquire();
		final snapshot = [for (k in items.keys()) k];
		lock.release();
		return snapshot.iterator();
	}

	public function iterator():Iterator<V> {
		lock.acquire();
		final snapshot = [for (v in items) v];
		lock.release();
		return snapshot.iterator();
	}

	public function keyValueIterator():KeyValueIterator<K, V> {
		lock.acquire();
		final snapshot = items.copy();
		lock.release();
		return snapshot.keyValueIterator();
	}

	public function clear():Void {
		lock.acquire();
		items.clear();
		lock.release();
	}

	public function toString():String {
		lock.acquire();
		final s = items.toString();
		lock.release();
		return s;
	}
}
