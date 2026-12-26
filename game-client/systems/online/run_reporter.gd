class_name RunReporter
extends Node

# tells the server about a run while it is played, so that it can be on the
# board: when it began, every room as it is cleared, and how it ended. the
# server works out the score by itself and turns down what cannot have
# happened.
#
# the game never waits for any of this. reports stand in line, are sent again
# when nobody answers, and at worst the run is not on the board and the
# summary says why.

const NODE_NAME: String = "RunReporter"
## how old a run may be when the server first hears of it, see
## backend/internal/play/check.go
const MAX_HEAD_START_MS: int = 15000
const RETRY_AFTER: Array[float] = [1.0, 2.0, 4.0, 8.0, 15.0, 30.0]
## a run that is over is not worth more tries than this
const GIVE_UP_AFTER_MS: int = 5 * 60 * 1000


## one run and what became of it on the server.
class Report extends RefCounted:
	enum State { OPEN, COUNTED, NOT_COUNTED }

	signal changed

	var state: State = State.OPEN
	## why it is not counted. OnlineWords has the sentence
	var why: String = ""
	## why the server has not been told yet, while it is tried again
	var held_up_by: String = "":
		set(value):
			if value != held_up_by:
				held_up_by = value
				changed.emit()
	var mode: String = ""
	var players: int = 1
	var score: int = 0
	## the player's best run on that board after this one, as the board shows it
	var best: Dictionary = {}

	var token: String = ""
	var data: RunData
	var best_combo: Callable
	var over_ms: int = -1

	func turn_down(reason: String) -> void:
		if state == State.OPEN:
			state = State.NOT_COUNTED
			why = reason
			changed.emit()

	func count(answer: Dictionary) -> void:
		state = State.COUNTED
		score = ServerClient.number(answer.get("score"))
		var row: Variant = answer.get("best")
		best = row if row is Dictionary else {}
		changed.emit()

	## not counted because of what the player did or did not set up, which is no fault
	func is_by_choice() -> bool:
		return why == "unclaimed" or why == "chosen_seed"

	func sentence() -> String:
		if state == State.OPEN:
			var points: int = data.score(int(best_combo.call()))
			match held_up_by:
				"":
					return tr("%d points. asking the board for your place") % points
				"unreachable":
					return tr("%d points. the server does not answer, trying again") % points
			return tr("%d points. the server cannot take them right now, trying again") % points
		if state == State.NOT_COUNTED:
			return OnlineWords.say(why)
		var said: String = tr("%d points") % score
		if best.is_empty():
			return said
		if ServerClient.number(best.get("score")) > score:
			said = tr("%d points. your best is still %d") % [score, ServerClient.number(best.score)]
		return tr("%s, number %d on %s") % [said, ServerClient.number(best.get("rank")), RunReporter.board_name(mode, players > 1)]


## the run being played, or the last one. null when it is no business of the server's
var current: Report

var _server: ServerAddress
## what is still to be sent: [report, path, body]
var _line: Array[Array] = []
var _sending: bool = false


## the one that outlives the run's own scene, so starting the next run does
## not cut off the end of the last.
static func shared(tree: SceneTree) -> RunReporter:
	var node: RunReporter = tree.root.get_node_or_null(NODE_NAME) as RunReporter
	if not node:
		node = RunReporter.new()
		node.name = NODE_NAME
		node.process_mode = Node.PROCESS_MODE_ALWAYS
		tree.root.add_child(node)
	return node


## which board a run goes on: its mode, but a boss rush with a lineup picked
## by hand is kept apart from the full roster.
static func board_of(data: RunData) -> String:
	if data.mode == RunData.MODE_BOSS_RUSH and not data.metadata.get("rush_full", true):
		return "boss_rush_custom"
	return String(data.mode)


static func mode_name(board: String) -> String:
	return Words.of("picked boss rush") if board == "boss_rush_custom" else GameModeManager.run_mode_name(StringName(board))


