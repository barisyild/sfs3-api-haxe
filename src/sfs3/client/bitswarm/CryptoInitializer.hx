package sfs3.client.bitswarm;

import haxe.Http;
import sfs3.client.core.LoggerFactory;
import sfs3.client.core.Logger;
import sfs3.client.entities.data.SFSObject;
import sfs3.client.bitswarm.io.SysParam;
import sfs3.client.core.EventDispatcher;
import sfs3.client.core.EventParam;
import sfs3.client.core.IDispatchable;
import sfs3.client.util.WebServices;
import sfs3.client.util.Threads;
import haxe.crypto.Base64;
import sfs3.client.exceptions.IllegalStateException;
import sfs3.client.entities.data.PlatformStringMap;

/*
 * Some of the methods here are not referenced directly in this project but they are used
 * when the API are imported by our BitSmasher tool.
 * 
 * In particular the two-arguments constructor and the setCryptoStorageWrapper() method
 */
class CryptoInitializer implements IDispatchable
{
	private static final KEY_SESSION_TOKEN:String = "SessToken";
	private static final KEY_UDP_TOKEN:String = "UdpToken";
	private static final KEY_BINARY_KEYS:String = "BinKeys";
	private static final HTTP_TIMEOUT:Int = 5000; // ms
	
	private static var TARGET_SERVLET(get, never):String;
	private static function get_TARGET_SERVLET():String {
		return "/" + WebServices.BASE_SERVLET + "/" + WebServices.CRYPTO_MANAGER;
	}
	
	private var dispatcher:EventDispatcher;
	private var log:Logger;
	private var bitSwarm:BitSwarmClient;
	
	/*
	 * This is used to access the CryptoKey.
	 * We need a wrapper because regular API will hold the key at BitSwarm level while BitSmasher
	 * overrides the BitSwarm engine with its own implementation.
	 */
	private var storage:ICryptoStorage;
	
	public function new(bitSwarmClient:BitSwarmClient, ?wrapper:ICryptoStorage)
	{
		this.log = LoggerFactory.getLogger(Type.getClass(this));
		this.storage = new DefaultCryptoKeyStorage(bitSwarmClient);
		
		this.bitSwarm = bitSwarmClient;
		this.dispatcher = new EventDispatcher(this);
		
		if (wrapper != null)
			this.storage = wrapper;
		
		if (storage.getKey() != null)
			throw new IllegalStateException("Cryptography is already initialized!");
	}
	
	public function init():Void
	{
		var runner = function() {
			try {
				var targetUrl = "https://" +
								storage.getHttpHost() + ":" +
								storage.getHttpPort() +
								TARGET_SERVLET;
								
				var req = new Http(targetUrl);
				var token = bitSwarm.getSmartFox().getSessionToken();
				var query = KEY_SESSION_TOKEN + "=" + StringTools.urlEncode(token);
				
				req.setHeader("Content-length", Std.string(query.length));
				req.setHeader("Content-Type", "application/x-www-form-urlencoded");
				req.setPostData(query);
				
				// Only the first outcome counts: response, error or timeout
				var done = false;

				req.onData = function(data:String) {
					if (done)
						return;

					done = true;
					onHttpResponse(data);
				};

				req.onError = function(error:String) {
					if (done)
						return;

					done = true;
					onHttpError(error);
				};

				/*
				 * Don't wait forever when the HTTPS port of the server is not reachable
				 */
				#if (sys && !webassembly && !teavm)
				req.cnxTimeout = HTTP_TIMEOUT / 1000;
				#else
				haxe.Timer.delay(function() {
					if (done)
						return;

					done = true;
					onHttpError("Request timed out");
				}, HTTP_TIMEOUT);
				#end

				req.request(true);
			} catch (ex:Dynamic) {
				onHttpError(Std.string(ex));
			}
		};
		
		Threads.run(runner);
	}
	
	public function getDispatcher():EventDispatcher
	{
		return dispatcher;
	}
	
	/*
	 * Allows to pass a custom implementation of the storage, used by BitSmasher to override default behavior
	 */
	public function setCryptoStorageWrapper(wrapper:ICryptoStorage):Void
	{
		storage = wrapper;
	}
	
	/*
	 * Thread Run Code
	 */
	
	private function onHttpResponse(response:String):Void
	{
		try
		{
			var bytes = Base64.decode(response);
			
			var sfso = SFSObject.newFromBinaryData(bytes.getData());
			
			var binKeys = sfso.getByteArray(KEY_BINARY_KEYS);
			var newToken = sfso.getString(KEY_SESSION_TOKEN);
			var newUdpToken = sfso.getShortString(KEY_UDP_TOKEN);

			var ck = new CryptoKey(binKeys);
			storage.setKey(ck);

			var params = new PlatformStringMap<Dynamic>();
			params.set(EventParam.Success, true);
			params.set(SysParam.SessionToken, newToken);
			params.set(SysParam.UdpToken, newUdpToken);
			
			dispatcher.dispatchEvent(new CryptoEvent(CryptoEvent.Init, params));
		}
		catch (ex:Dynamic)
		{
			onHttpError(Std.string(ex));
		}
	}
	
	private function onHttpError(message:String):Void
	{
		if (message == null)
			message = "Unexpected error";

		log.warn("SSL Init Error: " + message);
		
		var params = new PlatformStringMap<Dynamic>();
		params.set(EventParam.Success, false);
		params.set(EventParam.ErrorMessage, message);
		
		dispatcher.dispatchEvent(new CryptoEvent(CryptoEvent.Init, params));
	}
}

/*
 * Default implementation of the CryptoKeyStorage
 */
class DefaultCryptoKeyStorage implements ICryptoStorage
{
	private var bitSwarm:BitSwarmClient;
	
	public function new(bitSwarm:BitSwarmClient)
	{
		this.bitSwarm = bitSwarm;
	}
	
	public function getKey():CryptoKey
	{
		return bitSwarm.getCryptoKey();
	}

	public function setKey(key:CryptoKey):Void
	{
		bitSwarm.setCryptoKey(key);
	}
	
	public function getHttpHost():String
	{
		return bitSwarm.getConfigData().host;
	}
	
	public function getHttpPort():Int
	{
		return bitSwarm.getConfigData().httpsPort;
	}
}
