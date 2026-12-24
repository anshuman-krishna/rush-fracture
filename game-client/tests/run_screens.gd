extends SceneTree

# saves a picture of every screen, for looking them all over after a change
# to the words or the layout. each method here called screen_* sets one up.
#
#   godot --resolution 1280x720 --path game-client -s res://tests/run_screens.gd -- --out=C:/some/dir
#
# also: --only=part,of,names. needs a real renderer (do not pass --headless).
# the names, scores and rooms in them are made up here.

const HttpStub: Script = preload("res://tests/unit/http_stub.gd")
const Summary: Script = preload("res://systems/ui/run_summary_ui.gd")
const SECRET: String = "rfp_AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"

var _out: String = "user://screens"
var _only: PackedStringArray = PackedStringArray()
var _server: Node


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.get_slice("=", 1)
		elif arg.begins_with("--only="):
			_only = arg.get_slice("=", 1).split(",")
	PlayerProfile.save_path = "user://screens_profile.cfg"
	GameSettings.save_path = "user://screens_settings.cfg"
	OnlineAccount.save_path = "user://screens_online.cfg"
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out)
	var taken: int = 0
	for method: Dictionary in get_script().get_script_method_list():
		var screen: String = String(method.name)
		if not screen.begins_with("screen_") or not (_only.is_empty() or Array(_only).any(screen.contains)):
			continue
		_start_over()
		await call(screen)
		await create_timer(0.8).timeout
		await RenderingServer.frame_post_draw
		var path: String = "%s/%s.png" % [_out, screen.trim_prefix("screen_")]
		if root.get_texture().get_image().save_png(path) == OK:
			taken += 1
			print("[screens] %s" % path)
	print("[screens] %d taken" % taken)
	quit()


