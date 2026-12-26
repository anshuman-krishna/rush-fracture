extends SceneTree

# saves a picture of every screen, for looking them all over after a change
# to the words or the layout. each method here called screen_* sets one up.
#
#   godot --resolution 1280x720 --path game-client -s res://tests/run_screens.gd -- --out=C:/some/dir
#
# also: --only=part,of,names and --language=fr. this needs a real renderer. with
# --check it takes no pictures, works headless, and fails if a screen shows a
# text that no catalogue has, or a button that the arrow keys do not get to.
# the names, scores and rooms in them are made up here.

const HttpStub: Script = preload("res://tests/unit/http_stub.gd")
const SECRET: String = "rfp_AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
## what players and machines are called, and no language changes
const NAMES: Array[String] = ["RUSH FRACTURE", "magpie", "rook", "wren", "corvid", "Ворон", "a name of twenty let",
		"xbox", "playstation", "nintendo", "http", "rush.example.com", "English", "français", "Ctrl", "Alt", "Tab"]

var _out: String = "user://screens"
var _only: PackedStringArray = PackedStringArray()
var _language: String = "en"
var _check_only: bool = false
var _untranslated: Dictionary[String, String] = {}
var _out_of_reach: PackedStringArray = PackedStringArray()
var _missed: int = 0
var _marked: RegEx = RegEx.create_from_string("‹[^‹›]*›")
var _server: Node


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.get_slice("=", 1)
		elif arg.begins_with("--only="):
			_only = arg.get_slice("=", 1).split(",")
		elif arg.begins_with("--language="):
			_language = arg.get_slice("=", 1)
		elif arg == "--check":
			_check_only = true
	PlayerProfile.save_path = "user://screens_profile.cfg"
	GameSettings.save_path = "user://screens_settings.cfg"
	OnlineAccount.save_path = "user://screens_online.cfg"
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out)
	InputSetup.ensure()
	if _check_only:
		_speak_in_marks()
	var taken: int = 0
	for method: Dictionary in get_script().get_script_method_list():
		var screen: String = String(method.name)
		if not screen.begins_with("screen_") or not (_only.is_empty() or Array(_only).any(screen.contains)):
			continue
		_start_over()
		await call(screen)
		await create_timer(0.8).timeout
		if _check_only:
			_read(root, screen.trim_prefix("screen_"))
			await _go_round(screen.trim_prefix("screen_"))
			taken += 1
			continue
		await RenderingServer.frame_post_draw
		var path: String = "%s/%s.png" % [_out, screen.trim_prefix("screen_")]
		if root.get_texture().get_image().save_png(path) == OK:
			taken += 1
			print("[screens] %s" % path)
	if _check_only:
		for text: String in _untranslated:
			print("[screens] FAIL %s: nobody translates \"%s\"" % [_untranslated[text], text])
		for what: String in _out_of_reach:
			print("[screens] FAIL %s" % what)
		print("[screens] %d seen, %d texts to translate, %d buttons out of reach" % [taken, _untranslated.size(), _missed])
		quit(0 if taken > 0 and _untranslated.is_empty() and _missed == 0 else 1)
		return
	print("[screens] %d taken" % taken)
	quit()


# --- reading the screens --------------------------------------------------------------

## in place of french, a language that puts ‹marks› around every text french has.
func _speak_in_marks() -> void:
	var french: Translation = load("res://locale/fr.po")
	var marks: Translation = Translation.new()
	marks.locale = "fr"
	marks.plural_rules_override = "nplurals=2; plural=(n > 1);"
	for text: String in french.get_message_list():
		marks.add_message(text, "‹%s›" % text)
	var several: RegEx = RegEx.create_from_string("msgid \"(.*)\"\\s+msgid_plural \"(.*)\"")
	for found: RegExMatch in several.search_all(FileAccess.get_file_as_string("res://locale/fr.po")):
		marks.add_plural_message(found.get_string(1), ["‹%s›" % found.get_string(1), "‹%s›" % found.get_string(2)])
	TranslationServer.remove_translation(french)
	TranslationServer.add_translation(marks)
	_language = "fr"


