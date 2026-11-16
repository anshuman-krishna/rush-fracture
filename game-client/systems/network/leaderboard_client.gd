class_name LeaderboardClient
extends Node

# talks to the optional backend in backend/ (see the readme): sends a finished
# run's score and reads the board back. nothing is sent anywhere until the
# player types a server address and a name under settings, online.
#
# the score is worked out here from the run, the same way for everyone. it is
# not anti-cheat: a modified client can send what it likes, and the server
# only checks that the numbers are within sane bounds.

signal submitted(ok: bool, message: String)
signal board_loaded(rows: Array, error: String)

const TIMEOUT: float = 8.0
const MAX_TAGS_LEN: int = 512
const NODE_NAME: String = "Leaderboard"

## sends still on their way
var pending: int = 0


## the one sender, kept on the tree root so a run restarted straight from the
## summary does not cut off the score it is still sending.
static func shared(tree: SceneTree) -> LeaderboardClient:
	var client: LeaderboardClient = tree.root.get_node_or_null(NODE_NAME) as LeaderboardClient
	if client:
		return client
	client = LeaderboardClient.new()
	client.name = NODE_NAME
	tree.root.add_child(client)
	client.submitted.connect(client._report)
	return client


## says how a send went, on whichever summary screen is up now.
func _report(ok: bool, message: String) -> void:
	print("[online] %s: %s" % ["sent" if ok else "not sent", message])
	var gm: Node = Game.manager()
	if gm and is_instance_valid(gm.get("summary_ui")) and gm.summary_ui.has_method("set_online_status"):
		gm.summary_ui.set_online_status(message, ok)


## a run's leaderboard score. rooms, kills, bosses and the best combo count;
## a finished run adds a bonus that grows the faster it was; ascension and
## the difficulty dial scale the lot.
static func score(data: RunData, best_combo: int) -> int:
	if data == null:
		return 0
	var s: float = float(data.rooms_cleared) * 100.0 + float(data.total_enemies_killed) * 10.0
	s += float(data.bosses_defeated) * 500.0 + float(maxi(0, best_combo)) * 5.0
	if data.status == RunData.RunStatus.COMPLETED:
		s += 1000.0 + maxf(0.0, 900.0 - data.elapsed_time) * 2.0
	s *= 1.0 + 0.1 * float(maxi(0, data.ascension))
	s *= Difficulty.value(data.difficulty, "shards")
	return clampi(int(round(s)), 0, 1_000_000_000)


## what POST /api/runs/{id}/end takes, from a finished run.
static func run_payload(data: RunData, best_combo: int, weapon: String = "") -> Dictionary:
	var mutations: PackedStringArray = PackedStringArray()
	for m: Dictionary in data.chosen_mutations:
		mutations.append(String(m.get("id", m.get("name", ""))))
	return {
		"score": score(data, best_combo),
		"level": clampi(data.rooms_cleared, 0, 1000),
		"enemies_killed": clampi(data.total_enemies_killed, 0, 1_000_000),
		"duration": clampi(int(data.elapsed_time), 0, 86400),
		"best_combo": clampi(best_combo, 0, 100_000),
		"weapon_used": weapon.left(64),
		"mutations": ",".join(mutations).left(MAX_TAGS_LEN),
		"run_tags": ",".join(data.run_tags).left(MAX_TAGS_LEN),
		"mode": board_mode(data),
		"boss_encountered": data.bosses_defeated > 0,
		"boss_defeated": data.bosses_defeated > 0,
	}


## which board a run goes on: its mode, except that a boss rush with a
## hand-picked lineup has a board of its own, apart from the full roster.
static func board_mode(data: RunData) -> String:
	var mode: String = String(data.mode).to_lower()
	if data.mode == RunData.MODE_BOSS_RUSH and not data.metadata.get("rush_full", true):
		mode = "boss_rush_custom"
	return mode.left(64)


## the server address as typed, made into a base url: "" when it is empty,
## http:// added when no scheme was given, no trailing slash.
static func base_url(raw: String) -> String:
	var s: String = raw.strip_edges()
	if s.is_empty():
		return ""
	if not s.begins_with("http://") and not s.begins_with("https://"):
		s = "http://" + s
	while s.ends_with("/"):
		s = s.left(s.length() - 1)
	return s


## the name shown on the board: trimmed, no control characters, 32 at most.
static func clean_name(raw: String) -> String:
	var out: String = ""
	for i: int in raw.length():
		var c: int = raw.unicode_at(i)
		if c >= 32 and c != 127:
			out += raw[i]
	return out.strip_edges().left(32)


