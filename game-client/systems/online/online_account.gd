class_name OnlineAccount
extends RefCounted

# who we are on a server: a name nobody else can use there, and the secret
# that proves it is ours. it is kept in a file of its own, so that sending
# somebody your settings does not send them your name with it, and resetting
# the settings does not lose it.

## the server has answered. "" when it did what was asked, else why not
signal answered(why: String)

const DEFAULT_PATH: String = "user://online.cfg"
const SECTION: String = "names"
const SECRET_PREFIX: String = "rfp_"
## what the server takes, see backend/internal/play/name.go
const MAX_NAME: int = 20

static var save_path: String = DEFAULT_PATH

## the server's address, and what our name there is filed under
var server: String = ""
var name: String = ""
var secret: String = ""


static func at(server_base: String) -> OnlineAccount:
	var a: OnlineAccount = OnlineAccount.new()
	a.server = server_base
	var file: ConfigFile = ConfigFile.new()
	if server_base.is_empty() or SaveUtil.load_with_backup(file, save_path) != OK:
		return a
	var saved: Variant = file.get_value(SECTION, server_base, {})
	if saved is Dictionary and is_secret(str(saved.get("secret", ""))):
		a.name = clean_name(str(saved.get("name", "")))
		a.secret = str(saved.secret)
	return a


static func is_secret(text: String) -> bool:
	return text.begins_with(SECRET_PREFIX) and text.length() > 40 and text.length() < 80 \
			and text.replace("-", "_").is_valid_ascii_identifier()


## a name as it can be shown: one line, no control characters, not too long.
static func clean_name(raw: String) -> String:
	var out: String = ""
	for i: int in raw.length():
		var c: int = raw.unicode_at(i)
		if c >= 32 and c != 127:
			out += raw[i]
	return out.strip_edges().left(MAX_NAME)


func exists() -> bool:
	return not secret.is_empty()


# what can be done with a name. each ends in `answered`. they run to the end
# even when the screen that asked is long gone: a secret that nobody is there
# to keep would take its name with it.

## takes a free name. old_id is what the first version of the server knew this
## player by: with it, the old name comes back and the wish is ignored.
func claim(key: String, wanted: String, old_id: String = "") -> void:
	var body: Dictionary = {"name": wanted}
	if not old_id.is_empty():
		body["old_id"] = old_id
	var reply: ServerClient.Reply = await _ask(key, HTTPClient.METHOD_POST, "/api/players", body)
	if reply.ok and not is_secret(str(reply.json.get("secret"))):
		reply.why = "not_a_server"
	_settle(reply.why, reply.json.get("name"), str(reply.json.get("secret")))


func rename(key: String, wanted: String) -> void:
	var reply: ServerClient.Reply = await _ask(key, HTTPClient.METHOD_PATCH, "/api/me", {"name": wanted})
	_settle(reply.why, reply.json.get("name"), secret)


## whether the server still knows us, and under this name. only news is news:
## `answered` stays silent when nothing has changed, or nobody is there.
func look_up(key: String) -> void:
	var reply: ServerClient.Reply = await _ask(key, HTTPClient.METHOD_GET, "/api/me")
	if reply.why == "unknown_player":
		answered.emit(reply.why)
	elif reply.ok and clean_name(str(reply.json.get("name"))) != name:
		_settle("", reply.json.get("name"), secret)


## gets a name back on another machine, with the secret copied from the first.
func use_code(key: String, code: String) -> void:
	if not is_secret(code):
		answered.emit("bad_code")
		return
	var reply: ServerClient.Reply = await _ask(key, HTTPClient.METHOD_GET, "/api/me", {}, code)
	_settle("bad_code" if reply.why == "unknown_player" else reply.why, reply.json.get("name"), code)


## takes the name, and every run under it, off the server.
func remove(key: String) -> void:
	var reply: ServerClient.Reply = await _ask(key, HTTPClient.METHOD_DELETE, "/api/me")
	# a server that does not know us has nothing left to remove
	_settle("" if reply.why == "unknown_player" else reply.why, "", "")


func _ask(key: String, method: HTTPClient.Method, path: String, body: Dictionary = {}, as_secret: String = secret) -> ServerClient.Reply:
	var to: ServerAddress = ServerAddress.new()
	to.base = server
	to.key = key
	to.secret = as_secret
	return await ServerClient.ask(to, method, path, body)


func _settle(why: String, new_name: Variant, new_secret: String) -> void:
	if why.is_empty():
		name = clean_name(str(new_name))
		secret = new_secret
		if _save() != OK:
			why = "not_saved"
	answered.emit(why)


func _save() -> Error:
	var file: ConfigFile = ConfigFile.new()
	SaveUtil.load_with_backup(file, save_path)
	if exists():
		file.set_value(SECTION, server, {"name": name, "secret": secret})
	elif file.has_section_key(SECTION, server):
		file.erase_section_key(SECTION, server)
	return SaveUtil.save_atomic(file, save_path)
