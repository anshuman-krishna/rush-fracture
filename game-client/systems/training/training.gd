class_name Training
extends Node

# the training room. one room that never ends, no score, and nothing in it is
# kept. what the player carries and what stands on the range is whatever the
# bench says; the meter says what the one does to the other.

signal lesson_over
## the build or the targets are not what they were
signal changed

const UP_AFTER: float = 1.2
const GRACE: float = 1.5
const HOLD_TO_SKIP: float = 0.8
## a dead one is replaced this much later
const NEXT_IN: float = 1.5
## and this much after one another when several are missing
const GAP: float = 0.1
const MOST_OF_A_KIND: int = 10
const START_WITH: Dictionary[StringName, int] = {&"still": 3, &"strolling": 1}

var is_on: bool = false
var meter: DamageMeter = DamageMeter.new()
var lesson: MovementLesson

var weapons: Array[StringName] = []
## id -> how many
var upgrades: Dictionary[StringName, int] = {}
var mutations: Array[int] = []
## kinds of husk and types of enemy -> how many of them stand there
var targets: Dictionary[StringName, int] = {}
var elites: bool = false

var _player: PlayerController
var _weapons: WeaponManager
var _strip: Callable
var _up_in: float = -1.0
var _skip_held: float = 0.0
var _next_in: Dictionary[StringName, float] = {}
var _view: TrainingView
var _bench: BenchUI

@onready var _run: RunManager = $"../RunManager"
@onready var _rooms: RoomController = $"../RoomController"
@onready var _combat: Combat = $"../Combat"
@onready var _upgrades: UpgradeManager = $"../UpgradeManager"
@onready var _mutations: MutationManager = $"../MutationManager"
@onready var _announce: RoomAnnounce = $"../UI/RoomAnnounce"


func _ready() -> void:
	_run.run_started.connect(func(data: RunData) -> void:
		if data.mode == RunData.MODE_TRAINING:
			_open()
		else:
			_close())


## `strip` takes off everything a run gives the player and puts on what they own.
func bind(player: PlayerController, p_weapons: WeaponManager, strip: Callable) -> void:
	_player = player
	_weapons = p_weapons
	_strip = strip
	lesson = MovementLesson.new(player, p_weapons, _combat)
	lesson.over.connect(_on_lesson_over)


func _open() -> void:
	meter.reset()
	_up_in = -1.0
	_next_in.clear()
	if is_on:
		_rebuild.call_deferred()
		return
	is_on = true
	weapons = _weapons.ids()
	targets = START_WITH.duplicate()
	_rooms.brood.child_entered_tree.connect(_watch)
	var ui: Node = _announce.get_parent()
	_view = TrainingView.new(self)
	ui.add_child(_view)
	_bench = BenchUI.new(self)
	ui.add_child(_bench)


func _close() -> void:
	if not is_on:
		return
	is_on = false
	lesson.stop()
	_rooms.brood.child_entered_tree.disconnect(_watch)
	_view.queue_free()
	_bench.queue_free()


func _process(delta: float) -> void:
	if not is_on:
		return
	_keep_targets_up(delta)
	if _up_in >= 0.0:
		_up_in -= delta
		if _up_in < 0.0:
			_get_up()
	if lesson.is_on():
		lesson.tick(delta)
		_skip_held = _skip_held + delta if Input.is_action_pressed("interact") else 0.0
		if _skip_held >= HOLD_TO_SKIP:
			lesson.skip()
	elif _player.input.is_interact_pressed() and not UiModal.any_open():
		_bench.open()


func _on_lesson_over() -> void:
	_skip_held = 0.0
	var settings: GameSettings = GameSettings.load_settings()
	settings.has_seen_onboarding = true
	settings.save()
	lesson_over.emit()


## nobody stays dead in here.
func on_player_died() -> void:
	_up_in = UP_AFTER
	_announce.show_text("that would have been it", RoomAnnounce.COLOR_DANGER)


func _get_up() -> void:
	_player.is_dead = false
	_player.health = _player.max_health
	_player.teleport(_rooms.player_spawn_point(0))
	_player.grant_invulnerability(GRACE)


# --- the build --------------------------------------------------------------------

func carry(slot: int, id: StringName) -> void:
	var before: int = weapons.find(id)
	if before >= 0:
		weapons[before] = weapons[slot]
	weapons[slot] = id
	_rebuild()


