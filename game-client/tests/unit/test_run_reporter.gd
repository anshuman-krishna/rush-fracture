extends "res://tests/unit/test_case.gd"

# how a run is told to the server while it is played, against a stand-in.

const HttpStub: Script = preload("res://tests/unit/http_stub.gd")

var _stub: Node
var _reporter: RunReporter
var _run: RunManager
var _server: ServerAddress


func before_each() -> void:
	_stub = HttpStub.new()
	tree().root.add_child(_stub)
	_reporter = RunReporter.new()
	tree().root.add_child(_reporter)
	# not in the tree, so its clock only moves when a test moves it
	_run = RunManager.new()
	_server = ServerAddress.new()
	_server.base = _stub.address()
	_server.secret = "rfp_secret"


func after_each() -> void:
	_run.free()
	_reporter.queue_free()
	_stub.queue_free()


func _start(cfg: Dictionary = {}) -> RunReporter.Report:
	cfg.merge({"mode": RunData.MODE_SPRINT, "seed": 99, "players": 1})
	var rooms: Array[RunData.RoomData] = []
	for type: RoomDefinitions.RoomType in [RoomDefinitions.RoomType.COMBAT, RoomDefinitions.RoomType.BOSS]:
		var room: RunData.RoomData = RunData.RoomData.new()
		room.type = type
		rooms.append(room)
	_reporter.follow(_run, cfg, _server, func() -> int: return 7)
	_run.start_run_with_sequence(rooms, cfg)
	return _reporter.current


func _clear_room(at: float, kills: int) -> void:
	for i: int in kills:
		_run.register_kill()
	_run.data.elapsed_time = at
	_run.on_room_enemies_cleared()


func _play() -> void:
	_clear_room(12.5, 9)
	_run.advance_to_next_room()
	_clear_room(30.0, 1)
	_run.advance_to_next_room()


func _until(done: Callable) -> void:
	var give_up: int = Time.get_ticks_msec() + 30000
	while not done.call() and Time.get_ticks_msec() < give_up:
		await tree().process_frame
	check(done.call(), "it did not take forever")


func _settled(report: RunReporter.Report) -> void:
	await _until(func() -> bool: return report.state != RunReporter.Report.State.OPEN)


func _paths() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for one: Dictionary in _stub.asked:
		out.append(String(one.path).trim_prefix("/api/"))
	return out


func _sent(index: int, expected: Dictionary) -> void:
	eq(_stub.asked[index].body, JSON.parse_string(JSON.stringify(expected)), _stub.asked[index].path)


func test_a_run_from_its_start_to_the_board() -> void:
	_stub.answers = [[201, {"token": "rfr_one"}], [204, {}], [204, {}],
			[200, {"score": 1234, "best": {"rank": 3, "score": 1500, "checked": true}}]]
	var report: RunReporter.Report = _start({"difficulty": "brutal", "ascension": 2, "players": 2})
	check(report.sentence().contains("asking the board"), "nothing is certain yet")
	_play()
	await _settled(report)
	if not eq(_paths(), PackedStringArray(["runs", "runs/rooms", "runs/rooms", "runs/finish"]), "in this order"):
		return
	_sent(0, {"mode": "sprint", "seed": 99, "difficulty": String(_run.data.difficulty), "ascension": 2, "players": 2, "fights": 0, "elapsed_ms": 0})
	_sent(1, {"index": 0, "kind": "combat", "took_ms": 12500, "at_ms": 12500, "kills": 9})
	_sent(2, {"index": 1, "kind": "boss", "took_ms": 17500, "at_ms": 30000, "kills": 1})
	_sent(3, {"completed": true, "time_ms": 30000, "kills": 10, "best_combo": 7})
	eq(_stub.asked[0].headers.get("authorization"), "Bearer rfp_secret", "the player begins it")
	eq(_stub.asked[3].headers.get("authorization"), "Bearer rfr_one", "the run's own token goes with the rest")
	eq(report.state, RunReporter.Report.State.COUNTED, "it is on the board")
	eq(report.sentence(), "1234 points. your best is still 1500, number 3 on the sprint board for teams", "what the summary says")


