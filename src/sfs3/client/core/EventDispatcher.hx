package sfs3.client.core;
import sfs3.client.util.concurrent.SynchronizedMap;
import sfs3.client.util.concurrent.CopyOnWriteArray;
import haxe.Exception;
class EventDispatcher {
    private final listeners:SynchronizedMap<String, CopyOnWriteArray<IEventListener<ApiEvent>>>;
    private final target:Dynamic;
    private final log:Logger;

    public function new(target:Dynamic)
    {
        this.target = target;
        listeners = SynchronizedMap.newStringMap();

        log = LoggerFactory.getLogger(Type.getClass(this));
    }

    public function addEventListener<T:ApiEvent>(eventType:String, listener:IEventListener<T>):Void
    {
        var list:CopyOnWriteArray<IEventListener<T>> = cast listeners.get(eventType);

        if (list == null)
        {
            list = new CopyOnWriteArray<IEventListener<T>>();
            listeners.set(eventType, cast list);
        }

        if (!list.contains(listener))
            list.add(listener);
    }

    public function removeEventListener<T:ApiEvent>(eventType:String, listener:IEventListener<T>):Void
    {
        var list:CopyOnWriteArray<IEventListener<T>> = cast listeners.get(eventType);

        if (list == null)
            return;

        list.remove(listener);
    }

    public function dispatchEvent(evt:ApiEvent):Void
    {
        var list:CopyOnWriteArray<IEventListener<ApiEvent>> = listeners.get(evt.getType());

        if (list == null)
            return;

        evt.setTarget(this.target);

        if (Logger.isDebugEnabled())
            log.debug("Dispatching event {} to {} listeners", evt.getType(), list.length);


        for (listener in list)
        {
            try
            {
                listener(evt);
            }
            catch (ex:Exception)
            {
                log.error(ex.message, ex.stack, listener);
                log.error("Error dispatching event {} ", evt.getType(), ex);
            }
        }
    }

    public function removeAll():Void
    {
        listeners.clear();
    }
}