func set_upgrade(id: StringName, count: int) -> void:
	upgrades[id] = count
	_rebuild()


func toggle_mutation(type: int) -> void:
	if mutations.has(type):
		mutations.erase(type)
	else:
		mutations.append(type)
	_rebuild()


func take_everything_off() -> void:
	upgrades.clear()
	mutations.clear()
	_rebuild()


## an upgrade cannot be taken back, so all of them come off and the ones that
## are wanted go on again.
func _rebuild() -> void:
	_weapons.set_loadout(weapons)
	_strip.call(_run.data.difficulty)
	var data: RunData = _run.data
	data.chosen_upgrades.clear()
	data.chosen_mutations.clear()
	for upgrade: Dictionary in UpgradeDefinitions.CATALOG:
		for i: int in upgrades.get(upgrade.id, 0):
			_upgrades.apply(upgrade)
			data.chosen_upgrades.append(upgrade)
	for mutation: Dictionary in MutationDefinitions.CATALOG:
		if mutations.has(mutation.type):
			_mutations.apply(mutation)
			data.chosen_mutations.append(mutation)
	_player.health = _player.max_health
	meter.reset()
	changed.emit()


# --- the targets ------------------------------------------------------------------

func set_target(id: StringName, count: int) -> void:
	targets[id] = clampi(count, 0, MOST_OF_A_KIND)
	_next_in.erase(id)
	var standing: Array[EnemyBase] = _standing(id)
	while standing.size() > targets[id]:
		_remove(standing.pop_back())
	changed.emit()


func set_elites(on: bool) -> void:
	elites = on
	for enemy: EnemyBase in _rooms.brood.living():
		if not enemy is Dummy:
			_remove(enemy)
	changed.emit()


func clear_the_range() -> void:
	targets.clear()
	for enemy: EnemyBase in _rooms.brood.living():
		_remove(enemy)
	Game.projectiles().clear_all()
	changed.emit()


static func _remove(enemy: EnemyBase) -> void:
	Vfx.ring(enemy.global_position, enemy.body_radius * 3.5, Skins.glow(enemy.skin_id), 0.3, 0.2, 0.25)
	enemy.queue_free()


func _standing(id: StringName) -> Array[EnemyBase]:
	var out: Array[EnemyBase] = []
	for enemy: EnemyBase in _rooms.brood.living():
		if enemy.is_queued_for_deletion():
			continue
		if (enemy as Dummy).kind == id if enemy is Dummy else enemy.type_id == id:
			out.append(enemy)
	return out


func _keep_targets_up(delta: float) -> void:
	if not _rooms.room_active:
		return
	for id: StringName in targets:
		var standing: Array[EnemyBase] = _standing(id)
		if standing.size() >= targets[id]:
			_next_in[id] = NEXT_IN
			continue
		_next_in[id] = _next_in.get(id, 0.0) - delta
		if _next_in[id] <= 0.0:
			_next_in[id] = GAP
			_put_up(id, standing)


func _put_up(id: StringName, standing: Array[EnemyBase]) -> void:
	var kind: int = Dummy.KINDS.find(id)
	if kind < 0:
		# summoned ones do not come back by themselves, and pay next to nothing
		_rooms.brood.spawn(id, EnemyTypes.random_affix() if elites else null, _rooms.open_ground(id), false)
		return
	var husk: Dummy = Dummy.create(id)
	husk.home = _free_place(kind, standing)
	husk.position = husk.home
	_rooms.brood.add_child(husk)
	husk.begin_spawn()


func _free_place(kind: int, standing: Array[EnemyBase]) -> Vector3:
	for i: int in MOST_OF_A_KIND:
		var place: Vector3 = TrainingGround.place_for(kind, i)
		if standing.all(func(husk: Dummy) -> bool: return husk.home != place):
			return place
	return TrainingGround.place_for(kind, 0)


## health loses what a hit really does: marks and shields are in it by then.
func _watch(node: Node) -> void:
	if node is EnemyBase:
		(node.get_node("HealthComponent") as HealthComponent).damaged.connect(_on_hurt)


func _on_hurt(amount: int, _left: int, info: DamageInfo) -> void:
	if info and info.source == _player:
		meter.add(amount, Game.clock)