func test_it_tries_again_and_keeps_the_order() -> void:
	_stub.answers = [[503, {"error": "busy"}], [201, {"token": "rfr_one"}], null, [204, {}], [204, {}], [200, {"score": 5}]]
	var report: RunReporter.Report = _start()
	await _until(func() -> bool: return not report.token.is_empty())
	_play()
	await _settled(report)
	eq(_paths(), PackedStringArray(["runs", "runs", "runs/rooms", "runs/rooms", "runs/rooms", "runs/finish"]), "two of them twice")
	eq(_stub.asked[2].body, _stub.asked[3].body, "word for word the same")
	eq(report.sentence(), "5 points", "no place, no claim about one")


func test_the_player_reads_that_it_is_held_up() -> void:
	_stub.answers = [[201, {"token": "rfr_one"}], [204, {}], [204, {}], [503, {"error": "busy"}], null, [200, {"score": 5}]]
	var report: RunReporter.Report = _start()
	var read: PackedStringArray = PackedStringArray()
	report.changed.connect(func() -> void: read.append(report.sentence().get_slice(". ", 1)))
	_play()
	await _settled(report)
	eq(read, PackedStringArray(["the server cannot take them right now, trying again", "the server does not answer, trying again",
			"asking the board for your place", "5 points"]), "one line after the other")


func test_a_run_the_server_turns_down() -> void:
	_stub.answers = [[201, {"token": "rfr_one"}], [422, {"error": "impossible"}]]
	var report: RunReporter.Report = _start()
	_play()
	await _settled(report)
	eq(report.why, "impossible", "why")
	eq(report.sentence(), OnlineWords.say("impossible"), "in words")
	check(not report.is_by_choice(), "that is worth a second look")
	for i: int in 10:
		await tree().process_frame
	eq(_paths(), PackedStringArray(["runs", "runs/rooms"]), "and it hears no more of that run")


func test_a_server_that_was_away_for_too_long() -> void:
	_stub.answers = [null]
	var report: RunReporter.Report = _start()
	await _until(func() -> bool: return _stub.asked.size() == 1)
	_run.data.elapsed_time = 16.0
	await _settled(report)
	eq(report.why, "late_start", "it could not check the first rooms any more")
	eq(_stub.asked.size(), 1, "so it is not even asked")


func test_leaving_a_run_and_starting_the_next() -> void:
	_stub.answers = [[201, {"token": "rfr_one"}], [201, {"token": "rfr_two"}], [204, {}], [204, {}], [200, {"score": 5}]]
	var left: RunReporter.Report = _start()
	var kept: RunReporter.Report = _start()
	eq(left.why, "abandoned", "nobody finishes that one")
	await _until(func() -> bool: return not kept.token.is_empty())
	_play()
	await _settled(kept)
	eq(kept.state, RunReporter.Report.State.COUNTED, "the second one counts")
	eq(_stub.asked[-1].headers.get("authorization"), "Bearer rfr_two", "under its own token")


func test_the_next_run_does_not_cut_off_the_end_of_the_last() -> void:
	_stub.answers = [[201, {"token": "rfr_one"}], [204, {}], [204, {}], [200, {"score": 5}], [201, {"token": "rfr_two"}]]
	var first: RunReporter.Report = _start()
	_play()
	var second: RunReporter.Report = _start()
	await _settled(first)
	eq(first.state, RunReporter.Report.State.COUNTED, "the first is counted")
	await _until(func() -> bool: return second.token == "rfr_two")


func test_runs_that_are_nobodys_business() -> void:
	eq(_start({"mode": RunData.MODE_VERSUS}), null, "a match between players has no board")
	eq(_start({"chosen_seed": true}).why, "chosen_seed", "a picked seed can be practised")
	_server.secret = ""
	eq(_start().why, "unclaimed", "no name, no row")
	check(_reporter.current.is_by_choice(), "which is no fault")
	_server.base = ""
	eq(_start(), null, "no server")
	_play()
	for i: int in 10:
		await tree().process_frame
	eq(_paths(), PackedStringArray(), "nothing was sent")


func test_which_board() -> void:
	var data: RunData = RunData.new()
	data.mode = RunData.MODE_BOSS_RUSH
	eq(RunReporter.board_of(data), "boss_rush", "the whole roster")
	data.metadata["rush_full"] = false
	eq(RunReporter.board_of(data), "boss_rush_custom", "a picked lineup is kept apart")
	var seen: Dictionary = {}
	for mode: StringName in [&"standard", &"sprint", &"daily", &"boss_rush", &"boss_rush_custom", &"endless", &"hunt"]:
		var said: String = RunReporter.board_name(mode)
		check(said.contains("board") and not said.contains("the the") and not seen.has(said), said)
		seen[said] = true