static func is_configured(settings: GameSettings) -> bool:
	return settings != null and not base_url(settings.leaderboard_url).is_empty() and not clean_name(settings.leaderboard_name).is_empty()


## sends one finished run. emits `submitted` when it is done either way.
func submit(settings: GameSettings, data: RunData, best_combo: int, weapon: String = "") -> void:
	if not is_configured(settings) or data == null:
		return
	pending += 1
	await _send(settings, data, best_combo, weapon)
	pending -= 1


func _send(settings: GameSettings, data: RunData, best_combo: int, weapon: String) -> void:
	var base: String = base_url(settings.leaderboard_url)
	var key: String = settings.leaderboard_key.strip_edges()
	var name: String = clean_name(settings.leaderboard_name)
	# the server knows a player by id. one is kept per server and name
	var owner: String = "%s|%s" % [base, name]
	var user_id: String = settings.leaderboard_user_id if settings.leaderboard_user_for == owner else ""
	if user_id.is_empty():
		var made: Dictionary = await _request(base + "/api/users", HTTPClient.METHOD_POST, {"username": name}, key)
		if made.code == 409:
			submitted.emit(false, "the name \"%s\" is taken on that server; pick another in settings" % name)
			return
		if made.code != 201 or not made.json is Dictionary:
			submitted.emit(false, _why(made))
			return
		user_id = String(made.json.get("id", ""))
		settings.leaderboard_user_id = user_id
		settings.leaderboard_user_for = owner
		settings.save()
	var started: Dictionary = await _request(base + "/api/runs/start", HTTPClient.METHOD_POST, {"user_id": user_id}, key)
	if started.code == 404:
		# the server forgot this player (a fresh database): make them again next time
		settings.leaderboard_user_id = ""
		settings.leaderboard_user_for = ""
		settings.save()
		submitted.emit(false, "the server did not know this player; it will next run")
		return
	if started.code != 201 or not started.json is Dictionary:
		submitted.emit(false, _why(started))
		return
	var run_id: String = String(started.json.get("id", ""))
	var ended: Dictionary = await _request(base + "/api/runs/%s/end" % run_id.uri_encode(), HTTPClient.METHOD_POST, run_payload(data, best_combo, weapon), key)
	if ended.code != 200:
		submitted.emit(false, _why(ended))
		return
	submitted.emit(true, "score %d sent to the leaderboard" % score(data, best_combo))


## reads the board for a mode ("" for every mode). emits `board_loaded`.
func fetch(settings: GameSettings, mode: String = "", limit: int = 10) -> void:
	var base: String = base_url(settings.leaderboard_url if settings else "")
	if base.is_empty():
		board_loaded.emit([], "no server set: add one under settings, online")
		return
	var url: String = "%s/api/leaderboard?limit=%d" % [base, clampi(limit, 1, 100)]
	if not mode.is_empty():
		url += "&mode=" + mode.uri_encode()
	var got: Dictionary = await _request(url, HTTPClient.METHOD_GET, null, settings.leaderboard_key.strip_edges())
	if got.code != 200 or not got.json is Array:
		board_loaded.emit([], _why(got))
		return
	board_loaded.emit(got.json, "")


func _why(reply: Dictionary) -> String:
	match int(reply.code):
		0: return "could not reach the server (%s)" % String(reply.get("error", "no answer"))
		401: return "the server wants a different key"
		429: return "the server says slow down; try again in a minute"
	return "the server answered %d" % int(reply.code)


## one request. returns {code (0 when nothing came back), json, text, error}.
func _request(url: String, method: HTTPClient.Method, body: Variant, key: String) -> Dictionary:
	var http: HTTPRequest = HTTPRequest.new()
	http.timeout = TIMEOUT
	add_child(http)
	var headers: PackedStringArray = PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
	if not key.is_empty():
		headers.append("X-API-Key: " + key)
	var err: Error = http.request(url, headers, method, JSON.stringify(body) if body != null else "")
	if err != OK:
		http.queue_free()
		return {"code": 0, "json": null, "text": "", "error": error_string(err)}
	var res: Array = await http.request_completed
	http.queue_free()
	var text: String = (res[3] as PackedByteArray).get_string_from_utf8()
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS:
		return {"code": 0, "json": null, "text": text, "error": "result %d" % int(res[0])}
	return {"code": int(res[1]), "json": JSON.parse_string(text) if not text.is_empty() else null, "text": text, "error": ""}
