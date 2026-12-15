package sfs3.client.util.concurrent;

/**
 * First-in first-out queue between the threads that produce items and the one that consumes them.
 * take() waits until an item is available, so the consumer needs neither polling nor sleeping.
 *
 * On a target without threads nothing can wait: take() returns null when the queue is empty.
 */
class BlockingQueue<T> {
	#if target.threaded
	private final items:sys.thread.Deque<T> = new sys.thread.Deque<T>();
	#else
	private final items:Array<T> = [];
	#end

	public function new() {}

	/**
	 * Adds an item at the end of the queue.
	 */
	public inline function add(item:T):Void {
		#if target.threaded
		items.add(item);
		#else
		items.push(item);
		#end
	}

	/**
	 * Removes and returns the item at the front of the queue.
	 */
	public inline function take():Null<T> {
		#if target.threaded
		return items.pop(true);
		#else
		return items.shift();
		#end
	}
}
