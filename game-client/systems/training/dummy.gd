class_name Dummy
extends EnemyBase

# something to shoot at: a dried-out shell of the brood. it takes a hit like
# any live one, never runs out of health and is whole again when left alone.

const KINDS: Array[StringName] = [&"still", &"strolling", &"armoured"]
const NAMES: Dictionary[StringName, String] = {
	&"still": "husk",
	&"strolling": "strolling husk",
	&"armoured": "armoured husk",
}
const BODY: Dictionary = {
	"name": "husk", "radius": 0.4, "height": 1.8, "health": 400, "speed": 4.5, "damage": 1,
	"essence": 0, "mass": 1.0, "weak": 0.8,
}
const MODEL: String = "res://assets/models/grafted-brood-shooter.glb"
const ARMOUR: int = 200
const MENDS_AFTER: float = 2.0
## how far a strolling one goes to either side
const STROLL: float = 5.0
const AT_HOME: float = 0.25

var kind: StringName = &"still"
var home: Vector3

var _side: float = 1.0


static func create(p_kind: StringName) -> Dummy:
	var out: Dummy = Dummy.new()
	out.kind = p_kind
	out.type_id = &"husk"
	out.skin_id = &"husk"
	out.counts_for_room = false
	EnemyTypes.assemble(out, BODY, MODEL)
	if p_kind == &"armoured":
		(out.get_node("HealthComponent") as HealthComponent).set_shield(ARMOUR)
	return out


func _on_hurt(_amount: int, _info: DamageInfo) -> void:
	# health says so before it looks whether that was the end
	if health.current_health <= 0:
		health.current_health = health.max_health


func _tick_always(_delta: float) -> void:
	if Game.clock - health.last_damage > MENDS_AFTER:
		health.heal(health.max_health)
		health.shield = health.max_shield


func _ai(delta: float, _dist: float) -> void:
	_face_target(delta)
	var to: Vector3 = home
	if kind == &"strolling":
		to.x += _side * STROLL
	var way: Vector3 = to - global_position
	way.y = 0.0
	if way.length() > AT_HOME:
		_move(way.normalized(), speed(), 25.0, delta)
		return
	_brake(40.0, delta)
	_side = -_side
