package sfs3.client.requests;

import sfs3.client.ISmartFox;
import sfs3.client.entities.Room;
import sfs3.client.exceptions.SFSValidationException;

/**
 * Removes the banishment of a group of users (max 10) from a Room where they have been banned before.
 * <p/>
 * <p>The current user must be the owner of the Room, or have administration or moderation privileges, in order to remove the banishment of other users (see the <em>User.privilegeId</em> property).
 * The request allows sending a message to the users, which is delivered by means of the <em>moderatorMessage</em> event.
 * If a message is sent, the action is executed after a short delay.</p>
 * <p/>
 * <p/>
 *
 * @see		sfs3.client.core.SFSEvent#MODERATOR_MESSAGE
 * @see		sfs3.client.entities.User#getPrivilegeId()
 * @see		BanUsersFromRoomRequest
 */
@:expose("SFS3.UnbanUsersFromRoomRequest")
class UnbanUsersFromRoomRequest extends BaseRequest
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
	public static final KEY_MESSAGE:String = "m";

	private static final MAX_USERS_PER_REQ:Int = 10;

	private var userNames:Array<String>;
	private var room:Room;
	private var message:String;


	/**
	 * Creates a new <em>UnbanUsersFromRoomRequest</em> instance.
	 * The instance must be passed to the <em>SmartFox.send()</em> method for the request to be performed.
	 *
	 * @param	userNames	The list of names of the users to be removed from banishment (max 10).
	 * @param	room		The object representing the Room where the ban occurred.
	 * @param	message		A custom message to be delivered to the users before the action is executed.
	 *
	 * @see		sfs3.client.SmartFox#send
	 */
	public function new(userNames:Array<String>, room:Room, ?message:String = null)
	{
		super(BaseRequest.UnbanUsersFromRoom);

		this.userNames = userNames;
		this.room = room;
		this.message = message;
	}

	/**
	 * @internal
	 */
	public function validate(sfs:ISmartFox):Void
	{
		var errors = new Array<String>();

		if (userNames == null || userNames.length == 0)
			errors.push("No User(s) provided");
		else if (userNames.length > MAX_USERS_PER_REQ)
			errors.push("Max # of Users per request exceeded: " + userNames.length + ", limit is: " + MAX_USERS_PER_REQ);

		if (room == null)
			errors.push("A non-null Room reference must be provided");

		if (errors.length > 0)
			throw new SFSValidationException("UnbanUsersFromRoom request error", errors);
	}

	/**
	 * @internal
	 */
	public function execute(sfs:ISmartFox):Void
	{
		sfso.putShortStringArray(KEY_USERS, userNames);
		sfso.putInt(KEY_ROOM, room.getId());

		if (message != null && message.length > 0)
			sfso.putString(KEY_MESSAGE, message);
	}
}
