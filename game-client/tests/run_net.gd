extends SceneTree

# two-peer playtest. start one copy as the host and one as the client, on the
# same machine, and a bot plays each side through a real network session.
#
#   godot --headless --max-fps 60 --path game-client -s res://tests/run_net.gd -- --role=host [options]
#   godot --headless --max-fps 60 --path game-client -s res://tests/run_net.gd -- --role=join [options]
#
# options (after the bare "--"), the same on both sides:
#   --role=host|join  which end this copy plays (required)
#   --port=N          tells one pair of copies from another (default 27101)
#   --versus=NAME     coop | race | pvp (default coop)
#   --mode=NAME       run shape for co-op: standard | sprint | ... (default sprint)
#   --ascension=N     difficulty tier (default 0)
#   --seed=N          fixed run seed (default 4242)
#   --god=0|1         keep this side's bot at full health (default 1)
#   --rooms=N         host only: end the run after N cleared rooms
#   --upgrades=a,b|all  upgrade ids both bots start the run with
#   --rush=a,b,c      host only, boss rush: fight only these bosses
#   --rush-level=N    host only, boss rush: how many times round (1 to 3)
#   --relay=ADDRESS   play through the online relay on this server instead of
#                     a direct connection (the host prints "room code XXXXXX")
#   --relay-key=KEY   the server's api key, if it has one
#   --code=XXXXXX     join side with --relay: the room code to join
#   --name=TEXT       this side's name. with --relay it is claimed on the
#                     server, unless this copy has one there already
#   --players=N       host only: wait for this many players in all before
#                     starting (default 2)
#   --max-sim=SEC     give up after this long (default 600)
#   --leave-after=SEC quit this long after the run starts, to test what the
#                     others do about it
#   --crash-after=SEC the same without a goodbye, like a crash
#   --leave-in-duel   quit a moment after the duel begins (join side)
#   --expect-over     the session is meant to end under this side, which then
#                     has to reach the summary all the same
#   --cut-after=SEC   with --relay: lose the connection this long after the run
#                     starts, --cut-for=SEC later it can be had again (default 5)
#   --cuts=N          that many times, --cut-after=SEC apart (default 1)
#   --cut-in-duel     lose it a moment after the duel begins instead
#   --think=SEC       look at every panel this long before choosing
#   --verbose         log every reward pick
#
# do not pass --fixed-fps: both copies have to run in real time or their
# clocks drift apart. give each copy its own APPDATA so they do not share a
# save file. exits 0 when this side reached the summary screen.

const BotDriver := preload("res://tests/bot/bot_driver.gd")
const Smoke := preload("res://tests/run_smoke.gd")

const VERSUS: Dictionary = {
	"coop": GameModeManager.GameMode.COOP,
	"race": GameModeManager.GameMode.RACE,
	"pvp": GameModeManager.GameMode.PVP_ENCOUNTER,
}

var _opts: Dictionary
var _role: String
var _port: int
var _net: NetworkManager
var _driver: Node
var _start_in: float = -1.0
var _rejoin_in: float = -1.0
var _quit_in: float = -1.0
var _exit_code: int = 1
var _clock_usec: int = 0
var _connected: bool = false
var _in_run: float = 0.0
var _in_duel: float = 0.0
var _server: ServerAddress
var _cuts_left: int = 0
var _next_cut: float = 0.0
var _mend_in: float = -1.0