static func board_name(board: String, team: bool = false) -> String:
	if board == "daily":
		return Words.of("today's daily board for teams" if team else "today's daily board")
	return Words.of("the %s board for teams" if team else "the %s board") % mode_name(board)


## follows a run that is about to start. best_combo is asked for at the end.
func follow(run: RunManager, cfg: Dictionary, server: ServerAddress, best_combo: Callable) -> void:
	if current and current.over_ms < 0:
		current.turn_down("abandoned")
	current = null
	if not run.run_started.is_connected(_on_run_started):
		run.run_started.connect(_on_run_started)
		run.room_cleared.connect(_on_room_cleared)
		run.run_failed.connect(_on_run_ended)
		run.run_completed.connect(_on_run_ended)
	if not server.exists() or cfg.get("mode") in [RunData.MODE_VERSUS, RunData.MODE_TRAINING]:
		return
	_server = server
	current = Report.new()
	current.players = int(cfg.get("players", 1))
	current.best_combo = best_combo
	if server.secret.is_empty():
		current.turn_down("unclaimed")
	elif cfg.get("chosen_seed", false):
		current.turn_down("chosen_seed")


func _on_run_started(data: RunData) -> void:
	if not current:
		return
	current.data = data
	current.mode = board_of(data)
	_add("/api/runs", {
		"mode": current.mode,
		"seed": data.seed_value,
		"difficulty": String(data.difficulty),
		"ascension": data.ascension,
		"players": current.players,
		# a boss rush is an armory and a boss, over and over
		"fights": data.total_rooms() / 2 if data.mode == RunData.MODE_BOSS_RUSH else 0,
	})


func _on_room_cleared(room: RunData.RoomData) -> void:
	if not current:
		return
	_add("/api/runs/rooms", {
		"index": current.data.current_room_index,
		"kind": String(RoomDefinitions.RoomType.find_key(room.type)).to_lower(),
		"took_ms": _ms(room.cleared_at) - _ms(room.entered_at),
		"at_ms": _ms(room.cleared_at),
		"kills": room.enemies_killed,
	})


func _on_run_ended(data: RunData) -> void:
	if not current:
		return
	current.over_ms = Time.get_ticks_msec()
	_add("/api/runs/finish", {
		"completed": data.status == RunData.RunStatus.COMPLETED,
		"time_ms": _ms(data.elapsed_time),
		"kills": data.total_enemies_killed,
		"best_combo": mini(int(current.best_combo.call()), data.total_enemies_killed),
	})


static func _ms(seconds: float) -> int:
	return int(round(seconds * 1000.0))


func _add(path: String, body: Dictionary) -> void:
	if current.state != Report.State.OPEN:
		return
	_line.append([current, path, body])
	if not _sending:
		_send_all()


func _send_all() -> void:
	_sending = true
	while not _line.is_empty():
		var report: Report = _line[0][0]
		if report.state == Report.State.OPEN:
			await _send(report, _line[0][1], _line[0][2])
		_line.pop_front()
	_sending = false


func _send(report: Report, path: String, body: Dictionary) -> void:
	var tries: int = 0
	while report.state == Report.State.OPEN:
		if path == "/api/runs":
			body["elapsed_ms"] = _ms(report.data.elapsed_time)
			if body.elapsed_ms > MAX_HEAD_START_MS:
				report.turn_down("late_start")
				return
		var reply: ServerClient.Reply = await ServerClient.ask(_server, HTTPClient.METHOD_POST, path, body, report.token)
		report.held_up_by = reply.why
		if reply.ok:
			if path == "/api/runs":
				report.token = str(reply.json.get("token", ""))
			elif path == "/api/runs/finish":
				report.count(reply.json)
			return
		if not reply.may_work_later() or (report.over_ms >= 0 and Time.get_ticks_msec() - report.over_ms > GIVE_UP_AFTER_MS):
			report.turn_down(reply.why)
			return
		await get_tree().create_timer(RETRY_AFTER[mini(tries, RETRY_AFTER.size() - 1)], true, false, true).timeout
		tries += 1
