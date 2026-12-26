class_name PlayerController
extends CharacterBody3D

# a player's body: what they are made of, where they look and what hurts them.
# PlayerMovement moves it. on the other players' computers it follows what its
# owner sends instead, and PlayerPuppet draws it.
#
# every tunable lives in `stats` (a StatBlock) so upgrades, mutations, combos
# and fracture events can each add and remove their own modifier without
# stepping on one another.

signal damaged(amount: int, info: DamageInfo)
signal died
signal death_defied

const STAND_HEIGHT: float = 1.8
const SLIDE_HEIGHT: float = 1.0
const HURT_GRACE: float = 0.08
const SOAK_GRACE: float = 0.35
const VOID_Y: float = -14.0
const MAX_PITCH: float = PI / 2.0 - 0.02
const BASE_STATS: Dictionary[StringName, float] = {
	&"max_health": 100.0,
	&"move_speed": 12.0,
	&"acceleration": 62.0,
	&"friction": 40.0,
	&"air_acceleration": 30.0,
	&"air_friction": 1.2,
	&"jump_force": 10.0,
	&"air_jumps": 0.0,
	&"gravity_scale": 1.0,
	&"dash_force": 28.0,
	&"dash_duration": 0.14,
	&"dash_cooldown": 0.6,
	&"dash_charges": 1.0,
	&"slide_friction": 2.2,
	&"damage_taken": 1.0,
	&"damage": 1.0,
	&"fire_rate": 1.0,
	&"crit_chance": 0.05,
	&"crit_mult": 2.0,
	&"weak_damage": 1.0,
	&"blast_damage": 1.0,
	&"blast_radius": 1.0,
	&"dot_damage": 1.0,
	&"heat_gain": 1.0,
	&"recoil": 1.0,
	&"swap_speed": 1.0,
	&"pickup_radius": 3.5,
	&"essence_gain": 1.0,
	&"orb_heal": 1.0,
	&"field_boon": 1.0,
	&"field_bane": 1.0,
	&"combo_time": 1.0,
	&"ability_charge": 1.0,
	&"fov_bias": 0.0,
}

var stats: StatBlock = StatBlock.new()
var input: InputProvider = InputProvider.new()
var movement: PlayerMovement

var health: int = 100
var is_dead: bool = false
## extra lives against a killing blow (second wind upgrade)
var lethal_guards: int = 0
## callables (info: DamageInfo) -> float multiplier, for conditional defences
var damage_filters: Array[Callable] = []
var controls_locked: bool = false

var mouse_sensitivity: float = 0.002
var invert_mouse_y: bool = false
var gamepad_look_sensitivity: float = 3.0
## AimAssist level; only acts while the player is on a controller
var aim_assist: int = AimAssist.OFF
## the enemy aim assist helped with on the last frame, or null
var aim_assist_target: EnemyBase = null

## what stands over this one's head on the other players' screens. the host
## gives out the names, see NetworkManager
var display_name: String = "player"
## the connection of whoever plays this one is down
var is_away: bool = false
## brood familiars this player has, set by their own upgrades
var familiar_count: int = 0

# what the owner sends and the others follow
var sync_position: Vector3 = Vector3.ZERO
var sync_rotation_y: float = 0.0
var sync_head_rotation_x: float = 0.0
var sync_velocity: Vector3 = Vector3.ZERO
## bit 0 sliding, bit 1 dashing, bits 2-4 how many brood familiars orbit
var sync_flags: int = 0

var _invuln_timer: float = 0.0
var _puppet: PlayerPuppet

@onready var head: Node3D = $Head
@onready var _collision: CollisionShape3D = $CollisionShape3D
@onready var _camera: PlayerCamera = $Head/Camera3D

var max_health: int:
	get:
		return maxi(1, int(round(stats.value(&"max_health"))))


func _init() -> void:
	for key: StringName in BASE_STATS:
		stats.set_base(key, BASE_STATS[key])
	movement = PlayerMovement.new(self)