func _read(node: Node, screen: String) -> void:
	if node is CanvasItem and not (node as CanvasItem).is_visible_in_tree():
		return
	var text: String = ""
	if node is Label:
		text = node.atr((node as Label).text)
	elif node is Button:
		text = node.atr((node as Button).text)
	elif node is LineEdit:
		text = node.atr((node as LineEdit).placeholder_text)
	var rest: String = text
	while _marked.search(rest):
		rest = _marked.sub(rest, "", true)
	for name: String in NAMES:
		rest = rest.replace(name, "")
	if RegEx.create_from_string("\\p{L}{3}").search(rest):
		_untranslated[text] = screen
	for child: Node in node.get_children():
		_read(child, screen)


# --- without a mouse --------------------------------------------------------------------

## from wherever the first press of an arrow key ends up, to everything it can get to.
func _go_round(screen: String) -> void:
	var stops: Array[Control] = UiKit.stops(root).filter(func(stop: Control) -> bool: return stop.is_visible_in_tree())
	for i: int in 5:
		if stops.is_empty() or root.gui_get_focus_owner():
			break
		var press: InputEventAction = InputEventAction.new()
		press.action = &"ui_down"
		press.pressed = true
		Input.parse_input_event(press)
		await create_timer(0.4).timeout
	var ahead: Array[Control] = []
	if root.gui_get_focus_owner():
		ahead.append(root.gui_get_focus_owner())
	var reached: Array[Control] = ahead.duplicate()
	while not ahead.is_empty():
		var from: Control = ahead.pop_back()
		# a slider has its own use for left and right. so has a field, but only while somebody types
		for side: Side in ([SIDE_TOP, SIDE_BOTTOM] if from is Slider else [SIDE_TOP, SIDE_BOTTOM, SIDE_LEFT, SIDE_RIGHT]):
			var next: Control = from.find_valid_focus_neighbor(side)
			if next and not next in reached:
				reached.append(next)
				ahead.append(next)
	var missed: PackedStringArray = PackedStringArray()
	for stop: Control in stops:
		if not stop in reached:
			missed.append("\"%s\"" % _what_it_says(stop))
	if not missed.is_empty():
		_missed += missed.size()
		_out_of_reach.append("%s: the arrow keys do not get to %s" % [screen, ", ".join(missed)])


func _what_it_says(stop: Control) -> String:
	for part: String in ["text", "title", "caption", "placeholder_text"]:
		if stop.get(part):
			return str(stop.get(part))
	return stop.get_class()


