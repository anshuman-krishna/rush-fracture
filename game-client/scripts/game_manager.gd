class_name GameManager
extends Node

# puts a run together: starts it, leads the player from room to room and ends
# it. what happens on the way is up to others: Party agrees with the other
# players, Rewards pays for a room and Doors leads out of it, Reactions answers
# what goes on in a fight, Versus, Deadline and Training add what their modes
# need, Ghost is the run before this one, and RunResults adds it all up.

const DEATH_PAUSE: float = 0.6
const QUICK_RESTART_HOLD: float = 1.0

@onready var player_manager: PlayerManager = $"../PlayerManager"
@onready var player_spawner: PlayerSpawner = $"../PlayerSpawner"
@onready var run_manager: RunManager = $"../RunManager"
@onready var room_controller: RoomController = $"../RoomController"
@onready var upgrade_manager: UpgradeManager = $"../UpgradeManager"
@onready var fracture_manager: FractureManager = $"../FractureManager"
@onready var combo_tracker: ComboTracker = $"../ComboTracker"
@onready var mutation_manager: MutationManager = $"../MutationManager"
@onready var difficulty_tracker: DifficultyTracker = $"../DifficultyTracker"
@onready var audio: AudioManager = $"../AudioManager"
@onready var game_feel: GameFeel = $"../GameFeel"
@onready var combat: Combat = $"../Combat"
@onready var party: Party = $"../Party"
@onready var perks: Perks = $"../Perks"
@onready var reactions: Reactions = $"../Reactions"
@onready var rewards: Rewards = $"../Rewards"
@onready var doors: Doors = $"../Doors"
@onready var standings: Standings = $"../Standings"
@onready var versus: Versus = $"../Versus"
@onready var deadline: Deadline = $"../Deadline"
@onready var training: Training = $"../Training"
@onready var ghost: Ghost = $"../Ghost"
@onready var results: RunResults = $"../RunResults"
@onready var damage_vignette: DamageVignette = $"../UI/DamageVignette"
@onready var hud: Hud = $"../UI/Hud"
@onready var room_announce: RoomAnnounce = $"../UI/RoomAnnounce"
@onready var scoreboard: Scoreboard = $"../UI/Scoreboard"
@onready var summary_ui: RunSummaryUI = $"../UI/RunSummary"
@onready var pause_menu: PauseMenu = $"../UI/PauseMenu"

var player: PlayerController
var weapon_manager: WeaponManager
var network_manager: NetworkManager
var game_mode: GameModeManager
var connection_hold: ConnectionHold

var _profile: PlayerProfile
var _settings: GameSettings
## why the session with the others is over, once it is
var _session_over: String = ""
var _death_timer: float = -1.0
var _restart_hold: float = 0.0


# --- setup ------------------------------------------------------------------------

func _enter_tree() -> void:
	# every node's _enter_tree runs before any node's _ready, so by the time
	# anything in the scene starts up, the shared registry is already filled
	var main: Node = get_parent()
	Game.register(self, main.get_node("PlayerManager"), main.get_node("RoomController"), main.get_node("AudioManager"),
		main.get_node("GameFeel"), main.get_node("Combat"), main.get_node("Fx") as Node3D, main.get_node("RunManager"))
	Game.set_projectiles(main.get_node("Projectiles"))
	if Game.is_online() and main.has_node("Player"):
		main.get_node("Player").set_multiplayer_authority(Game.peer_id())


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	Game.clear()