func _ready() -> void:
	add_to_group("player")
	collision_layer = Layers.PLAYER
	collision_mask = PlayerMovement.MASK
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(50.0)
	# sliding resizes it, so each player needs a shape of their own
	_collision.shape = _collision.shape.duplicate()

	health = max_health
	stats.changed.connect(_on_stat_changed)

	sync_position = global_position
	sync_rotation_y = rotation.y
	sync_head_rotation_x = head.rotation.x

	if _is_ours():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		apply_settings(GameSettings.load_settings())
		_camera.current = true
	else:
		_puppet = PlayerPuppet.new(self)
		add_child(_puppet)
	if Game.players():
		Game.players().register_player(self)


func _exit_tree() -> void:
	if Game.players():
		Game.players().unregister_player(self)


func _is_ours() -> bool:
	return not Game.is_online() or is_multiplayer_authority()


## convenience for the many readers that only want the final number.
func stat(key: StringName) -> float:
	return stats.value(key)


func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func is_invulnerable() -> bool:
	return _invuln_timer > 0.0


func grant_invulnerability(seconds: float) -> void:
	_invuln_timer = maxf(_invuln_timer, seconds)


func apply_settings(settings: GameSettings) -> void:
	mouse_sensitivity = settings.mouse_sensitivity
	invert_mouse_y = settings.invert_mouse_y
	gamepad_look_sensitivity = settings.pad_sensitivity
	aim_assist = settings.aim_assist
	movement.toggle_slide = settings.toggle_slide
	PlayerPuppet.show_tags = settings.name_tags
	_camera.apply_settings(settings)


## restores the body for a fresh run. modifiers are cleared by whoever owns them.
func reset_for_run(spawn_position: Vector3) -> void:
	is_dead = false
	movement.reset()
	lethal_guards = 0
	damage_filters.clear()
	velocity = Vector3.ZERO
	global_position = spawn_position
	_invuln_timer = 0.0
	controls_locked = false
	health = max_health


func teleport(to: Vector3) -> void:
	global_position = to
	velocity = Vector3.ZERO
	sync_position = to


func apply_impulse(impulse: Vector3) -> void:
	velocity += impulse


func crouch(down: bool) -> void:
	var capsule: CapsuleShape3D = _collision.shape as CapsuleShape3D
	capsule.height = SLIDE_HEIGHT if down else STAND_HEIGHT
	_collision.position.y = -(STAND_HEIGHT - SLIDE_HEIGHT) * 0.5 if down else 0.0


## while their connection is down a player stands there, out of everybody's reach.
func set_away(away: bool) -> void:
	if away == is_away:
		return
	is_away = away
	if away:
		remove_from_group("player")
		Game.players().unregister_player(self)
	else:
		add_to_group("player")
		Game.players().register_player(self)
	collision_layer = 0 if away else Layers.PLAYER


# --- each frame -------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not _is_ours() or is_dead or controls_locked:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		_look(-motion.screen_relative.x * mouse_sensitivity, -motion.screen_relative.y * mouse_sensitivity)


func _physics_process(delta: float) -> void:
	if not _is_ours():
		_puppet.follow(delta)
		return
	_invuln_timer = maxf(0.0, _invuln_timer - delta)
	movement.cool_down(delta)
	if global_position.y < VOID_Y:
		_recover_from_void()
	if is_dead:
		movement.fall(delta)
	else:
		_turn_view(delta)
		movement.move(delta)
	_write_sync()


func _look(yaw: float, pitch: float) -> void:
	rotate_y(yaw)
	if invert_mouse_y:
		pitch = -pitch
	head.rotation.x = clampf(head.rotation.x + pitch, -MAX_PITCH, MAX_PITCH)


## the stick, and what aim assist adds to it.
func _turn_view(delta: float) -> void:
	var look: Vector2 = input.get_look_vector() if not controls_locked else Vector2.ZERO
	var help: Dictionary = AimAssist.help(self, look, delta)
	aim_assist_target = help.target
	if look != Vector2.ZERO:
		# the stick turns slower up and down than side to side, as pads usually do
		var turn: float = gamepad_look_sensitivity * float(help.slow) * delta
		_look(-look.x * turn, -look.y * turn * 0.7)
	if help.yaw != 0.0 or help.pitch != 0.0:
		rotate_y(help.yaw)
		head.rotation.x = clampf(head.rotation.x + float(help.pitch), -MAX_PITCH, MAX_PITCH)


