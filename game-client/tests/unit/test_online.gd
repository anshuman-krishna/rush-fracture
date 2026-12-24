extends "res://tests/unit/test_case.gd"

# the game's side of its server: addresses, names and the words for what can
# go wrong. the server in here is a stand-in; run_server.gd plays against the
# real one.

const HttpStub: Script = preload("res://tests/unit/http_stub.gd")
const API: String = "res://../backend/internal/api/api.go"
const RELAY: String = "res://../backend/internal/relay/protocol.go"
const SECRET: String = "rfp_AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA-_AA"
const OTHER_SECRET: String = "rfp_BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB"

var _stub: Node
var _said: PackedStringArray = PackedStringArray()


func before_each() -> void:
	_stub = HttpStub.new()
	tree().root.add_child(_stub)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(OnlineAccount.save_path))


func after_each() -> void:
	_stub.queue_free()


func _source(path: String) -> String:
	return FileAccess.get_file_as_string(ProjectSettings.globalize_path(path))


func test_there_are_words_for_everything_the_server_says() -> void:
	var codes: RegEx = RegEx.create_from_string("problem\\{http\\.Status\\w+, \"(\\w+)\"\\}")
	var reasons: RegEx = RegEx.create_from_string("(?m)^\\twhy\\w+\\s*= \"(\\w+)\"")
	var said: PackedStringArray = PackedStringArray()
	for found: RegExMatch in codes.search_all(_source(API)) + reasons.search_all(_source(RELAY)):
		said.append(found.get_string(1))
	check(said.size() > 25, "found the server's words: %s" % said)
	for why: String in said:
		check(OnlineWords.SENTENCES.has(why), "there is a sentence for %s" % why)
	check(OnlineWords.say("version 9.8.7").contains("9.8.7"), "which version the host has")
	check(OnlineWords.say("a_new_one").contains("a_new_one"), "a word from a newer server is at least passed on")


func test_addresses() -> void:
	var cases: Dictionary = {
		"": "", "  ": "", "https://": "", "ftp://a.example": "", "a b": "", "http:///x": "",
		"play.example.com": "https://play.example.com",
		" play.example.com/ ": "https://play.example.com",
		"HTTPS://play.example.com:8443//": "https://play.example.com:8443",
		"http://play.example.com": "http://play.example.com",
		"play.example.com/fracture": "https://play.example.com/fracture",
		"localhost:8080": "http://localhost:8080",
		"192.168.1.4:8080": "http://192.168.1.4:8080",
		"172.20.0.2": "http://172.20.0.2", "172.32.0.2": "https://172.32.0.2",
		"10.0.0.1": "http://10.0.0.1", "11.0.0.1": "https://11.0.0.1",
		"living-room:8080": "http://living-room:8080", "pi.local": "http://pi.local",
		"[::1]:8080": "http://[::1]:8080", "[2001:db8::1]:8080": "https://[2001:db8::1]:8080",
	}
	for typed: String in cases:
		eq(ServerAddress.parse(typed), cases[typed], "typed \"%s\"" % typed)
	var a: ServerAddress = ServerAddress.new()
	a.base = "https://play.example.com"
	eq(a.websocket("/relay"), "wss://play.example.com/relay", "encrypted there, encrypted here")
	check(not a.is_readable_on_the_way(), "https is not readable on the way")
	a.base = "http://192.168.1.4:8080"
	eq(a.websocket("/relay"), "ws://192.168.1.4:8080/relay", "without")
	check(not a.is_readable_on_the_way(), "a home network is not worth a warning")
	a.base = "http://play.example.com"
	check(a.is_readable_on_the_way(), "http across the internet is")


func test_what_is_sent_with_every_question() -> void:
	var a: ServerAddress = ServerAddress.new()
	eq(a.headers(), PackedStringArray(), "nothing to say")
	a.key = "k"
	a.secret = SECRET
	eq(a.headers(), PackedStringArray(["X-API-Key: k", "Authorization: Bearer " + SECRET]), "key and secret")


func test_names_are_one_line_and_not_too_long() -> void:
	eq(OnlineAccount.clean_name("  mag\npie\t "), "magpie", "control characters")
	eq(OnlineAccount.clean_name("x".repeat(50)).length(), OnlineAccount.MAX_NAME, "length")
	eq(OnlineAccount.clean_name("Ворон"), "Ворон", "other alphabets")
	check(OnlineAccount.is_secret(SECRET), "a secret")
	for bad: String in ["", "rfp_", "rfp_short", SECRET.replace("rfp_", "rfr_"), SECRET + "\r\nX: y", SECRET.repeat(3)]:
		check(not OnlineAccount.is_secret(bad), "not a secret: %s" % bad.c_escape())


func _account(at: String = _stub.address()) -> OnlineAccount:
	var account: OnlineAccount = OnlineAccount.at(at)
	account.answered.connect(func(why: String) -> void: _said.append(why))
	return account


