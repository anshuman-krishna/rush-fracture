class_name OnlineWords
extends RefCounted

# the server and the relay give one-word reasons. this is what the player
# reads. a test takes the reasons out of the backend's source and checks that
# none is missing here.

const SENTENCES: Dictionary = {
	"unreachable": "the server does not answer",
	"bad_address": "that is not the address of a server",
	"not_a_server": "there is no game server at that address",
	"no_certificate": "the server's certificate is not valid. if it has none, write http:// in front of its address",
	"moved": "the server points to another address. it may want https:// in front",
	"no_relay": "the server answers, but something on the way there blocks online play",
	"wrong_key": "the server wants a key, and this is not it",
	"unknown_player": "the server does not know your name any more. claim it again under settings, online",
	"slow_down": "that was too often. try again in a minute",
	"busy": "the server is full right now. try again later",
	"broken": "something went wrong on the server",
	"bad_request": "the server did not understand the game. one of them needs an update",
	"bad_hello": "the server did not understand the game. one of them needs an update",
	"too_large": "the server did not understand the game. one of them needs an update",

	"bad_name": "a name is 2 to 20 letters and digits, from one alphabet",
	"name_taken": "somebody has that name already, or one that reads the same",
	"bad_code": "nobody on this server has that recovery code",
	"not_saved": "that worked, but it could not be written down on this computer. copy the recovery code before you close this screen",

	"no_room": "there is no room with that code",
	"full": "that room is full",
	"started": "the game in that room has already started",
	"no_name": "a room anyone can join needs your name. claim one under settings, online",
	"version": "the server is made for another version of the game",

	"gone": "you were away for too long, and your place is gone",
	"lost": "your connection broke and did not come back",
	"too_slow": "your connection could not keep up with the game",
	"flood": "the server closed your connection: it sent more than a game does",
	"restart": "the server is being restarted. try again in a minute",
	"left": "you left the room",
	"host_left": "the host left",
	"host_lost": "the host's connection broke and did not come back",
	"kicked": "the host took you out of the room",
	"port_taken": "another program on this computer is using the game's port",
	"lan_unreachable": "no game answers there with that code",
	"lan_lost": "the connection to the host broke",

	"late_start": "the server could not be reached when this run began, so it is not on the board",
	"wrong_day": "this daily run belongs to another day",
	"bad_setup": "the server knows no run like this one. the game or the server needs an update",
	"impossible": "the server turned this run down: its rooms and times do not add up",
	"run_over": "the server had closed this run already",
	"room_changed": "the server heard two different things about one room",
	"abandoned": "you left this run before its end",
	"chosen_seed": "a run on a seed you picked does not go on the board",
	"unclaimed": "claim a name under settings, online, and your runs go on the board",
}


static func say(why: String) -> String:
	# "version 1.4.0": the one the host plays
	if why.begins_with("version "):
		return Words.of("the host plays version %s and you have %s. you both need the same one") % [why.get_slice(" ", 1), RelayPeer.game_version()]
	if SENTENCES.has(why):
		return Words.of(SENTENCES[why])
	return Words.of("the server said no (%s)") % why