func _ready() -> void:
	InputSetup.ensure()
	_profile = PlayerProfile.load_profile()
	_settings = GameSettings.load_settings()
	Game.set_hud(hud)

	_find_session()
	player = player_manager.get_primary_player()
	weapon_manager = player_manager.get_primary_weapon_manager()
	if not player or not weapon_manager:
		push_error("game manager: no local player in the scene")
		return
	weapon_manager.set_skin(_profile.skin)
	weapon_manager.set_loadout(_profile.loadout)
	_apply_settings()

	player.died.connect(_on_player_died)
	run_manager.room_entered.connect(_on_room_entered)
	run_manager.room_cleared.connect(_on_room_cleared)
	run_manager.run_failed.connect(_on_run_ended)
	run_manager.run_completed.connect(_on_run_ended)
	room_controller.all_enemies_dead.connect(party.clear_room)

	party.start_due.connect(_start_run)
	party.run_received.connect(_begin_run)
	party.kept_waiting.connect(func() -> void: hud.show_prompt("the others are still loading"))
	party.held_up.connect(func() -> void: hud.show_prompt("waiting for the others to choose"))
	party.curse_changed.connect(func() -> void: room_controller.brood.set_speed_mod(&"cursed", 1.0 + party.curse()))
	upgrade_manager.enemy_speed_bonus_changed.connect(party.set_curse)
	rewards.all_taken.connect(_on_rewards_taken)
	doors.taken.connect(party.take_door)
	versus.duel_began.connect(_close_panels)
	versus.decided.connect(_show_summary)
	deadline.ran_out.connect(func() -> void:
		room_announce.show_text("out of time", Color(1.0, 0.3, 0.2))
		party.fail_run())

	summary_ui.restart_requested.connect(func() -> void:
		game_mode.raced_seed = 0
		_on_restart())
	summary_ui.race_requested.connect(func(seed_value: int) -> void:
		game_mode.raced_seed = seed_value
		_on_restart())
	summary_ui.menu_requested.connect(_leave_to_menu)
	pause_menu.restart_requested.connect(_on_restart)
	pause_menu.main_menu_requested.connect(_leave_to_menu)
	pause_menu.settings_changed.connect(func() -> void:
		_settings = GameSettings.load_settings()
		_apply_settings())

	combat.bind(player)
	combat.pvp_manager = versus.pvp
	upgrade_manager.bind(player, weapon_manager)
	mutation_manager.bind(player, weapon_manager)
	fracture_manager.bind(player)
	combo_tracker.bind(player)
	perks.bind(player, weapon_manager)
	reactions.bind(player, game_mode)
	rewards.bind(player)
	training.bind(player, weapon_manager, _strip_build)
	ghost.bind(player)
	results.bind(player)
	hud.bind(player, weapon_manager, run_manager, combo_tracker, fracture_manager)
	hud.bind_upgrades(upgrade_manager)
	hud.bind_deadline(deadline)
	hud.bind_ghost(ghost)
	hud.bind_pvp(versus.pvp)
	if network_manager:
		hud.bind_network(network_manager)
	hud.accent = Skins.accent(_profile.skin)

	if _settings.has_seen_onboarding or game_mode.run_mode == RunData.MODE_TRAINING:
		party.i_am_ready.call_deferred()
	elif Game.is_online():
		# the others are not kept waiting for a lesson
		_toast("new here? the pause menu shows every control, and the training room teaches them.", 8.0)
		party.i_am_ready.call_deferred()
	else:
		_teach_first.call_deferred()


func _find_session() -> void:
	game_mode = get_node_or_null("/root/GameModeManager") as GameModeManager
	if not game_mode:
		# started straight into the run scene (tests, editor): default options
		game_mode = GameModeManager.new()
		game_mode.name = "GameModeManager"
		get_tree().root.add_child.call_deferred(game_mode)
	network_manager = get_node_or_null("/root/NetworkManager") as NetworkManager
	if network_manager:
		party.bind(network_manager)
		standings.bind(game_mode, network_manager)
		scoreboard.bind(game_mode, network_manager, player_manager, standings)
		network_manager.server_disconnected.connect(_on_session_over)
	versus.bind(game_mode, network_manager)
	if not Game.is_online():
		return

	connection_hold = ConnectionHold.new(network_manager, func() -> bool: return versus.in_duel)
	connection_hold.leave_requested.connect(_leave_to_menu)
	pause_menu.get_parent().add_child.call_deferred(connection_hold)
	player_spawner.setup(get_parent(), network_manager)
	var mine: PlayerController = get_parent().get_node_or_null("Player") as PlayerController
	if mine:
		player_spawner.adopt_player(network_manager.local_peer_id, mine)
	# this runs inside the scene's own setup, when nothing can be added to it
	# yet, so the other players' bodies go in right after
	for id: int in network_manager.connected_peers:
		if id != network_manager.local_peer_id:
			player_spawner.spawn_for_peer.call_deferred(id)


