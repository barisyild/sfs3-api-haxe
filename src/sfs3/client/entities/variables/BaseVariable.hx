package sfs3.client.entities.variables;

import sfs3.client.entities.data.ISFSArray;
import sfs3.client.entities.data.ISFSObject;
import sfs3.client.entities.data.SFSArray;
import sfs3.client.entities.data.SFSVector2;
import sfs3.client.entities.data.SFSVector3;
import haxe.Int64;
import haxe.Exception;
import sfs3.client.entities.data.PlatformInt64;
import sfs3.client.entities.variables.VariableType;
import sfs3.client.exceptions.IllegalArgumentException;

class BaseVariable implements Variable
{
	private var name:String;
	private var type:VariableType;
	private var val:Dynamic;

	public function new(name:String, value:Null<Dynamic>, type:Null<VariableType>)
	{
		if(type == null)
			type = VariableType.NULL;

		this.name = name;
		this.val = value;
		this.type = type;

		if(value == null && type != VariableType.NULL)
			throw new IllegalArgumentException('Variable "$name": a null value can only be of type NULL');
		else if(value != null && type == VariableType.NULL)
		{
			/*
			 * No type was given, it is taken from the value.
			 * A number with decimals becomes a FLOAT: pass VariableType.DOUBLE to send it with full precision.
			 */
			if(value is String)
				this.type = VariableType.STRING;
			else if(value is Bool)
				this.type = VariableType.BOOL;
			else if(isLongValue(value))
				this.type = VariableType.LONG;
			else if(value is Int)
				this.type = VariableType.INT;
			else if(value is Float)
				this.type = VariableType.FLOAT;
			else if(value is ISFSObject)
				this.type = VariableType.OBJECT;
			else if(value is ISFSArray)
				this.type = VariableType.ARRAY;
			else if(value is SFSVector3)
				this.type = VariableType.VECTOR3;
			else if(value is SFSVector2)
				this.type = VariableType.VECTOR2;
			else throw new IllegalArgumentException("Unsupported Variable type: " + Std.string(Type.typeof(value)));
		}
	}

	/*
	 * A 64 bit integer, as the target represents it
	 */
	private static function isLongValue(value:Dynamic):Bool
	{
		#if python
		// A Python int that doesn't fit in 32 bits
		var isBigInt:Bool = python.Syntax.code("isinstance({0}, int) and not isinstance({0}, bool) and not (-2147483648 <= {0} <= 2147483647)", value);
		return isBigInt || Int64.isInt64(value);
		#elseif (js && !svm)
		return js.Syntax.code("typeof {0} === 'bigint'", value) || Int64.isInt64(value);
		#else
		// Some targets report a plain Int as an Int64 too
		return Int64.isInt64(value) && !(value is Int);
		#end
	}

	public function getName():String return name;
	public function getType():VariableType return type;
	public function getValue():Dynamic return val;

	public function getBoolValue():Bool return cast val;
	public function getByteValue():Int return cast val;
	public function getShortValue():Int return cast val;
	public function getIntValue():Int return cast val;
	public function getLongValue():PlatformInt64 return cast val;
	public function getFloatValue():Float return cast val;
	public function getDoubleValue():Float return cast val;
	public function getStringValue():String return cast val;
	public function getSFSObjectValue():ISFSObject return cast val;
	public function getSFSArrayValue():ISFSArray return cast val;
	public function getSFSVector2Value():SFSVector2 return cast val;
	public function getSFSVector3Value():SFSVector3 return cast val;

	public function isNull():Bool return type == VariableType.NULL;

	public function toSFSArray():ISFSArray
	{
		var sfsa = new SFSArray();
		sfsa.addShortString(name);
		sfsa.addByte(type.getId());
		populateArrayWithValue(sfsa);
		return sfsa;
	}

	private function populateArrayWithValue(arr:ISFSArray):Void
	{
		switch (type)
		{
			case NULL: arr.addNull();
			case BOOL: arr.addBool(getBoolValue());
			case BYTE: arr.addByte(getByteValue());
			case SHORT: arr.addShort(getShortValue());
			case INT: arr.addInt(getIntValue());
			case LONG: arr.addLong(getLongValue());
			case FLOAT: arr.addFloat(getFloatValue());
			case DOUBLE: arr.addDouble(getDoubleValue());
			case STRING: arr.addShortString(getStringValue());
			case OBJECT: arr.addSFSObject(getSFSObjectValue());
			case ARRAY: arr.addSFSArray(getSFSArrayValue());
			case VECTOR3: arr.addVector3(getSFSVector3Value());
			case VECTOR2: arr.addVector2(getSFSVector2Value());
			default: throw "Unsupported Variable type: " + type;
		}
	}

	public function toString():String return '[Var] ${type} $name: $val';
}