func _initialize() -> void:
	_opts = Smoke.parse_args()
	_role = String(_opts.get("role", ""))
	_port = int(_opts.get("port", 27101))
	if _role != "host" and _role != "join":
		print("[net] FAIL: pass --role=host or --role=join")
		quit(1)
		return

	var settings: GameSettings = GameSettings.load_settings()
	settings.player_name = String(_opts.get("name", ""))
	settings.server_url = String(_opts.get("relay", ""))
	settings.server_key = String(_opts.get("relay-key", ""))
	settings.save()
	_server = ServerAddress.from_settings(settings)
	_cuts_left = int(_opts.get("cuts", 1)) if _opts.has("cut-after") or _opts.has("cut-in-duel") else 0
	_next_cut = float(_opts.get("cut-after", 0.0))
	var modes: GameModeManager = GameModeManager.new()
	modes.name = "GameModeManager"
	# only the host's lineup matters: it travels to the client with the run
	if _role == "host":
		if _opts.has("rush"):
			modes.rush_lineup = RoomGenerator.rush_lineup(String(_opts.rush).split(",", false))
		modes.rush_level = RoomGenerator.rush_level(String(_opts.get("rush-level", "1")))
	root.add_child(modes)

	_net = NetworkManager.new()
	_net.name = "NetworkManager"
	root.add_child(_net)
	_net.player_connected.connect(_on_player_connected)
	_net.player_disconnected.connect(func(id: int) -> void: print("[net] %s: peer %d left" % [_role, id]))
	_net.connection_succeeded.connect(func() -> void:
		print("[net] %s: online as peer %d%s" % [_role, _net.local_peer_id, " through the relay" if _net.via_relay else ""])
		if _role == "host" and _net.via_relay:
			print("[net] host: room code %s" % _net.room_code))
	_net.connection_failed.connect(_on_connection_failed)
	_net.server_disconnected.connect(_on_session_over)
	_net.line_changed.connect(func() -> void:
		print("[net] %s: line %s, away %s" % [_role, "down" if _net.is_line_down() else "up", _net.away.keys()]))
	_net.names_changed.connect(func() -> void: print("[net] %s: here are %s" % [_role, _net.names]))
	_net.match_starting.connect(func(versus: int, mode: String, asc: int, seed_value: int) -> void:
		print("[net] %s: match starting versus=%d mode=%s ascension=%d seed=%d" % [_role, versus, mode, asc, seed_value]))

	_driver = BotDriver.new()
	_driver.name = "BotDriver"
	_driver.max_runs = 1
	_driver.god_mode = int(_opts.get("god", 1)) != 0
	_driver.max_sim_seconds = float(_opts.get("max-sim", 600.0))
	_driver.room_limit = int(_opts.get("rooms", 0)) if _role == "host" else 0
	_driver.verbose = _opts.has("verbose")
	_driver.panel_think = float(_opts.get("think", 0.0))
	_driver.grant_upgrades = String(_opts.get("upgrades", "")).split(",", false)
	_driver.force_condition = String(_opts.get("condition", ""))
	_driver.finished.connect(_on_finished)
	root.add_child(_driver)

	_clock_usec = Time.get_ticks_usec()


## the tree is not running yet inside _initialize, and the network needs it,
## so the session opens on the first frame instead.
func _connect() -> void:
	if _server.exists() and _server.secret.is_empty() and _opts.has("name"):
		var account: OnlineAccount = OnlineAccount.at(_server.base)
		account.claim(_server.key, String(_opts.name))
		var why: String = await account.answered
		print("[net] %s: claiming %s: %s" % [_role, _opts.name, "ours" if why.is_empty() else why])
		_server.name = account.name
		_server.secret = account.secret
	if _role == "join":
		_join()
		return
	var err: Error = _net.host_online(_server) if _server.exists() else _net.host_game(String(_opts.get("name", "")), _direct_code())
	if err != OK:
		print("[net] FAIL: could not host: %s" % error_string(err))
		quit(1)


func _join() -> void:
	var code: String = String(_opts.get("code", _direct_code()))
	var err: Error = _net.join_online(_server, code) if _server.exists() else _net.join_by_code(code, "127.0.0.1", String(_opts.get("name", "")))
	print("[net] join: joining %s (%s)" % [code, error_string(err)])
	if err != OK:
		_rejoin_in = 1.0


## a room code that both sides can work out from the same number.
func _direct_code() -> String:
	var out: String = ""
	var rest: int = _port
	for i: int in NetworkManager.CODE_LENGTH:
		out += NetworkManager.CODE_LETTERS[rest % 32]
		rest /= 32
	return out


## a client has nothing left to test once the host is gone.
func _on_session_over() -> void:
	print("[net] %s: the session is over: %s" % [_role, _net.last_error])
	if not _driver.get("_done") and not _opts.has("expect-over"):
		print("[net] %s: FAIL (host left before this side finished)" % _role)
		_quit_in = 0.5


func _on_connection_failed() -> void:
	print("[net] %s: connection failed (%s), trying again" % [_role, _net.last_error])
	if _role == "host":
		print("[net] FAIL: the host could not open a room")
		_quit_in = 0.5
		return
	_rejoin_in = 1.0


func _on_player_connected(id: int) -> void:
	print("[net] %s: peer %d joined (%d in the session)" % [_role, id, _net.connected_peers.size()])
	var wanted: int = maxi(2, int(_opts.get("players", 2)))
	if _role == "host" and _start_in < 0.0 and _net.connected_peers.size() >= wanted:
		# give the clients a moment to settle before changing scene under them
		_start_in = 1.0


