package sfs3.client.requests;

import sfs3.client.ISmartFox;
import sfs3.client.entities.Room;
import sfs3.client.entities.User;
import sfs3.client.exceptions.SFSValidationException;

/**
 * Banishes a group of users (max 10) from a Room for a certain amount of time.
 * <p/>
 * <p>The current user must be the owner of the Room, or have administration or moderation privileges, in order to ban other users (see the <em>User.privilegeId</em> property).
 * The request allows sending a message to the banned users (to explain the reason of the upcoming removal from the Room) which is delivered by means of the <em>moderatorMessage</em> event.
 * If a message is sent, the action is executed after a short delay.
 * The receiving client should also handle the <em>userExitRoom</em> event, which signals that the user was removed from the Room.</p>
 * <p/>
 * <p>A user banned with this request won't be able to join the Room until the banishment expires. A time interval can be provided to set the duration of the banishment.</p>
 * <p/>
 * <p/>
 *
 * @see		sfs3.client.core.SFSEvent#MODERATOR_MESSAGE
 * @see		sfs3.client.core.SFSEvent#USER_EXIT_ROOM
 * @see		sfs3.client.entities.User#getPrivilegeId()
 * @see		TimeUnit
 * @see		BanUserRequest
 * @see		UnbanUsersFromRoomRequest
 */
@:expose("SFS3.BanUsersFromRoomRequest")
class BanUsersFromRoomRequest extends BaseRequest
{
	/**
	 * @internal
	 */
	public static final KEY_USERS:String = "u";

	/**
	 * @internal
	 */
	public static final KEY_ROOM:String = "r";

	/**
	 * @internal
	 */
	public static final KEY_INTERVAL:String = "i";

	/**
	 * @internal
	 */
	public static final KEY_TIME_UNIT:String = "t";

	/**
	 * @internal
	 */
	public static final KEY_MESSAGE:String = "m";

	private static final MAX_BAN_PER_REQ:Int = 10;

	private var users:Array<User>;
	private var room:Room;
	private var message:String;
	private var timeInterval:Int;
	private var timeUnit:Int;


	/**
	 * Creates a new <em>BanUsersFromRoomRequest</em> instance.
	 * The instance must be passed to the <em>SmartFox.send()</em> method for the request to be performed.
	 *
	 * @param	users			The list of users to be banned (max 10).
	 * @param	room			The object representing the Room where the ban should occur.
	 * @param	message			A custom message to be delivered to the users before the action is executed.
	 * @param	timeInterval	The duration of the banishment: 1 to 24 hours, or 1 to 60 minutes.
	 * @param	timeUnit		The time unit of the banishment duration, one of the constants of the <em>TimeUnit</em> class; the default is <em>TimeUnit.HOURS</em>.
	 *
	 * @see		sfs3.client.SmartFox#send
	 * @see		TimeUnit
	 */
	public function new(users:Array<User>, room:Room, ?message:String = null, ?timeInterval:Int = 1, ?timeUnit:Int = 1)
	{
		super(BaseRequest.BanUsersFromRoom);

		this.users = users;
		this.room = room;
		this.message = message;
		this.timeInterval = timeInterval;
		this.timeUnit = timeUnit;
	}

	/**
	 * @internal
	 */
	public function validate(sfs:ISmartFox):Void
	{
		var errors = new Array<String>();

		if (users == null || users.length == 0)
			errors.push("No User(s) provided");
		else if (users.length > MAX_BAN_PER_REQ)
			errors.push("Max # of banned Users per request exceeded: " + users.length + ", limit is: " + MAX_BAN_PER_REQ);

		if (room == null)
			errors.push("A non-null Room reference must be provided");

		if (timeUnit == TimeUnit.HOURS)
		{
			if (timeInterval < 1 || timeInterval > 24)
				errors.push("Invalid time interval: Users can be banned for 1 to 24 hours");
		}
		else if (timeUnit == TimeUnit.MINUTES)
		{
			if (timeInterval < 1 || timeInterval > 60)
				errors.push("Invalid time interval: Users can be banned for 1 to 60 minutes");
		}
		else
			errors.push("Invalid TimeUnit: " + timeUnit + ", must be hours or minutes");

		if (errors.length > 0)
			throw new SFSValidationException("BanUsersFromRoom request error", errors);
	}

	/**
	 * @internal
	 */
	public function execute(sfs:ISmartFox):Void
	{
		var userIds = new Array<Int>();

		for (user in users)
		{
			if (user != null)
				userIds.push(user.getId());
		}

		sfso.putIntArray(KEY_USERS, userIds);
		sfso.putInt(KEY_ROOM, room.getId());
		sfso.putInt(KEY_INTERVAL, timeInterval);
		sfso.putByte(KEY_TIME_UNIT, timeUnit == TimeUnit.HOURS ? 1 : 0);

		if (message != null && message.length > 0)
			sfso.putString(KEY_MESSAGE, message);
	}
}
