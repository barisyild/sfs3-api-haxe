package sfs3.client.requests;

/**
 * The <em>TimeUnit</em> class contains the constants describing the time units accepted by a <em>BanUsersFromRoomRequest</em>.
 *
 * @see		BanUsersFromRoomRequest
 */
@:expose("SFS3.TimeUnit")
class TimeUnit
{
	/**
	 * Time unit representing sixty seconds.
	 */
	public static final MINUTES:Int = 0;

	/**
	 * Time unit representing sixty minutes.
	 */
	public static final HOURS:Int = 1;
}