func _on_finished(passed: bool, reason: String) -> void:
	Engine.time_scale = 1.0
	_exit_code = 0 if passed else 1
	print("[net] %s: %s (%s)" % [_role, "PASS" if passed else "FAIL", reason])
	if _opts.has("expect-over"):
		var line: Label = Game.manager().summary_ui.get("_over_line")
		print("[net] %s: the summary says \"%s\"" % [_role, line.text])
	_report()
	await Smoke.say_report(self, "net")
	# stay connected a little longer so the other side sees the end as well
	_quit_in = 4.0


## what a player looks like here: how many familiars circle them, and their tag.
func _drawn(player: PlayerController) -> Array:
	var puppet: PlayerPuppet = player.get_node_or_null("Puppet") as PlayerPuppet
	return puppet.seen() if puppet else [0, "-"]


## what this side saw, to compare against the other side's log.
func _report() -> void:
	var combat: Combat = Game.combat()
	if combat:
		print("[net] %s: dealt %d damage in %d hits" % [_role, combat.total_damage, combat.shots_landed])
	var players: PlayerManager = Game.players()
	if players:
		for p: PlayerController in players.get_all_players():
			if is_instance_valid(p):
				print("[net] %s: sees %s (owner %d) at %s hp %d familiars %d drawn %d tag \"%s\"" % ([
					_role, p.name, p.get_multiplayer_authority(), p.global_position.snappedf(0.1), p.health,
					(p.sync_flags >> 2) & 7] + _drawn(p)))
	var modes: GameModeManager = root.get_node_or_null("GameModeManager") as GameModeManager
	if modes:
		var summary: Dictionary = modes.get_score_summary()
		for peer_id: int in summary:
			var s: Dictionary = summary[peer_id]
			print("[net] %s: score for %d: kills %d damage %d rooms %d duel kills %d duel wins %d total %d" % [
				_role, peer_id, s.enemy_kills, s.damage_dealt, s.rooms_cleared, s.pvp_kills, s.pvp_wins, s.total])


func _process(_delta: float) -> bool:
	var now: int = Time.get_ticks_usec()
	var delta: float = float(now - _clock_usec) / 1000000.0
	_clock_usec = now
	if not _connected:
		_connected = true
		_connect()

	if _start_in >= 0.0:
		_start_in -= delta
		if _start_in < 0.0:
			var versus: int = VERSUS.get(String(_opts.get("versus", "coop")), GameModeManager.GameMode.COOP)
			_net.start_match(versus, String(_opts.get("mode", "sprint")), int(_opts.get("ascension", 0)), int(_opts.get("seed", 4242)),
					String(_opts.get("difficulty", "standard")))
	if _rejoin_in >= 0.0:
		_rejoin_in -= delta
		if _rejoin_in < 0.0:
			_join()
	var manager: GameManager = Game.manager()
	if manager and manager.run_manager.is_active:
		_in_run += delta
		if manager.versus.in_duel:
			_in_duel += delta
		_cut_lines(delta)
	if _quit_in < 0.0:
		if _opts.has("crash-after") and _in_run >= float(_opts["crash-after"]):
			print("[net] %s: crashing on purpose after %.1fs in the run" % [_role, _in_run])
			OS.kill(OS.get_process_id())
		if (_opts.has("leave-after") and _in_run >= float(_opts["leave-after"])) \
				or (_role == "join" and _opts.has("leave-in-duel") and _in_duel >= 1.5):
			print("[net] %s: leaving on purpose after %.1fs in the run" % [_role, _in_run])
			quit(0)
			return true
	if _quit_in >= 0.0:
		_quit_in -= delta
		if _quit_in < 0.0:
			quit(_exit_code)
	return false


## takes the connection away from under the game, the way a router that
## restarts does, and gives it back later.
func _cut_lines(delta: float) -> void:
	var line: RelayPeer = _net.get("_relay")
	if _mend_in >= 0.0:
		_mend_in -= delta
		if _mend_in < 0.0 and line:
			line.set("_url", _server.websocket("/relay"))
	elif _cuts_left > 0 and line and (_in_duel >= 1.0 if _opts.has("cut-in-duel") else _in_run >= _next_cut):
		_cuts_left -= 1
		_next_cut += float(_opts.get("cut-after", 0.0))
		_mend_in = float(_opts.get("cut-for", 5.0))
		print("[net] %s: cutting the line for %.1fs, %.1fs into the run" % [_role, _mend_in, _in_run])
		line.set("_url", "ws://127.0.0.1:9") # nobody listens there
		(line.get("_ws") as WebSocketPeer).close(-1)
