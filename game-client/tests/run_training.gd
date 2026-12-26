extends SceneTree

# goes through the first lesson and the training room the way a player would:
# does what each step asks for, tries everything on the bench, and looks
# whether any of it was kept.
#
#   godot --headless --fixed-fps 60 --path game-client -s res://tests/run_training.gd

const BotInput: Script = preload("res://tests/bot/bot_input.gd")
const TestCase: Script = preload("res://tests/unit/test_case.gd")
const FIRE_FOR: float = 4.0

var _t: RefCounted = TestCase.new()
var _modes: GameModeManager = GameModeManager.new()
var _game: GameManager
var _training: Training
var _player: PlayerController
var _input: InputProvider


func _initialize() -> void:
	PlayerProfile.save_path = "user://run_training_profile.cfg"
	GameSettings.save_path = "user://run_training_settings.cfg"
	for path: String in [PlayerProfile.save_path, GameSettings.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_modes.name = "GameModeManager"
	root.add_child(_modes)
	_run.call_deferred()


func _run() -> void:
	var profile: PlayerProfile = PlayerProfile.load_profile()
	profile.total_kills = 5
	profile.save()
	var kept: String = FileAccess.get_file_as_string(PlayerProfile.save_path)

	await _open(RunData.MODE_SPRINT)
	await _the_lesson()
	await _open(RunData.MODE_TRAINING)
	await _the_bench()
	await _weapons()
	await _upgrades()
	await _targets()
	await _death()
	_t.eq(FileAccess.get_file_as_string(PlayerProfile.save_path), kept, "nothing done in here is kept")

	for message: String in _t.failures:
		print("[training] FAIL %s" % message)
	print("[training] %d checks, %d failed" % [_t.checks, _t.failures.size()])
	print("[training] %s" % ("PASS" if _t.failures.is_empty() else "FAIL"))
	quit(0 if _t.failures.is_empty() else 1)


func _open(mode: StringName) -> void:
	if _game:
		_game.get_parent().free()
	_modes.run_mode = mode
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	_game = main.get_node("GameManager")
	_training = _game.training
	_player = _game.player
	_input = BotInput.new()
	_player.input = _input
	await _seconds(1.5)


func _seconds(time: float) -> void:
	var until: float = Game.clock + time
	while Game.clock < until:
		await physics_frame


func _within(time: float, what: String, met: Callable) -> void:
	var until: float = Game.clock + time
	while Game.clock < until and not met.call():
		await physics_frame
	_t.check(met.call(), what)


func _aim_at(target: Node3D) -> void:
	var to: Vector3 = (target.call("aim_point") as Vector3) - _player.head.global_position
	_player.rotation.y = atan2(-to.x, -to.z)
	_player.head.rotation.x = asin(to.normalized().y)


func _first(id: StringName) -> EnemyBase:
	var standing: Array = _training.call("_standing", id)
	return standing[0] if not standing.is_empty() else null


# --- the lesson -------------------------------------------------------------------

func _the_lesson() -> void:
	var lesson: MovementLesson = _training.lesson
	_t.check(lesson.is_on(), "the first run begins with the lesson")
	for i: int in MovementLesson.STEPS.size():
		if not _t.eq(lesson.index, i, "one step after the other"):
			return
		var id: StringName = lesson.step().id
		var until: float = Game.clock + 12.0
		while lesson.index == i and Game.clock < until:
			_do(id)
			await physics_frame
		_input.move = Vector2.ZERO
		_input.slide = false
		_input.shoot = false
		print("[training] %s: %.1f s" % [id, 12.0 - until + Game.clock])
	await physics_frame
	_t.check(not lesson.is_on(), "the lesson is over")
	_t.check(GameSettings.load_settings().has_seen_onboarding, "and does not come again")
	_t.eq(_game.run_manager.data.mode, RunData.MODE_SPRINT, "the run that was asked for begins")
	_t.check(not _training.is_on, "and the training room is gone")


## what somebody does who reads the step called `id`.
func _do(id: StringName) -> void:
	var movement: PlayerMovement = _player.movement
	match id:
		&"look":
			_player.rotation.y += 0.05
		&"run":
			_input.move = Vector2(0, -1)
			_player.rotation.y += 0.03
		&"jump":
			_input.queue_jump()
		&"dash":
			_input.queue_dash()
		&"slide", &"hop":
			_input.move = Vector2(0, -1)
			_player.rotation.y += 0.03
			_input.slide = _player.horizontal_speed() > 8.0
			if id == &"hop" and movement.is_sliding:
				_input.queue_jump()
		&"slam":
			if _player.is_on_floor():
				_input.queue_jump()
			elif _player.velocity.y < 2.0:
				_input.queue_slide_press()
		&"shoot":
			_aim_at(_first(&"still"))
			_input.shoot = true
		&"special":
			_aim_at(_first(&"still"))
			_input.queue_ability()


# --- the bench --------------------------------------------------------------------

func _the_bench() -> void:
	_t.check(not _training.lesson.is_on(), "no lesson for somebody who has had it")
	var bench: BenchUI = _training.get("_bench")
	_input.queue_interact()
	await _within(0.5, "the bench opens", bench.is_open)
	_t.check(paused, "and everything waits")
	for page: int in BenchUI.Page.values():
		(bench.get("_tabs")[page] as Button).pressed.emit()
		var tiles: Array[Node] = bench.get("_list").find_children("*", "BenchTile", true, false)
		_t.check(not tiles.is_empty(), "there is something on the page %s" % BenchUI.PAGE_NAMES[page])
		for tile: BenchTile in tiles:
			_t.check(tile.title.length() > 0, "with a name")
	var esc: InputEventAction = InputEventAction.new()
	esc.action = &"ui_cancel"
	esc.pressed = true
	bench._unhandled_input(esc)
	_t.check(not bench.is_open() and not paused, "and closes again")


func _weapons() -> void:
	_training.clear_the_range()
	_training.set_target(&"still", 1)
	await _seconds(1.5)
	for id: StringName in WeaponDefs.ORDER:
		_training.carry(0, id)
		await _seconds(0.5)
		var husk: EnemyBase = _first(&"still")
		_player.teleport(husk.global_position + Vector3(0, 1.0, 9.0))
		var until: float = Game.clock + FIRE_FOR
		var fired: int = 0
		while Game.clock < until:
			_aim_at(husk)
			# the lance goes off when the trigger is let go
			fired += 1
			_input.shoot = id != &"rail_lance" or fired % 70 < 62
			await physics_frame
		_input.shoot = false
		var meter: DamageMeter = _training.meter
		print("[training] %s: %d a second, best second %d" % [WeaponDefs.display_name(id), meter.per_second(), meter.best_second])
		_t.check(meter.per_second() > 10.0, "%s does damage" % WeaponDefs.display_name(id))
	_t.eq(_game.run_manager.data.total_enemies_killed, 0, "and a husk takes all of it")


func _stats() -> Dictionary:
	var out: Dictionary = {}
	for stat: StringName in PlayerController.BASE_STATS:
		out[stat] = snappedf(_player.stats.value(stat), 0.0001)
	return out


func _upgrades() -> void:
	await _seconds(2.0)
	_training.take_everything_off()
	var bare: Dictionary = _stats()
	for upgrade: Dictionary in UpgradeDefinitions.CATALOG:
		var most: int = UpgradeDefinitions.max_stacks(upgrade)
		_training.set_upgrade(upgrade.id, most)
		_t.eq(_game.upgrade_manager.stacks(upgrade.id), most, "%s goes on" % upgrade.name)
		_training.set_upgrade(upgrade.id, 0)
		_t.eq(_stats(), bare, "%s comes off again" % upgrade.name)
	for mutation: Dictionary in MutationDefinitions.CATALOG:
		_training.toggle_mutation(mutation.type)
		_t.check(_game.mutation_manager.has_mutation(mutation.type), "%s goes on" % mutation.name)
		_training.toggle_mutation(mutation.type)
		_t.eq(_stats(), bare, "%s comes off again" % mutation.name)
	for upgrade: Dictionary in UpgradeDefinitions.CATALOG:
		_training.upgrades[upgrade.id] = UpgradeDefinitions.max_stacks(upgrade)
	_training.set_upgrade(&"brutal_rounds", 5)
	_input.shoot = true
	for i: int in 180:
		_aim_at(_first(&"still"))
		await physics_frame
	_input.shoot = false
	print("[training] with every upgrade: %d a second" % _training.meter.per_second())
	_training.take_everything_off()
	_t.eq(_stats(), bare, "all of them come off")


# --- the range --------------------------------------------------------------------

func _targets() -> void:
	_training.clear_the_range()
	await _seconds(0.2)
	_t.eq(_game.room_controller.brood.living().size(), 0, "the range is clear")
	for kind: StringName in Dummy.KINDS:
		_training.set_target(kind, Training.MOST_OF_A_KIND)
	await _seconds(4.0)
	var places: Dictionary = {}
	for husk: Dummy in _game.room_controller.brood.living():
		places[husk.home] = true
	_t.eq(places.size(), Dummy.KINDS.size() * Training.MOST_OF_A_KIND, "every husk has a place of its own")
	_training.clear_the_range()

	for id: StringName in EnemyTypes.all_ids():
		_training.set_target(id, 1)
		await _within(2.0, "a %s comes" % id, func() -> bool: return _first(id) != null)
		await _seconds(EnemyBase.SPAWN_TIME + 0.1)
		var enemy: EnemyBase = _first(id)
		if not enemy:
			continue
		enemy.health.kill(DamageInfo.make(1, DamageInfo.KIND_BULLET, _player))
		await _within(4.0, "and another after it", func() -> bool: return _first(id) != null)
		_training.set_target(id, 0)
		await physics_frame
		_t.eq(_first(id), null, "and none when none is wanted")
		_training.clear_the_range()
	_training.set_elites(true)
	_training.set_target(&"chaser", 2)
	await _within(3.0, "two elites", func() -> bool:
		return _training.call("_standing", &"chaser").filter(func(e: EnemyBase) -> bool: return e.is_elite).size() == 2)


func _death() -> void:
	_training.set_upgrade(&"brutal_rounds", 2)
	_t.eq(_player.lethal_guards, 0, "nothing is left of the upgrades that were taken off")
	_player.take_damage(100000)
	_t.check(_player.is_dead, "dying is still possible")
	await _within(4.0, "and passes", func() -> bool: return not _player.is_dead)
	_t.check(_game.run_manager.is_active, "the run goes on")
	_t.eq(_player.health, _player.max_health, "in full health")
	_game.call("_on_restart")
	await _seconds(0.5)
	_t.eq(_game.upgrade_manager.stacks(&"brutal_rounds"), 2, "starting over keeps what was picked")
