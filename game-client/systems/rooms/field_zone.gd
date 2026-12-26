class_name FieldZone
extends Area3D

# a marked patch of floor that changes whoever stands in it: hits harder,
# moves faster, takes less. it does the same to the brood as to you, so a
# field is somewhere to fight from, somewhere to keep them out of, or
# somewhere to drag them into.
#
# every peer builds its own copy from the room seed. each copy changes only
# the player that peer owns, and only the host's copy changes enemies.

const TICK: float = 0.3
const LINGER: float = 0.7
const GROUP: StringName = &"field_zones"

## stat   the player stat the field multiplies (and the enemy stat or status)
## enemy  how the same thing is done to an enemy: [status id, power]
const KINDS: Dictionary = {
	&"surge": {
		"name": "surge field", "text": "+30% damage", "color": Color(1.0, 0.45, 0.2),
		"stat": &"damage", "factor": 1.3, "enemy": [&"empower", 0.3],
	},
	&"damp": {
		"name": "dampening field", "text": "-30% damage", "color": Color(0.6, 0.62, 0.8),
		"stat": &"damage", "factor": 0.7, "enemy": [&"weaken", 0.3],
	},
	&"haste": {
		"name": "slipstream", "text": "+30% speed", "color": Color(0.3, 0.9, 1.0),
		"stat": &"move_speed", "factor": 1.3, "enemy": [&"haste", 0.3],
	},
	&"mire": {
		"name": "mire", "text": "-35% speed", "color": Color(0.7, 0.5, 0.25),
		"stat": &"move_speed", "factor": 0.65, "enemy": [&"slow", 0.35],
	},
	&"ward": {
		"name": "ward", "text": "30% less damage taken", "color": Color(0.9, 0.92, 1.0),
		"stat": &"damage_taken", "factor": 0.7, "enemy": [&"ward", 0.3],
	},
	&"frail": {
		"name": "frail ground", "text": "30% more damage taken", "color": Color(1.0, 0.3, 0.75),
		"stat": &"damage_taken", "factor": 1.3, "enemy": [&"frail", 0.3],
	},
	&"mend": {
		"name": "mending pool", "text": "slowly heals", "color": Color(0.4, 1.0, 0.5),
		"heal": 1, "enemy_heal": 0.007,
	},
}

var kind: StringName = &"surge"
var radius: float = 3.5

var _tick: float = 0.0
var _key: StringName = &""
var _players: Array[PlayerController] = []
var _disc: MeshInstance3D
var _rim: MeshInstance3D
var _inner: MeshInstance3D
var _tag: Label3D
var _light: OmniLight3D
var _phase: float = 0.0


static func create(p_kind: StringName, p_radius: float) -> FieldZone:
	var z: FieldZone = FieldZone.new()
	z.kind = p_kind if KINDS.has(p_kind) else &"surge"
	z.radius = p_radius
	return z


static func display_name(id: StringName) -> String:
	return Words.of(KINDS[id].name)


static func effect_text(id: StringName) -> String:
	return Words.of(KINDS[id].text)


static func color_of(id: StringName) -> Color:
	var def: Dictionary = KINDS[id]
	return SafeColors.for_help(def.color) if helps(def) else SafeColors.for_burden(def.color)


## taking less damage is good; everything else is good when it goes up.
static func helps(def: Dictionary) -> bool:
	if def.has("heal"):
		return true
	var factor: float = def.factor
	return factor < 1.0 if def.stat == &"damage_taken" else factor > 1.0