func _write_sync() -> void:
	sync_position = global_position
	sync_rotation_y = rotation.y
	sync_velocity = velocity
	sync_head_rotation_x = head.rotation.x
	sync_flags = (1 if movement.is_sliding else 0) | (2 if movement.is_dashing else 0) | (mini(familiar_count, 7) << 2)


# --- health -----------------------------------------------------------------------

func take_damage(amount: int, info: DamageInfo = null) -> void:
	if is_away:
		return
	if not _is_ours():
		# the caller (an enemy on the host, a hazard on another peer) does not
		# own this player; mutating health here would be overwritten by the
		# next sync from the real owner, so send it there.
		# the enemy that struck goes by name: enemies carry the same names on
		# every peer, so the owner can answer it (spined hide, the hit arc)
		var attacker: String = ""
		if info and is_instance_valid(info.source) and (info.source as Node).is_in_group("enemies"):
			attacker = String((info.source as Node).name)
		_rpc_request_damage.rpc_id(get_multiplayer_authority(), amount, attacker)
		return
	_apply_damage_local(amount, info)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_damage(amount: int, attacker: String = "") -> void:
	# enemies and the room live on the host, so only the host has any business
	# sending this. every other peer hurts its own player directly.
	if not _is_ours() or multiplayer.get_remote_sender_id() != 1:
		return
	var info: DamageInfo = null
	var rooms: RoomController = Game.rooms()
	if not attacker.is_empty() and rooms:
		var source: Node = rooms.brood.get_node_or_null(NodePath(attacker.validate_node_name()))
		if source and source.is_in_group("enemies"):
			info = DamageInfo.make(clampi(amount, 0, 500), DamageInfo.KIND_MELEE, source)
			if source is Node3D:
				info.position = (source as Node3D).global_position
	_apply_damage_local(clampi(amount, 0, 500), info)


func _apply_damage_local(amount: int, info: DamageInfo) -> void:
	if is_dead or amount <= 0:
		return
	var forced: bool = info != null and info.ignore_invulnerable
	if _invuln_timer > 0.0 and not forced:
		return

	var mult: float = stats.value(&"damage_taken")
	for filter: Callable in damage_filters:
		if filter.is_valid():
			mult *= float(filter.call(info))
	if mult <= 0.0:
		# soaked whole. a moment of grace, so one swing cannot take the plate and the health under it
		grant_invulnerability(SOAK_GRACE)
		return
	var actual: int = maxi(1, int(round(amount * mult)))

	if actual >= health and lethal_guards > 0:
		lethal_guards -= 1
		health = maxi(1, int(max_health * 0.3))
		_invuln_timer = 2.0
		damaged.emit(0, info)
		death_defied.emit()
		return

	health = maxi(0, health - actual)
	if not forced:
		grant_invulnerability(HURT_GRACE)
	damaged.emit(actual, info)
	if health <= 0:
		is_dead = true
		movement.stop()
		died.emit()


## a price paid in health (the bargain room). never kills: stops at 1.
func pay_health(amount: int) -> int:
	if is_dead or amount <= 0:
		return 0
	var before: int = health
	health = maxi(1, health - amount)
	return before - health


func heal(amount: int) -> int:
	if is_dead or amount <= 0:
		return 0
	var before: int = health
	health = mini(health + amount, max_health)
	return health - before


func _on_stat_changed(key: StringName) -> void:
	if key == &"max_health":
		health = mini(health, max_health)
	elif key == &"dash_charges":
		movement.dash_charges_ready = mini(movement.dash_charges_ready, movement.dash_charges())


func _recover_from_void() -> void:
	# falling out of the arena costs health instead of ending the run outright
	teleport(Vector3(0, 3.0, 0))
	var info: DamageInfo = DamageInfo.make(15, DamageInfo.KIND_HAZARD)
	info.ignore_invulnerable = true
	_apply_damage_local(15, info)