## a fresh player, and nothing on the tree from the screen before.
func _start_over() -> void:
	paused = false
	Input.action_release("scoreboard")
	for path: String in [PlayerProfile.save_path, GameSettings.save_path, OnlineAccount.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	for node: Node in root.get_children():
		root.remove_child(node)
		node.free()
	var settings: GameSettings = GameSettings.new()
	settings.has_seen_onboarding = true
	settings.language = _language
	settings.save()
	Words.speak(_language)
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
	var settings: GameSettings = GameSettings.load_settings()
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


## somebody who has played for a while.
func _a_player_with_a_past() -> void:
	var profile: PlayerProfile = PlayerProfile.new()
	profile.fracture_shards = 1240
	profile.total_runs = 61
	profile.runs_completed = 14
	profile.total_kills = 4210
	profile.best_combo = 31
	profile.best_time = 745.0
	profile.total_time_played = 41000.0
	profile.bosses_defeated = 38
	profile.elites_killed = 96
	profile.ascension_unlocked = 4
	profile.ascension_selected = 3
	profile.mode_selected = "boss_rush"
	for id: String in ["rapid_beam", "head_start", "skin:ember", "ripper"]:
		profile.unlocks[id] = true
	for id: String in ["first_blood", "gatekeeper"]:
		profile.achievements[id] = true
	var modes: Array = GameModeManager.RUN_MODES.keys()
	modes.erase(RunData.MODE_TRAINING)
	for i: int in modes.size():
		var run: RunData = RunData.new()
		run.mode = modes[i]
		run.seed_value = 1000 + i
		run.rooms_cleared = 4 + i
		run.total_enemies_killed = 40 * i
		run.elapsed_time = 200.0 + 31.0 * i
		run.status = RunData.RunStatus.COMPLETED if i % 2 else RunData.RunStatus.FAILED
		profile.record_history(run, 3 + i)
	profile.save()


func screen_title_later_on() -> void:
	_a_player_with_a_past()
	await _menu()


func screen_boss_rush() -> void:
	(await _menu()).call("_open_rush")


func screen_armory() -> void:
	_a_player_with_a_past()
	(await _menu()).call("_open_armory")


func screen_controls() -> void:
	(await _menu()).call("_open_controls")


func _progression(tab: String) -> void:
	_a_player_with_a_past()
	var menu: Control = await _menu()
	menu.get("_progression").set("_tab", tab)
	menu.call("_open_progression")


func screen_progression_upgrades() -> void:
	await _progression("upgrades")


func screen_progression_unlocks() -> void:
	await _progression("unlocks")


func screen_progression_achievements() -> void:
	await _progression("achievements")


func screen_progression_stats() -> void:
	await _progression("stats")


func screen_progression_history() -> void:
	await _progression("history")


func screen_progression_codex() -> void:
	await _progression("codex")


## the settings are longer than the screen.
func _settings_at(share: float) -> void:
	var menu: Control = await _menu()
	menu.call("_open_settings")
	await create_timer(0.3).timeout
	var list: VBoxContainer = menu.get("_settings_panel").get("_list")
	(list.get_parent() as ScrollContainer).scroll_vertical = int(list.size.y * share)


func screen_settings() -> void:
	await _settings_at(0.0)


func screen_settings_further_down() -> void:
	await _settings_at(0.25)


func screen_settings_keys() -> void:
	await _settings_at(0.8)


func screen_lobby_as_host() -> void:
	_with_server("magpie")
	var menu: Control = await _menu()
	_in_a_room(menu, 1, {1: "magpie", 7: "rook", 9: "wren"})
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
	var settings: GameSettings = GameSettings.load_settings()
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

## starts a run, and waits until the first room is on the screen.
func _in_a_run(mode: StringName, taught: bool = true) -> GameManager:
	if not taught:
		var settings: GameSettings = GameSettings.load_settings()
		settings.has_seen_onboarding = false
		settings.save()
	var modes: GameModeManager = GameModeManager.new()
	modes.name = "GameModeManager"
	modes.run_mode = mode
	modes.custom_seed = 11
	root.add_child(modes)
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	var game: GameManager = main.get_node("GameManager")
	await create_timer(1.6).timeout
	game.player.grant_invulnerability(60.0)
	return game


func screen_fight() -> void:
	await _in_a_run(RunData.MODE_STANDARD)


func screen_fight_boss() -> void:
	var game: GameManager = await _in_a_run(RunData.MODE_SPRINT)
	while not game.run_manager.data.current_room().is_boss():
		game.run_manager.advance_to_next_room(0)
	await create_timer(3.0).timeout


func screen_fight_against_the_clock() -> void:
	var game: GameManager = await _in_a_run(RunData.MODE_DEADLINE)
	game.fracture_manager.start_fracture(0)


## what a room pays, asked for without playing it.
func _paid(type: RoomDefinitions.RoomType, reward: StringName) -> GameManager:
	var game: GameManager = await _in_a_run(RunData.MODE_STANDARD)
	game.run_manager.add_essence(140)
	var room: RunData.RoomData = RunData.RoomData.new()
	room.type = type
	room.reward = reward
	game.rewards.pay_for(room)
	return game


func screen_pick_upgrade() -> void:
	await _paid(RoomDefinitions.RoomType.COMBAT, RoomDefinitions.REWARD_UPGRADE)


func screen_pick_mutation() -> void:
	var game: GameManager = await _in_a_run(RunData.MODE_STANDARD)
	(game.get_node("../UI/MutationSelection") as MutationSelectionUI).show_choices(MutationDefinitions.pick_choices(2))


func screen_pick_altar() -> void:
	await _paid(RoomDefinitions.RoomType.SHOP, RoomDefinitions.REWARD_SHOP)


func screen_pick_bargain() -> void:
	await _paid(RoomDefinitions.RoomType.EVENT, RoomDefinitions.REWARD_EVENT)


func screen_pick_path() -> void:
	var game: GameManager = await _in_a_run(RunData.MODE_STANDARD)
	var rooms: Array[RunData.RoomData] = []
	for type: RoomDefinitions.RoomType in [RoomDefinitions.RoomType.GAUNTLET, RoomDefinitions.RoomType.SHOP, RoomDefinitions.RoomType.ELITE]:
		var room: RunData.RoomData = RunData.RoomData.new()
		room.type = type
		room.reward = RoomDefinitions.default_reward(type)
		rooms.append(room)
	rooms[0].metadata[RoomConditions.KEY] = "overgrowth"
	(game.get_node("../UI/PathChoice") as PathChoiceUI).show_options(rooms, 4, 15)


func screen_pause() -> void:
	var game: GameManager = await _in_a_run(RunData.MODE_STANDARD)
	for id: StringName in [&"brutal_rounds", &"twin_dash", &"storm_caller"]:
		game.run_manager.apply_upgrade(UpgradeDefinitions.find(id))
	(game.get_node("../UI/PauseMenu") as PauseMenu).open_if_allowed()


func screen_lesson() -> void:
	await _in_a_run(RunData.MODE_SPRINT, false)


func screen_lesson_slide() -> void:
	var game: GameManager = await _in_a_run(RunData.MODE_SPRINT, false)
	game.training.lesson.call("_go_to", 5)


func screen_training() -> void:
	await _in_a_run(RunData.MODE_TRAINING)


func _bench(page: BenchUI.Page) -> void:
	var game: GameManager = await _in_a_run(RunData.MODE_TRAINING)
	var bench: BenchUI = game.training.get("_bench")
	bench.set("_page", page)
	bench.open()


func screen_bench_weapons() -> void:
	await _bench(BenchUI.Page.WEAPONS)


func screen_bench_upgrades() -> void:
	await _bench(BenchUI.Page.UPGRADES)


func screen_bench_mutations() -> void:
	await _bench(BenchUI.Page.MUTATIONS)


func screen_bench_targets() -> void:
	await _bench(BenchUI.Page.TARGETS)


func _over_the_game(panel: Control) -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	var ground: ColorRect = ColorRect.new()
	ground.color = Color(0.2, 0.16, 0.2)
	ground.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(ground)
	layer.add_child(panel)
	root.add_child(layer)


## a session with nobody at the other end.
func _session(us: int, away: int) -> NetworkManager:
	var net: NetworkManager = NetworkManager.new()
	root.add_child(net)
	net.set_process(false)
	net.state = NetworkManager.State.CONNECTED
	net.local_peer_id = us
	net.connected_peers = [1, 7, 9]
	net.names = {1: "magpie", 7: "rook", 9: "wren"}
	net.away = {away: Time.get_ticks_msec()}
	return net


func screen_waiting_for_the_host() -> void:
	_over_the_game(ConnectionHold.new(_session(7, 1), func() -> bool: return false))


func screen_scoreboard() -> void:
	var game: GameManager = await _in_a_run(RunData.MODE_STANDARD)
	var net: NetworkManager = _session(1, 9)
	game.standings.bind(game.game_mode, net)
	game.scoreboard.bind(game.game_mode, net, game.player_manager, game.standings)
	var kills: int = 41
	for id: int in [1, 7, 9]:
		game.standings.of(id).enemy_kills = kills
		game.standings.of(id).damage_dealt = kills * 263
		game.standings.pings[id] = kills
		kills -= 9
	Input.action_press("scoreboard")


func screen_ghost() -> void:
	var game: GameManager = await _in_a_run(RunData.MODE_SPRINT)
	var there: GhostTape.Room = GhostTape.Room.new()
	for i: int in 600:
		there.add(game.player.global_position - game.player.global_basis.z * 6.0 + Vector3(sin(i * 0.05) * 2.0, 0.0, 0.0), 1.0)
	game.ghost.call("_show", there)
	game.ghost.split = -3.4
	game.ghost.set("_split_at", Game.clock)


func _summary(report: RunReporter.Report, session_over: String = "") -> void:
	var alone: bool = session_over.is_empty()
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
	data.run_tags = RunTags.generate(data, 23)
	report.data = data
	report.mode = "sprint"
	report.best_combo = func() -> int: return 23
	var summary: RunSummaryUI = RunSummaryUI.new()
	_over_the_game(summary)
	summary.show_summary(data, {"best_combo": 23, "damage_dealt": 18220, "crits": 61, "weak_hits": 17, "mode_name": "sprint",
			"shards_earned": 84, "shard_breakdown": {"kills": 32, "rooms": 30, "bosses": 12, "completed": 10}, "report": report, "session_over": session_over,
			"ghost": tr("%s s faster than your ghost") % Words.decimal(3.4) if alone else "", "race_seed": 4242 if alone else 0})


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