func _ready() -> void:
	add_to_group(GROUP)
	collision_layer = 0
	collision_mask = Layers.PLAYER | Layers.ENEMY
	monitorable = false
	_key = StringName("field:%d" % get_instance_id())

	var col: CollisionShape3D = CollisionShape3D.new()
	var shape: CylinderShape3D = CylinderShape3D.new()
	shape.radius = radius
	shape.height = 2.4
	col.shape = shape
	col.position.y = 1.2
	add_child(col)

	# a faint floor, a bright edge and an inner ring: a hazard is a filled
	# pool, a field is an outline you can read through
	_disc = _add_ring(0.0, radius, 0.0)
	_rim = _add_ring(0.93, radius, 0.01)
	_inner = _add_ring(0.9, radius * 0.55, 0.01)

	_tag = Label3D.new()
	_tag.text = "%s\n%s" % [display_name(kind), effect_text(kind)]
	_tag.font = UiKit.font_bold()
	_tag.font_size = 44
	_tag.pixel_size = 0.009
	_tag.outline_size = 10
	_tag.outline_modulate = Color(0, 0, 0, 0.8)
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.position.y = 2.7
	add_child(_tag)

	_light = OmniLight3D.new()
	_light.light_energy = 0.9
	_light.omni_range = radius * 1.6
	_light.shadow_enabled = false
	_light.position.y = 0.9
	add_child(_light)
	add_to_group(SafeColors.PAINTED)
	repaint()

	_tick = randf() * TICK


func _add_ring(hole: float, reach: float, height: float) -> MeshInstance3D:
	var out: MeshInstance3D = Vfx.make_flat(hole, Color.WHITE)
	out.scale = Vector3(reach, 1.0, reach)
	out.position.y = Vfx.GROUND_Y + height
	add_child(out)
	return out


func repaint() -> void:
	var tint: Color = color_of(kind)
	_disc.set_instance_shader_parameter("tint", Color(tint, 0.1))
	_rim.set_instance_shader_parameter("tint", Color(tint, 0.95))
	_inner.set_instance_shader_parameter("tint", Color(tint, 0.5))
	_tag.modulate = tint.lightened(0.25)
	_light.light_color = tint


func _exit_tree() -> void:
	for p: PlayerController in _players:
		_release(p)
	_players.clear()


## true while this peer's own player is standing in the field.
func holds(player: PlayerController) -> bool:
	return _players.has(player)


func _physics_process(delta: float) -> void:
	_phase += delta
	if _rim:
		var pulse: float = 1.0 + 0.025 * sin(_phase * 2.4)
		_rim.scale = Vector3(radius * pulse, 1.0, radius * pulse)

	_tick -= delta
	if _tick > 0.0:
		return
	_tick = TICK

	var def: Dictionary = KINDS[kind]
	var inside: Array[PlayerController] = []
	for body: Node3D in get_overlapping_bodies():
		if body.is_in_group("player"):
			if body.get("is_dead") == true or (Game.is_online() and not body.is_multiplayer_authority()):
				continue
			inside.append(body as PlayerController)
		elif body is EnemyBase and Game.is_host_or_solo():
			_affect_enemy(body as EnemyBase, def)

	for p: PlayerController in inside:
		if not _players.has(p):
			_players.append(p)
		_affect_player(p, def)
	for p: PlayerController in _players.duplicate():
		if not inside.has(p):
			_players.erase(p)
			_release(p)


func _affect_player(p: PlayerController, def: Dictionary) -> void:
	if not "stats" in p:
		return
	if def.has("stat"):
		p.stats.set_mul(def.stat, _key, player_factor(def, p.stats))
	if def.has("heal") and p.has_method("heal"):
		p.heal(maxi(1, int(round(float(def.heal) * p.stats.value(&"field_boon")))))


## the field's multiplier as this player feels it: their own stats can make
## a helpful field stronger and a harmful one weaker.
static func player_factor(def: Dictionary, stats: StatBlock) -> float:
	var strength: float = stats.value(&"field_boon") if helps(def) else stats.value(&"field_bane")
	return maxf(0.1, 1.0 + (float(def.factor) - 1.0) * strength)


func _release(p: PlayerController) -> void:
	if is_instance_valid(p) and "stats" in p:
		p.stats.remove_key(_key)


func _affect_enemy(e: EnemyBase, def: Dictionary) -> void:
	if e.is_dying or e is BossBase:
		return
	if def.has("enemy"):
		# a short status, renewed for as long as it stays in the field
		e.apply_status(def.enemy[0], LINGER, float(def.enemy[1]))
	if def.has("enemy_heal") and e.health and e.health.is_alive():
		e.health.heal(maxi(1, int(e.health.max_health * float(def.enemy_heal))))