## a fresh player, and nothing on the tree from the screen before.
func _start_over() -> void:
	paused = false
	for path: String in [PlayerProfile.save_path, GameSettings.save_path, OnlineAccount.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	for node: Node in root.get_children():
		root.remove_child(node)
		node.free()
	_server = HttpStub.new()
	_server.name = "Server"
	root.add_child(_server)


# --- the title screen -------------------------------------------------------------

func _menu() -> Control:
	root.add_child((load("res://scenes/main_menu.tscn") as PackedScene).instantiate())
	await create_timer(0.6).timeout
	return root.get_child(-1) if root.get_child(-1).get("_lobby") else _find_menu()


func _find_menu() -> Control:
	for node: Node in root.get_children():
		if node.get("_lobby"):
			return node
	return null


## the stand-in is the game's server, and we may have a name there.
func _with_server(our_name: String = "") -> void:
	var settings: GameSettings = GameSettings.new()
	settings.server_url = _server.address()
	settings.player_name = our_name
	settings.save()
	if not our_name.is_empty():
		var file: ConfigFile = ConfigFile.new()
		file.set_value(OnlineAccount.SECTION, _server.address(), {"name": our_name, "secret": SECRET})
		file.save(OnlineAccount.save_path)
		_server.always["/api/me"] = [200, {"name": our_name}]


## there is one in the settings, and nobody answers there.
func _with_a_dead_server() -> void:
	_with_server("magpie")
	_server.always = {"": null}


func _in_a_room(menu: Control, us: int, names: Dictionary) -> void:
	var net: NetworkManager = menu.get("_network")
	net.set_process(false)
	net.state = NetworkManager.State.HOSTING if us == 1 else NetworkManager.State.CONNECTED
	net.via_relay = true
	net.room_code = "K7Q2MX"
	net.local_peer_id = us
	net.connected_peers.assign(names.keys())
	net.names = names
	net.player_connected.emit(names.keys()[-1])


func screen_title() -> void:
	await _menu()


func screen_title_with_a_server() -> void:
	_with_server("magpie")
	await _menu()


func screen_lobby_as_host() -> void:
	_with_server("magpie")
	var menu: Control = await _menu()
	_in_a_room(menu, 1, {1: "magpie", 7: "rook", 9: "player 3"})
	(menu.get("_lobby").get("_public_button") as Button).pressed.emit()


func screen_lobby_as_guest() -> void:
	_with_server("rook")
	var menu: Control = await _menu()
	_in_a_room(menu, 7, {1: "magpie", 7: "rook"})


func screen_lobby_no_answer() -> void:
	_with_a_dead_server()
	var menu: Control = await _menu()
	(menu.get("_lobby").get("_host_button") as Button).pressed.emit()


func screen_lobby_after_a_lost_game() -> void:
	_with_server("rook")
	var net: NetworkManager = NetworkManager.new()
	net.name = "NetworkManager"
	net.last_error = OnlineWords.say("host_lost")
	root.add_child(net)
	await _menu()


func screen_open_rooms() -> void:
	_with_server("rook")
	_server.always["/api/rooms"] = [200, {"rooms": [
		{"code": "K7Q2MX", "host": "magpie", "game": RelayPeer.game_version(), "players": 2, "seats": 5, "together": "coop", "mode": "standard", "difficulty": "standard", "ascension": 0},
		{"code": "H3WWPA", "host": "wren", "game": RelayPeer.game_version(), "players": 1, "seats": 5, "together": "versus", "mode": "sprint", "difficulty": "standard", "ascension": 0},
		{"code": "Q8NNEZ", "host": "Ворон", "game": "9.0.0", "players": 1, "seats": 5, "together": "coop", "mode": "boss_rush", "difficulty": "brutal", "ascension": 4},
	]}]
	var menu: Control = await _menu()
	(menu.get("_lobby").get("_list_button") as Button).pressed.emit()


# --- settings, online ---------------------------------------------------------------

func _online_settings() -> void:
	var menu: Control = await _menu()
	menu.call("_open_settings")
	await create_timer(0.3).timeout
	var list: VBoxContainer = menu.get("_settings_panel").get("_list")
	for child: Node in list.get_children():
		if child is OnlineSettings:
			(list.get_parent() as ScrollContainer).scroll_vertical = int((child as Control).position.y) - 60


func screen_online_no_server() -> void:
	await _online_settings()


func screen_online_unclaimed() -> void:
	_with_server()
	await _online_settings()


func screen_online_claimed() -> void:
	_with_server("magpie")
	await _online_settings()


func screen_online_old_player() -> void:
	_with_server()
	var settings: GameSettings = GameSettings.load_settings()
	settings.old_player_id = "0fd1599bee7bbcddc876e9166ce45529"
	settings.old_player_at = "%s|rook" % _server.address()
	settings.save()
	await _online_settings()


func screen_online_readable_on_the_way() -> void:
	var settings: GameSettings = GameSettings.new()
	settings.server_url = "http://rush.example.com"
	settings.save()
	await _online_settings()


# --- the board ----------------------------------------------------------------------

func screen_leaderboard() -> void:
	_with_server("magpie")
	var rows: Array = []
	var names: PackedStringArray = ["wren", "Ворон", "a name of twenty let", "corvid", "magpie", "rook"]
	for i: int in names.size():
		rows.append({"rank": i + 1, "name": names[i], "mode": "standard" if i % 2 else "boss_rush_custom", "score": 21480 - i * 2210,
				"rooms": 15 - i, "kills": 214 - i * 17, "time_ms": 1210000 - i * 91000, "difficulty": "brutal" if i == 1 else "standard",
				"ascension": 7 if i == 2 else 0, "completed": i < 4, "checked": i != 3})
	_server.always["/api/leaderboard"] = [200, {"rows": rows, "you": rows[4]}]
	var menu: Control = await _menu()
	menu.get("_progression").set("_tab", "leaderboard")
	menu.call("_open_progression")


func screen_leaderboard_no_answer() -> void:
	_with_a_dead_server()
	var menu: Control = await _menu()
	menu.get("_progression").set("_tab", "leaderboard")
	menu.call("_open_progression")


# --- in a run -----------------------------------------------------------------------

func _over_the_game(panel: Control) -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	var ground: ColorRect = ColorRect.new()
	ground.color = Color(0.2, 0.16, 0.2)
	ground.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(ground)
	layer.add_child(panel)
	root.add_child(layer)


func screen_waiting_for_the_host() -> void:
	var net: NetworkManager = NetworkManager.new()
	root.add_child(net)
	net.set_process(false)
	net.state = NetworkManager.State.CONNECTED
	net.local_peer_id = 7
	net.connected_peers = [1, 7]
	net.names = {1: "magpie", 7: "rook"}
	net.away = {1: Time.get_ticks_msec()}
	_over_the_game(ConnectionHold.new(net, func() -> bool: return false))


func _summary(report: RunReporter.Report, session_over: String = "") -> void:
	var data: RunData = RunData.new()
	data.mode = RunData.MODE_SPRINT
	data.status = RunData.RunStatus.COMPLETED if report.state != RunReporter.Report.State.NOT_COUNTED else RunData.RunStatus.FAILED
	data.seed_value = 4242
	data.elapsed_time = 412.0
	data.total_enemies_killed = 96
	data.rooms_cleared = 6
	data.bosses_defeated = 1
	data.elites_killed = 4
	data.damage_taken = 132
	for i: int in 6:
		data.room_sequence.append(RunData.RoomData.new())
	data.run_tags = PackedStringArray(["untouchable", "fast hands"])
	report.data = data
	report.mode = "sprint"
	report.best_combo = func() -> int: return 23
	var summary: Control = Summary.new()
	_over_the_game(summary)
	summary.show_summary(data, {"best_combo": 23, "damage_dealt": 18220, "crits": 61, "weak_hits": 17, "mode_name": "sprint",
			"shards_earned": 84, "shard_breakdown": {"kills": 32, "rooms": 30, "bosses": 12, "completed": 10}, "report": report, "session_over": session_over})


func screen_summary_on_the_board() -> void:
	var report: RunReporter.Report = RunReporter.Report.new()
	report.state = RunReporter.Report.State.COUNTED
	report.score = 4354
	report.best = {"rank": 12, "score": 4870}
	_summary(report)


func screen_summary_no_answer() -> void:
	var report: RunReporter.Report = RunReporter.Report.new()
	report.held_up_by = "unreachable"
	_summary(report)


func screen_summary_the_host_left() -> void:
	var report: RunReporter.Report = RunReporter.Report.new()
	report.state = RunReporter.Report.State.NOT_COUNTED
	report.why = "unclaimed"
	_summary(report, OnlineWords.say("host_left"))
