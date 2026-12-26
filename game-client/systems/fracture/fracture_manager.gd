class_name FractureManager
extends Node

# runs fracture events. every effect on the player is a stat modifier under
# the "fracture" key, so starting and ending an event can never clobber a
# change some other system made in the meantime.
#
# every fight gets one chance of an event, a few seconds in. online the host
# rolls for everybody, and each peer applies the event to its own player.

signal fracture_started(type: int)
signal fracture_ended(type: int)

const KEY: StringName = &"fracture"
const T: Dictionary = FractureDefinitions.FractureType
const DUPLICATION_CHANCE: float = 0.3

var active_fracture: int = -1
var fracture_timer: float = 0.0
var is_active: bool = false

var _player: PlayerController
var _chance_in: float = -1.0
var _explosion_timer: float = 0.0

@onready var _run: RunManager = $"../RunManager"
@onready var _rooms: RoomController = $"../RoomController"


func _ready() -> void:
	_rooms.enemy_killed.connect(_on_enemy_killed)


func bind(player: PlayerController) -> void:
	_player = player


func _process(delta: float) -> void:
	if not is_active:
		if _chance_in >= 0.0 and _run.is_active:
			_chance_in -= delta
			if _chance_in < 0.0:
				_try_trigger()
		return
	fracture_timer -= delta
	if fracture_timer <= 0.0:
		end_fracture()
		return
	if active_fracture == T.RANDOM_EXPLOSIONS:
		_explosion_timer -= delta
		if _explosion_timer <= 0.0:
			_explosion_timer = randf_range(0.9, 1.8)
			_spawn_eruption()


## a fight began.
func expect() -> void:
	_chance_in = randf_range(4.0, 8.0)


func _try_trigger() -> void:
	if not Game.is_host_or_solo() or not _rooms.room_active or is_active:
		return
	var chance: float = clampf(0.1 + (_run.data.current_room().difficulty - 1.0) * 0.07, 0.0, 0.3)
	if randf() > chance:
		return
	var types: Array = FractureDefinitions.EVENTS.keys()
	var type: int = types[randi() % types.size()]
	start_fracture(type)
	if Game.is_online():
		_rpc_start.rpc(type)


@rpc("authority", "call_remote", "reliable")
func _rpc_start(type: int) -> void:
	start_fracture(type)


func start_fracture(type: int) -> void:
	if is_active:
		end_fracture()
	active_fracture = type
	fracture_timer = FractureDefinitions.get_duration(type)
	is_active = true
	_apply(type)
	fracture_started.emit(type)


## ends the event, or the chance of one.
func end_fracture() -> void:
	_chance_in = -1.0
	if not is_active:
		return
	var ended: int = active_fracture
	_revert()
	active_fracture = -1
	is_active = false
	fracture_timer = 0.0
	fracture_ended.emit(ended)


func get_active_name() -> String:
	return FractureDefinitions.get_event_name(active_fracture) if is_active else ""


func get_time_remaining() -> float:
	return fracture_timer if is_active else 0.0


func get_time_ratio() -> float:
	if not is_active:
		return 0.0
	return clampf(fracture_timer / FractureDefinitions.get_duration(active_fracture), 0.0, 1.0)


func _apply(type: int) -> void:
	var rooms: RoomController = Game.rooms()
	if type == T.DOUBLE_SPEED_ENEMIES and rooms:
		rooms.brood.set_speed_mod(KEY, 1.7)
	if type == T.RANDOM_EXPLOSIONS:
		_explosion_timer = 1.0
	if not is_instance_valid(_player):
		return
	var s: StatBlock = _player.stats
	match type:
		T.VELOCITY_SURGE:
			s.set_mul(&"move_speed", KEY, 1.7)
			s.set_mul(&"dash_force", KEY, 1.4)
		T.UNSTABLE_GRAVITY:
			s.set_mul(&"gravity_scale", KEY, 0.4)
			s.set_mul(&"jump_force", KEY, 1.3)
		T.LOW_GRAVITY:
			s.set_mul(&"gravity_scale", KEY, 0.18)
			s.set_mul(&"jump_force", KEY, 1.15)
		T.VISION_DISTORTION:
			s.set_add(&"fov_bias", KEY, -32.0)
		T.BLOOD_FRENZY:
			s.set_mul(&"damage", KEY, 1.5)
			s.set_mul(&"damage_taken", KEY, 1.5)
		T.ESSENCE_STORM:
			s.set_mul(&"essence_gain", KEY, 3.0)


func _revert() -> void:
	var rooms: RoomController = Game.rooms()
	if rooms:
		rooms.brood.set_speed_mod(KEY, 1.0)
	if is_instance_valid(_player):
		_player.stats.remove_key(KEY)


func _on_enemy_killed(enemy: Node3D, _info: DamageInfo) -> void:
	if not is_active or active_fracture != T.ENEMY_DUPLICATION or not Game.is_host_or_solo():
		return
	if enemy.get("counts_for_room") == true and randf() < DUPLICATION_CHANCE:
		_rooms.spawn_duplicate_enemy()


## a marked circle near the player that goes off a moment later. it hurts
## whoever is standing in it, enemies included.
func _spawn_eruption() -> void:
	if not is_instance_valid(_player):
		return
	var angle: float = randf() * TAU
	var at: Vector3 = _player.global_position + Vector3(cos(angle), 0, sin(angle)) * randf_range(0.0, 9.0)
	at.y = 0.1
	var rooms: RoomController = Game.rooms()
	if rooms:
		at = rooms.clamp_to_arena(at, 1.0)
	var radius: float = 3.6
	var color: Color = SafeColors.for_danger(Color(1.0, 0.45, 0.1))
	Vfx.telegraph_circle(at, radius, 0.9, color)
	var player: PlayerController = _player
	var token: int = rooms.room_token if rooms else 0
	get_tree().create_timer(0.9).timeout.connect(func() -> void:
		if is_instance_valid(rooms) and rooms.room_token != token:
			return
		Vfx.blast(at + Vector3(0, 0.5, 0), radius, color)
		Game.sfx_at(&"explosion_small", at, -5.0, 0.2)
		if is_instance_valid(player) and Vector2(player.global_position.x - at.x, player.global_position.z - at.z).length() <= radius:
			player.take_damage(12, DamageInfo.make(12, DamageInfo.KIND_HAZARD))
		var combat: Combat = Game.combat()
		if combat:
			combat.blast(at, radius, 40.0, {"can_proc": false})
	)
