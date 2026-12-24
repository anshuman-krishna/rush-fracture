extends SceneTree

# the game's side of its server against a real one: names, a run on the board
# and rooms. the server has to be new, nobody may have a name on it yet.
#
#   godot --headless --path game-client -s res://tests/run_server.gd -- --server=127.0.0.1:8080 --key=...
#
# or, against a server that was started on a file of the first version, a
# player of that time comes back:
#   --old=ID --old-name=NAME --old-score=SCORE (their best sprint)

const TestCase: Script = preload("res://tests/unit/test_case.gd")

var _opts: Dictionary = {}
var _address: String = ""
var _key: String = ""
var _t: RefCounted = TestCase.new()
var _answer: Array[String] = []
var _files: PackedStringArray = PackedStringArray()


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		_opts[arg.trim_prefix("--").get_slice("=", 0)] = arg.get_slice("=", 1)
	_address = ServerAddress.parse(String(_opts.get("server", "127.0.0.1:8080")))
	_key = String(_opts.get("key", ""))
	_run.call_deferred()


func _run() -> void:
	if _opts.has("old"):
		await _an_old_player()
	else:
		await _names()
		await _a_run()
		await _rooms()
	for file: String in _files:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	for message: String in _t.failures:
		print("[server] FAIL %s" % message)
	print("[server] %d checks, %d failed" % [_t.checks, _t.failures.size()])
	print("[server] %s" % ("PASS" if _t.failures.is_empty() else "FAIL"))
	quit(0 if _t.failures.is_empty() else 1)


# --- names ------------------------------------------------------------------------

## a computer has a file with its names. this looks into the one of `machine`.
func _on(machine: String) -> OnlineAccount:
	OnlineAccount.save_path = "user://run_server_%s.cfg" % machine
	for file: String in [OnlineAccount.save_path, OnlineAccount.save_path + ".bak"]:
		if not _files.has(file):
			_files.append(file)
			DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	var account: OnlineAccount = OnlineAccount.at(_address)
	account.answered.connect(func(why: String) -> void: _answer.append(why))
	return account


func _said(why: String, what: String) -> void:
	_t.eq(_answer, [why] as Array[String], what)
	_answer.clear()


func _names() -> void:
	var a: OnlineAccount = _on("a")
	await a.claim(_key, "magpie")
	_said("", "claiming a free name")
	_t.eq(a.name, "magpie", "the name")

	var b: OnlineAccount = _on("b")
	await b.claim("not the key", "rook")
	_said("wrong_key" if not _key.is_empty() else "", "the server's key")
	await b.claim(_key, "MagP1e")
	_said("name_taken", "a name that reads the same")
	await b.claim(_key, "rook")
	_said("", "another one")
	await b.rename(_key, "magpie")
	_said("name_taken", "changing to somebody's name")

	a = _on("a")
	await a.rename(_key, "corvid")
	_said("", "changing to a free name")
	_t.eq(_on("a").name, "corvid", "the new name is in the file")

	var c: OnlineAccount = _on("c")
	await c.use_code(_key, b.secret)
	_said("", "a recovery code on another computer")
	_t.eq(c.name, "rook", "whose it was")
	await c.remove(_key)
	_said("", "removing a name")
	b = _on("b")
	await b.look_up(_key)
	_said("unknown_player", "the first computer hears that it is gone")
	await b.claim(_key, "rook")
	_said("", "and anybody can have it now")


func _an_old_player() -> void:
	var old_id: String = _opts.old
	var old_name: String = _opts["old-name"]
	var stranger: OnlineAccount = _on("a")
	await stranger.claim(_key, old_name)
	_said("name_taken", "a stranger wants a name that has scores")
	var back: OnlineAccount = _on("b")
	await back.claim(_key, "somebody new", old_id)
	_said("", "whoever has the old id gets in")
	_t.eq(back.name, old_name, "under the old name")
	await _on("c").claim(_key, old_name, old_id)
	_said("name_taken", "but only once")

	OnlineAccount.save_path = "user://run_server_b.cfg"
	var board: ServerClient.Reply = await _ask("/api/leaderboard?mode=sprint")
	var you: Variant = board.json.get("you")
	if _t.check(you is Dictionary, "they are on the board: %s" % board.json):
		_t.eq([you.name, int(you.score), you.checked], [old_name, int(_opts["old-score"]), false], "with their old score, marked as unchecked")


# --- a run ------------------------------------------------------------------------

func _server() -> ServerAddress:
	var server: ServerAddress = ServerAddress.new()
	var account: OnlineAccount = OnlineAccount.at(_address)
	server.base = _address
	server.key = _key
	server.name = account.name
	server.secret = account.secret
	return server


func _ask(path: String) -> ServerClient.Reply:
	return await ServerClient.ask(_server(), HTTPClient.METHOD_GET, path)