func _apply_settings() -> void:
	var fx: Vfx = Vfx.inst()
	if fx:
		fx.numbers_enabled = _settings.damage_numbers
	game_feel.freeze_strength = _settings.hit_stop
	room_controller.look.set_quality(_settings.quality)
	player.apply_settings(_settings)
	hud.ui_scale = _settings.hud_scale
	hud.crosshair_style = _settings.crosshair_style
	hud.crosshair_size = _settings.crosshair_size
	hud.crosshair_color = _settings.crosshair_color
	hud.show_fps = _settings.show_fps
	doors.auto_continue = _settings.auto_continue
	ghost.enabled = _settings.race_ghost
	_settings.apply()
	get_tree().call_group(SafeColors.PAINTED, &"repaint")


## somebody's first run: the training room comes before it, and the run they
## asked for begins when the lesson is over.
func _teach_first() -> void:
	_begin_run({"mode": RunData.MODE_TRAINING, "seed": 0, "ascension": 0, "difficulty": String(Difficulty.DEFAULT), "players": 1})
	training.lesson_over.connect(party.i_am_ready, CONNECT_ONE_SHOT)
	training.lesson.begin()


# --- per-frame --------------------------------------------------------------------

func _process(delta: float) -> void:
	_tick_quick_restart(delta)
	if _death_timer >= 0.0:
		_death_timer -= delta
		if _death_timer < 0.0 and run_manager.is_active:
			if Game.is_online():
				room_announce.show_text("you are down", Color(1.0, 0.2, 0.15))
			party.report_down()


## solo: holding R (Y on a pad) for a second starts the run over, without
## going through the pause menu. never online, never with a panel open.
func _tick_quick_restart(delta: float) -> void:
	var held: bool = Input.is_action_pressed("reroll") and not Game.is_online() \
			and run_manager.is_active and not UiModal.any_open()
	if not held:
		_restart_hold = 0.0
		return
	if _restart_hold == 0.0:
		_toast("keep holding to restart the run", 1.2)
	_restart_hold += delta
	if _restart_hold >= QUICK_RESTART_HOLD:
		_restart_hold = 0.0
		_on_restart()


func _toast(text: String, seconds: float) -> void:
	var watch: AppWatch = get_node_or_null("/root/" + AppWatch.NODE_NAME) as AppWatch
	if watch:
		watch.toast(text, seconds)


# --- starting a run ---------------------------------------------------------------

func _start_run() -> void:
	var cfg: Dictionary = _choose_run()
	_begin_run(cfg)
	party.send_run(cfg)


func _choose_run() -> Dictionary:
	var mode: StringName = RunData.MODE_VERSUS if game_mode.is_versus() else game_mode.run_mode
	var seed_value: int = game_mode.raced_seed if game_mode.raced_seed != 0 else game_mode.custom_seed
	var chosen: bool = seed_value != 0 and mode != RunData.MODE_DAILY
	if mode == RunData.MODE_DAILY:
		seed_value = GameModeManager.daily_seed()
	elif seed_value == 0:
		seed_value = randi() % GameModeManager.MAX_SEED + 1
	var cfg: Dictionary = {
		"mode": mode,
		"seed": seed_value,
		"ascension": game_mode.ascension if mode != RunData.MODE_VERSUS else 0,
		"difficulty": String(game_mode.difficulty if mode != RunData.MODE_VERSUS else Difficulty.DEFAULT),
		"players": maxi(1, player_manager.get_player_count()),
		"chosen_seed": chosen,
	}
	if mode == RunData.MODE_BOSS_RUSH:
		# plain strings: this goes to every peer
		cfg["rush_bosses"] = RoomGenerator.rush_lineup(game_mode.rush_lineup).map(func(id: StringName) -> String: return String(id))
		cfg["rush_level"] = RoomGenerator.rush_level(game_mode.rush_level)
	return cfg