func test_a_name_is_claimed_kept_changed_and_removed() -> void:
	var account: OnlineAccount = _account()
	check(not account.exists(), "nobody yet")
	_stub.answers = [
		[409, {"error": "name_taken"}],
		[201, {"name": "magpie", "secret": SECRET}],
		[200, {"name": "rook"}],
		[503, {"error": "busy"}],
		[204, {}],
	]
	await account.claim("the key", "rook")
	check(not account.exists(), "still nobody")
	await account.claim("the key", "magpie")
	eq(_stub.asked[1].path, "/api/players", "where to ask")
	eq(_stub.asked[1].body, {"name": "magpie"}, "what for")
	eq(_stub.asked[1].headers.get("x-api-key"), "the key", "with the server's key")
	check(not _stub.asked[1].headers.has("authorization"), "with no secret, there is none")
	eq([account.name, account.secret], ["magpie", SECRET], "ours now")

	account = _account()
	eq([account.name, account.secret], ["magpie", SECRET], "still ours after a restart")
	check(not _account("https://play.example.com").exists(), "but not on another server")
	await account.rename("the key", "rook")
	eq(_stub.asked[2].method, "PATCH", "a change")
	eq(_stub.asked[2].headers.get("authorization"), "Bearer " + SECRET, "with the secret this time")
	eq(_account().name, "rook", "the new name is kept")

	await account.remove("the key")
	check(_account().exists(), "nothing is forgotten when the server did not do it")
	await account.remove("the key")
	eq(_stub.asked[4].method, "DELETE", "a removal")
	check(not account.exists() and not _account().exists(), "gone here too")
	eq(_said, PackedStringArray(["name_taken", "", "", "busy", ""]), "what the screen was told")


func test_an_old_player_asks_for_the_old_name() -> void:
	_stub.answers = [[201, {"name": "old rook", "secret": SECRET}]]
	var account: OnlineAccount = _account()
	await account.claim("", "rook", "0fd1599bee7bbcddc876e9166ce45529")
	eq(_stub.asked[0].body, {"name": "rook", "old_id": "0fd1599bee7bbcddc876e9166ce45529"}, "with the old id")
	eq(_account().name, "old rook", "the name the server gave")


func test_looking_up_only_brings_news() -> void:
	_stub.answers = [
		[201, {"name": "magpie", "secret": SECRET}],
		[200, {"name": "magpie"}], null, [200, {"name": "corvid"}], [401, {"error": "unknown_player"}],
	]
	var account: OnlineAccount = _account()
	await account.claim("", "magpie")
	_said.clear()
	await account.look_up("")
	await account.look_up("")
	eq(_said, PackedStringArray(), "nothing new, and nobody there")
	await account.look_up("")
	eq(_account().name, "corvid", "somebody else changed it, with our secret on another machine")
	await account.look_up("")
	eq(_said, PackedStringArray(["", "unknown_player"]), "news")
	check(_account().exists(), "a server that forgot us may only have the wrong file open: the secret stays")


func test_a_recovery_code() -> void:
	var account: OnlineAccount = _account()
	_stub.answers = [[200, {"name": "magpie"}], [401, {"error": "unknown_player"}]]
	await account.use_code("", "my dog's name")
	eq(_stub.asked.size(), 0, "what cannot be a code is not sent to anybody")
	await account.use_code("", SECRET)
	eq(_stub.asked[0].headers.get("authorization"), "Bearer " + SECRET, "is this somebody")
	eq([_account().name, _account().secret], ["magpie", SECRET], "it is, and it is us now")
	await account.use_code("", OTHER_SECRET)
	eq(_account().secret, SECRET, "a wrong code changes nothing")
	eq(_said, PackedStringArray(["bad_code", "", "bad_code"]), "what the screen was told")


func test_answers_that_make_no_sense() -> void:
	var answers: Array = [
		[201, {"name": "x", "secret": "short"}], [201, {}], [200, {"hello": "world"}], [404, {}],
		[302, {}], [502, {}], null, [500, {"error": 7}],
	]
	_stub.answers = answers.duplicate()
	var account: OnlineAccount = _account()
	for i: int in answers.size():
		await account.claim("", "rook")
	check(not account.exists(), "none of these is a name")
	eq(_said, PackedStringArray(["not_a_server", "not_a_server", "not_a_server", "not_a_server",
			"moved", "unreachable", "unreachable", "unreachable"]), "what the screen was told")


func test_a_name_that_cannot_be_written_down() -> void:
	var path: String = OnlineAccount.save_path
	OnlineAccount.save_path = "user://no such folder/online.cfg"
	expected_errors = ["save write failed"]
	_stub.answers = [[201, {"name": "magpie", "secret": SECRET}]]
	var account: OnlineAccount = _account()
	await account.claim("", "magpie")
	OnlineAccount.save_path = path
	eq(_said, PackedStringArray(["not_saved"]), "the player has to know")
	eq(account.secret, SECRET, "and can still copy the code")


func test_the_settings_of_older_versions_still_count() -> void:
	var file: ConfigFile = ConfigFile.new()
	file.set_value("online", "url", "192.168.1.4:8080")
	file.set_value("online", "key", "the key")
	file.set_value("online", "name", "rook")
	file.set_value("online", "user_id", "0fd1599bee7bbcddc876e9166ce45529")
	file.set_value("online", "user_for", "http://192.168.1.4:8080|rook")
	file.save(GameSettings.save_path)
	GameSettings.load_settings().save()
	var settings: GameSettings = GameSettings.load_settings()
	eq([settings.server_url, settings.server_key, settings.player_name], ["192.168.1.4:8080", "the key", "rook"], "the server and the name")
	eq(settings.old_player_id, "0fd1599bee7bbcddc876e9166ce45529", "who the first server took us for")
	eq(settings.old_player_at, "http://192.168.1.4:8080|rook", "and where")
	GameSettings.new().save()
