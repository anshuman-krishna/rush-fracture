extends SceneTree

# headless playtest entry point.
#
#   godot --headless --fixed-fps 60 --path game-client -s res://tests/run_smoke.gd -- [options]
#
# options (after the bare "--"):
#   --runs=N          how many runs to play back to back (default 1)
#   --god=0|1         keep the bot at full health (default 1, so a run reaches the end)
#   --mode=NAME       standard | sprint | endless | boss_rush | daily | onslaught | tempest |
#                     hunt | draft | deadline (default standard)
#   --difficulty=NAME gentle | standard | brutal | nightmare (default standard)
#   --ascension=N     difficulty tier (default 0)
#   --seed=N          fixed run seed (default random)
#   --rooms=N         end each run after N cleared rooms (for endless)
#   --skill=0..1      1 = perfect aim and movement (default), lower = more human
#   --loadout=a,b,c   weapon ids to equip (unlocks them in the scratch profile)
#   --upgrades=a,b|all  upgrade ids to start every run with, each at its maximum
#   --condition=NAME|all  put this room condition on every fight room (all = each in turn)
#   --layout=NAME     build every open-choice fight room in this layout
#   --no-continue     never press "continue" between rooms (checks the auto-continue setting)
#   --rush=a,b,c      boss rush: fight only these bosses (default all of them)
#   --rush-level=N    boss rush: how many times round, 1 to 3 (default 1)
#   --max-sim=SEC     abort after this many simulated seconds (default 3600)
#   --server=ADDRESS  report the runs to this server, under the name this copy
#                     has there. it only counts runs played in real time, so
#                     leave out --fixed-fps
#   --server-key=TEXT the server's key, if it has one
#   --verbose         log every reward pick
#   --perf            print frame times per room (run in a window, without
#                     --headless or --fixed-fps, for the numbers to mean anything)
#   --trace           fix every dice roll to --seed and print a checksum after each
#                     room. compare two of these before and after moving code about.
#
# exits 0 when every requested run reached a summary screen, 1 otherwise.
# point APPDATA at a scratch directory when running this so it never touches
# a real save file.

const BotDriver := preload("res://tests/bot/bot_driver.gd")

var _driver: Node


func _initialize() -> void:
	var opts: Dictionary = parse_args()

	var mode_node: GameModeManager = GameModeManager.new()
	mode_node.name = "GameModeManager"
	mode_node.run_mode = StringName(String(opts.get("mode", "standard")))
	mode_node.ascension = int(opts.get("ascension", 0))
	mode_node.custom_seed = int(opts.get("seed", 0))
	mode_node.difficulty = Difficulty.valid(opts.get("difficulty", ""))
	if opts.has("rush"):
		mode_node.rush_lineup = RoomGenerator.rush_lineup(String(opts.rush).split(",", false))
	mode_node.rush_level = RoomGenerator.rush_level(String(opts.get("rush-level", "1")))
	root.add_child(mode_node)

	if opts.has("server"):
		var settings: GameSettings = GameSettings.load_settings()
		settings.server_url = String(opts.server)
		settings.server_key = String(opts.get("server-key", ""))
		settings.save()

	if opts.has("loadout"):
		var profile: PlayerProfile = PlayerProfile.load_profile()
		var ids: Array = []
		for id: String in String(opts.loadout).split(",", false):
			profile.unlocks[id.strip_edges()] = true
			ids.append(id.strip_edges())
		profile.loadout = WeaponDefs.sanitize_loadout(ids, profile.owns_weapon)
		profile.save()

	_driver = BotDriver.new()
	_driver.name = "BotDriver"
	_driver.max_runs = int(opts.get("runs", 1))
	_driver.god_mode = int(opts.get("god", 1)) != 0
	_driver.max_sim_seconds = float(opts.get("max-sim", 3600.0))
	_driver.room_limit = int(opts.get("rooms", 0))
	_driver.skill = clampf(float(opts.get("skill", 1.0)), 0.0, 1.0)
	_driver.verbose = opts.has("verbose")
	_driver.perf = opts.has("perf")
	_driver.grant_upgrades = String(opts.get("upgrades", "")).split(",", false)
	_driver.force_condition = String(opts.get("condition", ""))
	_driver.force_layout = String(opts.get("layout", ""))
	_driver.no_continue = opts.has("no-continue")
	_driver.trace = opts.has("trace")
	_driver.finished.connect(_on_finished)
	root.add_child(_driver)

	print("[bot] start runs=%d god=%s mode=%s ascension=%d seed=%d user=%s" % [
		_driver.max_runs, _driver.god_mode, mode_node.run_mode, mode_node.ascension, mode_node.custom_seed, OS.get_user_data_dir()])
	if _driver.trace:
		seed(mode_node.custom_seed)
	var err: Error = change_scene_to_file("res://scenes/main.tscn")
	if err != OK:
		print("[bot] FAIL: could not load main scene: %s" % error_string(err))
		quit(1)


func _on_finished(passed: bool, _reason: String) -> void:
	Engine.time_scale = 1.0
	await say_report(self, "bot")
	quit(0 if passed else 1)


## prints what the server made of the run, when there is a server. a report
## still on its way gets a few real seconds.
static func say_report(tree: SceneTree, who: String) -> void:
	var report: RunReporter.Report = RunReporter.shared(tree).current
	var until: int = Time.get_ticks_msec() + 10000
	while report and report.state == RunReporter.Report.State.OPEN and Time.get_ticks_msec() < until:
		await tree.process_frame
	if report:
		print("[%s] board: %s (%s)" % [who, report.sentence(), RunReporter.Report.State.find_key(report.state).to_lower()])


static func parse_args() -> Dictionary:
	var out: Dictionary = {}
	for arg: String in OS.get_cmdline_user_args():
		if not arg.begins_with("--"):
			continue
		var body: String = arg.substr(2)
		var eq: int = body.find("=")
		if eq < 0:
			out[body] = "1"
		else:
			out[body.substr(0, eq)] = body.substr(eq + 1)
	return out