## every player's own game does this, with the host's choice of run.
func _begin_run(cfg: Dictionary) -> void:
	if Game.is_online():
		# every peer has the scene loaded by now
		player_spawner.set_replicating(true)
	if connection_hold:
		connection_hold.enabled = true
	_death_timer = -1.0
	versus.stop()
	_close_panels()
	game_feel.reset()
	fracture_manager.end_fracture()
	combo_tracker.reset_run()
	difficulty_tracker.reset()
	combat.reset_totals()
	var difficulty: StringName = Difficulty.valid(cfg.difficulty)
	_strip_build(difficulty)
	room_controller.brood.player_count = int(cfg.players)
	room_controller.brood.health_scale = Difficulty.value(difficulty, "enemy_health")
	room_controller.brood.set_speed_mod(&"difficulty", Difficulty.value(difficulty, "enemy_speed"))
	player.reset_for_run(Vector3(0, 2, 0))
	if cfg.mode == RunData.MODE_DAILY:
		_profile.daily_last_played = GameModeManager.daily_key()

	Game.sfx(&"run_start", -3.0)
	RunReporter.shared(get_tree()).follow(run_manager, cfg, ServerAddress.from_settings(_settings),
			func() -> int: return combo_tracker.best_combo)
	if cfg.mode == RunData.MODE_VERSUS:
		run_manager.start_run_with_floors(RaceGenerator.generate(int(cfg.seed), int(cfg.players)), cfg)
	else:
		run_manager.start_run(cfg)
	# the first room has already asked for its own track; line up the rest
	var places: Dictionary = {}
	for options: Array in run_manager.data.floors:
		for r: RunData.RoomData in options:
			places[r.biome] = true
	for place: StringName in places:
		audio.prepare_music(place)


## takes off everything a run gives the player, and puts on what they own.
func _strip_build(difficulty: StringName) -> void:
	upgrade_manager.reset()
	RoomConditions.clear_player(player.stats)
	mutation_manager.reset()
	weapon_manager.reset_for_run()
	player.stats.clear_modifiers()
	perks.begin_run(_profile)
	Difficulty.apply_to_player(difficulty, player.stats)


# --- rooms ------------------------------------------------------------------------

func _on_room_entered(room: RunData.RoomData) -> void:
	_close_panels()
	# solo only: nudge the room toward how the run has been going. in co-op
	# every peer must build the same room, so the budget is left alone.
	if not Game.is_online() and not room.metadata.has("tuned") and room.enemy_budget > 0.0:
		room.metadata["tuned"] = true
		room.enemy_budget *= difficulty_tracker.get_difficulty_modifier()

	room_controller.drops.bank()
	room_controller.enter_room(room)
	RoomConditions.apply_to_player(RoomConditions.of(room), player.stats)
	upgrade_manager.on_room_entered()

	if player.is_dead:
		# a downed co-op player gets back up for the next room
		player.is_dead = false
		player.health = maxi(1, int(player.max_health * 0.5))
	var index: int = maxi(0, player_manager.get_all_players().find(player))
	player.teleport(room_controller.player_spawn_point(index))

	hud.set_boss(null)
	audio.play_music(room.biome)
	if room.is_boss():
		audio.set_music_state(AudioManager.MusicState.BOSS)
	elif room.is_peaceful():
		audio.set_music_state(AudioManager.MusicState.CALM)
	else:
		audio.set_music_state(AudioManager.MusicState.COMBAT)
	_announce(room)
	if not room.is_boss() and not room.is_peaceful():
		fracture_manager.expect()
	difficulty_tracker.on_room_entered()


