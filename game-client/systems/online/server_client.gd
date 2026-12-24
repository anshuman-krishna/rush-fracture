class_name ServerClient
extends RefCounted

# asks the game's server something over http.

const TIMEOUT: float = 10.0
const MAX_ANSWER: int = 256 * 1024


class Reply extends RefCounted:
	## "" when it worked, or one word for why not. OnlineWords has the sentence
	var why: String = ""
	var json: Dictionary = {}
	var ok: bool:
		get:
			return why.is_empty()

	## whether the same question may well be answered a little later
	func may_work_later() -> bool:
		return why in ["unreachable", "slow_down", "busy", "broken"]


## the token is the player's secret unless another one is given. with an
## asker, the question dies with it, and whoever waits for this never hears.
static func ask(server: ServerAddress, method: HTTPClient.Method, path: String, body: Dictionary = {}, token: String = "", asker: Node = null) -> Reply:
	var as_who: ServerAddress = server
	if not token.is_empty():
		as_who = ServerAddress.new()
		as_who.key = server.key
		as_who.secret = token
	var headers: PackedStringArray = as_who.headers()
	headers.append("Content-Type: application/json")

	var http: HTTPRequest = HTTPRequest.new()
	http.process_mode = Node.PROCESS_MODE_ALWAYS
	http.timeout = TIMEOUT
	http.use_threads = true
	http.body_size_limit = MAX_ANSWER
	# the headers would follow a redirect, and the secret with them
	http.max_redirects = 0
	if asker:
		asker.add_child(http)
	else:
		# deferred: the root may be in the middle of setting up a scene
		(Engine.get_main_loop() as SceneTree).root.add_child.call_deferred(http)
		await http.ready
	var reply: Reply = Reply.new()
	if http.request(server.base + path, headers, method, "" if body.is_empty() else JSON.stringify(body)) != OK:
		http.queue_free()
		reply.why = "bad_address"
		return reply
	var got: Array = await http.request_completed
	http.queue_free()
	_read(reply, got[0], got[1], got[3])
	return reply


## a number out of an answer, which can hold anything.
static func number(value: Variant) -> int:
	return int(value) if value is float or value is int else 0


static func _read(reply: Reply, result: int, status: int, body: PackedByteArray) -> void:
	match result:
		HTTPRequest.RESULT_SUCCESS:
			pass
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			reply.why = "no_certificate"
			return
		HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED:
			reply.why = "moved"
			return
		_:
			reply.why = "unreachable"
			return
	var json: JSON = JSON.new()
	if not body.is_empty() and json.parse(body.get_string_from_utf8()) == OK and json.data is Dictionary:
		reply.json = json.data
	if status >= 200 and status < 300:
		if reply.json.is_empty() and status != 204:
			reply.why = "not_a_server"
	elif reply.json.get("error") is String:
		reply.why = reply.json.error
	elif status >= 500:
		reply.why = "unreachable" # a proxy, with nothing behind it
	elif status >= 300 and status < 400:
		reply.why = "moved"
	else:
		reply.why = "not_a_server"
