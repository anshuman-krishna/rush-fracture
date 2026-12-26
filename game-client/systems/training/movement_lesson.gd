class_name MovementLesson
extends RefCounted

# the controls, one at a time. a step is over when the player has done it, not
# when they have read it.

signal step_changed
signal over

## keys are input actions. the four directions share one entry, since a pad
## has one stick for them
const STEPS: Array[Dictionary] = [
	{"id": &"look", "say": "look around", "why": "they come from every side", "keys": [&"look"]},
	{"id": &"run", "say": "run", "why": "you are safest when you are fastest", "keys": [&"move"]},
	{"id": &"jump", "say": "jump", "why": "over rings on the floor, onto ledges", "keys": [&"jump"]},
	{"id": &"dash", "say": "dash", "why": "for that moment nothing can hurt you, and nothing is in your way", "keys": [&"dash"]},
	{"id": &"slide", "say": "run, and hold to slide", "why": "it starts faster than you can run", "keys": [&"slide"]},
	{"id": &"hop", "say": "jump out of a slide", "why": "you keep the speed. land, slide, jump again", "keys": [&"slide", &"jump"]},
	{"id": &"slam", "say": "jump, then slam down", "why": "it throws back whatever is close", "keys": [&"jump", &"slide"]},
	{"id": &"shoot", "say": "shoot the husk", "why": "the head takes more", "keys": [&"shoot"]},
	{"id": &"special", "say": "use the weapon's special", "why": "every weapon has one. it comes back by itself", "keys": [&"ability"]},
]
const TURN: float = TAU
const RUN: float = 25.0
const HITS: int = 8
## a jump this soon after the slide still counts as jumping out of it
const HOP_GRACE: float = 0.2

var index: int = -1
## how much of the current step is done, 0 to 1
var done: float = 0.0

var _player: PlayerController
var _yaw: float = 0.0
var _slid_at: float = -INF


func _init(player: PlayerController, weapons: WeaponManager, combat: Combat) -> void:
	_player = player
	player.movement.jumped.connect(_on_jumped)
	player.movement.dashed.connect(_on_did.bind(&"dash"))
	player.movement.slide_started.connect(_on_did.bind(&"slide"))
	player.movement.slammed.connect(func(_at: Vector3, _speed: float) -> void: _on_did(&"slam"))
	weapons.special_used.connect(func(_weapon: BaseWeapon) -> void: _on_did(&"special"))
	combat.enemy_hit.connect(func(_enemy: Node3D, _info: DamageInfo) -> void: _add(&"shoot", 1.0 / HITS))


func is_on() -> bool:
	return index >= 0


func step() -> Dictionary:
	return STEPS[index] if is_on() else {}


func begin() -> void:
	_go_to(0)


func stop() -> void:
	index = -1
	step_changed.emit()


func skip() -> void:
	if is_on():
		stop()
		over.emit()


func tick(delta: float) -> void:
	if not is_on():
		return
	if _player.movement.is_sliding:
		_slid_at = Game.clock
	_add(&"look", absf(angle_difference(_yaw, _player.rotation.y)) / TURN)
	_yaw = _player.rotation.y
	if _player.is_on_floor():
		_add(&"run", _player.horizontal_speed() * delta / RUN)


func _on_jumped() -> void:
	if Game.clock - _slid_at <= HOP_GRACE:
		_on_did(&"hop")
	_on_did(&"jump")


func _on_did(what: StringName) -> void:
	_add(what, 1.0)


func _add(what: StringName, amount: float) -> void:
	if step().get("id", &"") != what:
		return
	done = minf(1.0, done + amount)
	if done < 1.0:
		return
	if index + 1 < STEPS.size():
		_go_to(index + 1)
	else:
		stop()
		over.emit()


func _go_to(next: int) -> void:
	index = next
	done = 0.0
	_yaw = _player.rotation.y
	step_changed.emit()