func _announce(room: RunData.RoomData) -> void:
	if room.type == RoomDefinitions.RoomType.TRAINING:
		return
	if room.is_boss():
		Game.sfx(&"boss_warning", 0.0)
		room_announce.show_boss_intro(BossDefs.display_name(room.boss_id), BossDefs.intro(room.boss_id))
		return
	var data: RunData = run_manager.data
	var condition: StringName = RoomConditions.of(room)
	room_announce.show_room_enter(room, data.current_room_index + 1, data.total_rooms())
	if condition != &"":
		room_announce.show_subtitle(RoomConditions.sentence(condition), RoomConditions.color(condition))
	elif data.current_room_index == 0 or data.room_sequence[data.current_room_index - 1].act != room.act:
		room_announce.show_subtitle(tr("act %d: %s. %s") % [room.act + 1, Biome.display_name(room.biome), Biome.tagline(room.biome)])


func _on_room_cleared(room: RunData.RoomData) -> void:
	fracture_manager.end_fracture()
	difficulty_tracker.on_room_cleared()
	audio.set_music_state(AudioManager.MusicState.CALM)
	if not room.is_peaceful():
		room_announce.show_room_clear()
		Game.sfx(&"room_clear", -3.0)
	if not versus.on_room_cleared():
		rewards.pay_for(room)


func _on_rewards_taken() -> void:
	if run_manager.data.is_final_room():
		party.complete_run()
		return
	doors.open(run_manager.data)
	# last of all: if the others were only waiting for this, it leads straight into the next room
	party.done_choosing()


func _close_panels() -> void:
	rewards.drop()
	doors.shut()


# --- the end ----------------------------------------------------------------------

func _on_player_died() -> void:
	damage_vignette.flash(3.0)
	Game.shake(12.0)
	game_feel.player_death_slowmo()
	_close_panels()
	if versus.in_duel:
		# a duel has a health pool of its own
		player.is_dead = false
		player.health = 1
	elif training.is_on:
		training.on_player_died()
	else:
		_death_timer = DEATH_PAUSE


func _on_run_ended(data: RunData) -> void:
	_close_panels()
	fracture_manager.end_fracture()
	combo_tracker.reset()
	data.run_tags = RunTags.generate(data, combo_tracker.best_combo)
	_show_summary(false)


func _show_summary(won_duel: bool) -> void:
	audio.set_music_state(AudioManager.MusicState.CALM)
	if connection_hold:
		connection_hold.enabled = false
	var numbers: Dictionary = results.settle(_profile, won_duel)
	numbers["report"] = RunReporter.shared(get_tree()).current
	numbers["session_over"] = _session_over
	numbers["ghost"] = ghost.verdict()
	numbers["race_seed"] = ghost.seed_to_race()
	summary_ui.show_summary(run_manager.data, numbers)


func _on_restart() -> void:
	if training.is_on and training.lesson.is_on():
		training.lesson.begin()
		return
	game_feel.reset()
	_close_panels()
	summary_ui.hide_panel()
	versus.stop()
	room_controller.clear_current_room()
	_profile = PlayerProfile.load_profile()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if Game.is_host_or_solo():
		_start_run()


func _leave_to_menu() -> void:
	game_feel.reset()
	get_tree().paused = false
	fracture_manager.end_fracture()
	versus.stop()
	room_controller.clear_current_room()
	if network_manager:
		network_manager.disconnect_game()
	var err: Error = get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
	if err != OK:
		push_error("failed to change scene to main_menu: %s" % error_string(err))


## the host is gone, or our own connection is and did not come back. a run in
## progress ends here with everything it earned; the menu says why otherwise.
func _on_session_over() -> void:
	get_tree().paused = false
	if not summary_ui.is_open() and (game_mode.is_versus() or not run_manager.is_active):
		_leave_to_menu()
		return
	_session_over = network_manager.last_error
	network_manager.last_error = ""
	if summary_ui.is_open():
		summary_ui.session_over(_session_over)
	else:
		run_manager.fail_run()
