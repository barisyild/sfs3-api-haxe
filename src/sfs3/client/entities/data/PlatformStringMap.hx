package sfs3.client.entities.data;

#if (svm && macro)
abstract PlatformStringMap<T>(Dynamic) {
    @:from public static macro function fromData<T>(data:haxe.macro.Expr.ExprOf<Dynamic>):haxe.macro.Expr.ExprOf<PlatformStringMap<T>> {
        return svm.compat.NamedDataCast.bind(data);
    }
}
#elseif svm
import svm.runtime.JsonData;
import svm.runtime.RecordData;

/** The transparent wire/event record stays a guest value. */
abstract PlatformStringMap<T>(Dynamic) to Dynamic {
    public inline function new(){this=JsonData.create();}
    @:from public static macro function fromData<T>(data:haxe.macro.Expr.ExprOf<Dynamic>):haxe.macro.Expr.ExprOf<PlatformStringMap<T>> {
        return svm.compat.NamedDataCast.bind(data);
    }
    @:arrayAccess public inline function set(key:String,value:T):T {
        JsonData.set(this,RecordData.key(key),value);return value;
    }
    @:arrayAccess public inline function get(key:String):Null<T> {
        return this==null?null:JsonData.get(this,RecordData.key(key));
    }
    public inline function exists(key:String):Bool return JsonData.has(this,RecordData.key(key));
    public inline function remove(key:String):Bool return RecordData.remove(this,key);
    public inline function keys():Array<String> return RecordData.keys(this);
    public function values():Array<T> {
        var result=[];for(name in keys())result.push(get(name));return result;
    }
    // The browser implementation is declared String but actually returns its
    // underlying object. Preserve that observed value/identity in the VM.
    public function toString():Dynamic return this;
}
#elseif (js || flash)
/**
 * Tamamen Reflect üzerine kurulu Object Wrapper.
 * Herhangi bir platformda {} (anonim obje) üzerinde çalışır.
 */
abstract PlatformStringMap<T>(Dynamic) from Dynamic to Dynamic {

    public inline function new() {
        this = {};
    }

    @:arrayAccess
    public inline function set(key:String, value:T):T {
        Reflect.setField(this, key, value);
        return value;
    }

    @:arrayAccess
    public inline function get(key:String):Null<T> {
        return Reflect.field(this, key);
    }

    public inline function exists(key:String):Bool {
        return Reflect.hasField(this, key);
    }

    public inline function remove(key:String):Bool {
        return Reflect.deleteField(this, key);
    }

    public inline function keys():Array<String> {
        return Reflect.fields(this);
    }

    /**
     * Obje içindeki tüm değerleri dizi olarak döner.
     */
    public function values():Array<T> {
        var v = [];
        for (f in Reflect.fields(this)) {
            v.push(Reflect.field(this, f));
        }
        return v;
    }

    public function toString():String {
        return this;
    }
}
#else
typedef PlatformStringMap<V> = haxe.ds.StringMap<V>;
#end