## walks through a sprint without a game around it, at the pace of a very good player.
func _sprint(room_seconds: float, kills_a_room: int) -> RunReporter.Report:
	var cfg: Dictionary = {"mode": RunData.MODE_SPRINT, "seed": 4242, "players": 1}
	var run: RunManager = RunManager.new()
	root.add_child(run)
	var reporter: RunReporter = RunReporter.shared(self)
	reporter.follow(run, cfg, _server(), func() -> int: return 3)
	run.start_run(cfg)
	while run.is_active:
		var room: RunData.RoomData = run.data.current_room()
		await create_timer(room_seconds * (2.0 if room.is_boss() else 1.0)).timeout
		for i: int in 0 if room.is_peaceful() else kills_a_room:
			run.register_kill()
		run.on_room_enemies_cleared()
		run.advance_to_next_room()
	while reporter.current.state == RunReporter.Report.State.OPEN:
		await process_frame
	run.queue_free()
	return reporter.current


func _a_run() -> void:
	_on("a")
	var report: RunReporter.Report = await _sprint(1.5, 4)
	_t.eq([report.state, report.why], [RunReporter.Report.State.COUNTED, ""], "a run that can have happened counts")
	_t.eq(report.score, report.data.score(3), "the server and the game work out the same score")
	_t.eq(report.best.get("name"), "corvid", "under the claimed name")
	var board: ServerClient.Reply = await _ask("/api/leaderboard?mode=sprint")
	var you: Variant = board.json.get("you")
	if _t.check(you is Dictionary, "it is on the board: %s" % board.json):
		_t.eq([you.name, int(you.score), int(you.rank), you.checked], ["corvid", report.score, 1, true], "the row")

	_t.eq((await _sprint(0.2, 4)).why, "impossible", "six rooms in a second")
	_t.eq((await _sprint(1.5, 200)).why, "impossible", "a thousand kills in ten")
	board = await _ask("/api/leaderboard?mode=sprint")
	_t.eq(int(board.json.you.score), report.score, "neither is on the board")


# --- rooms ------------------------------------------------------------------------

## one more game in this process, with its own idea of who is connected.
func _game(called: String) -> NetworkManager:
	var branch: Node = Node.new()
	branch.name = called
	root.add_child(branch)
	set_multiplayer(MultiplayerAPI.create_default_interface(), branch.get_path())
	var net: NetworkManager = NetworkManager.new()
	net.name = "NetworkManager"
	branch.add_child(net)
	return net


func _until(done: Callable, what: String) -> bool:
	var give_up: int = Time.get_ticks_msec() + 15000
	while not done.call() and Time.get_ticks_msec() < give_up:
		await process_frame
	return _t.check(done.call(), "still waiting for %s" % what)


func _refused(net: NetworkManager, why: String, what: String) -> void:
	await _until(func() -> bool: return net.state == NetworkManager.State.OFFLINE, what)
	_t.eq(net.last_error, OnlineWords.say(why), what)


func _rooms() -> void:
	var host: NetworkManager = _game("host")
	var guest: NetworkManager = _game("guest")
	var late: NetworkManager = _game("late")
	_on("a")
	var corvid: ServerAddress = _server()
	_on("b")
	var rook: ServerAddress = _server()
	var nobody: ServerAddress = ServerAddress.new()
	nobody.base = _address
	nobody.key = _key
	var about: Dictionary = {"together": "race", "mode": "sprint", "difficulty": "standard", "ascension": 0}

	guest.join_online(rook, "ZZZZZZ")
	await _refused(guest, "no_room", "a code nobody gave out")
	if not _key.is_empty():
		nobody.key = "not the key"
		guest.join_online(nobody, "ZZZZZZ")
		await _refused(guest, "wrong_key", "the wrong key for the server")
		nobody.key = _key
	host.host_online(nobody, true, about)
	await _refused(host, "no_name", "a public room under no name")

	host.host_online(corvid, true, about)
	if not await _until(host.is_host, "a room"):
		return
	var list: ServerClient.Reply = await _ask("/api/rooms")
	var room: Dictionary = list.json.get("rooms", [{}])[0]
	_t.eq([room.get("code"), room.get("host"), room.get("together"), room.get("mode"), room.get("players")],
			[host.room_code, "corvid", "race", "sprint", 1.0], "the room is in the list")
	host.advertise(false, about)
	await create_timer(0.5).timeout
	list = await _ask("/api/rooms")
	_t.eq(list.json.get("rooms"), [], "and out of it when the host changes their mind")

	guest.join_online(rook, host.room_code)
	await _until(func() -> bool: return guest.is_online() and host.connected_peers.size() == 2 and guest.names.size() == 2, "a guest")
	_t.eq([host.name_of(guest.local_peer_id), guest.name_of(1)], ["rook", "corvid"], "they know each other's proven names")

	host.multiplayer.multiplayer_peer.refuse_new_connections = true
	late.join_online(nobody, host.room_code)
	await _refused(late, "started", "somebody too late")
	host.multiplayer.multiplayer_peer.refuse_new_connections = false
	late.join_online(nobody, host.room_code)
	await _until(func() -> bool: return late.is_online() and guest.names.size() == 3, "somebody without a name")
	_t.eq(guest.name_of(late.local_peer_id), "player 3", "what they are called")
	host.multiplayer.multiplayer_peer.disconnect_peer(late.local_peer_id)
	await _refused(late, "kicked", "being sent away")

	host.disconnect_game()
	await _refused(guest, "host_left", "the host leaving")
