class_name ArenaBuilder
extends RefCounted

# builds one room's arena: picks a layout, has it laid out, raises the walls,
# and scatters set dressing, hazards and fields.
#
# every random choice comes from the rng it is given, which the room seeds
# from the room's own seed, so every peer in a co-op game builds exactly the
# same arena without sending any of it over the network.

var _room: RunData.RoomData
var _rng: RandomNumberGenerator
var _arena: Arena = Arena.new()
var _parts: ArenaParts
var _biome: Dictionary
var _hazard_root: Node3D


static func build(room: RunData.RoomData, rng: RandomNumberGenerator, arena_root: Node3D, hazard_root: Node3D, lib: ModelLibrary) -> Arena:
	return ArenaBuilder.new()._build(room, rng, arena_root, hazard_root, lib)


func _build(room: RunData.RoomData, rng: RandomNumberGenerator, arena_root: Node3D, hazard_root: Node3D, lib: ModelLibrary) -> Arena:
	_room = room
	_rng = rng
	_biome = Biome.get_def(room.biome)
	_hazard_root = hazard_root
	_parts = ArenaParts.new(_arena, arena_root, rng, lib, _biome)
	var cover: ArenaCover = ArenaCover.new(_parts, rng)
	_arena.layout = _choose_layout()
	if room.is_boss():
		BossArenas.new(_parts, cover).lay_out(room.boss_id)
	elif room.type == RoomDefinitions.RoomType.TRAINING:
		TrainingGround.lay_out(_parts, cover)
	else:
		ArenaLayouts.new(room, rng, _parts, cover).lay_out(_arena.layout)
	_parts.raise_walls()
	_decorate()
	_place_hazards()
	_place_fields()
	return _arena


func _choose_layout() -> StringName:
	match _room.type:
		RoomDefinitions.RoomType.BOSS:
			return StringName("boss_%s" % (_room.boss_id if BossDefs.exists(_room.boss_id) else &"titan"))
		RoomDefinitions.RoomType.RECOVERY, RoomDefinitions.RoomType.SHOP, RoomDefinitions.RoomType.EVENT:
			return &"sanctum"
		RoomDefinitions.RoomType.TRAINING:
			return &"training"
		RoomDefinitions.RoomType.GAUNTLET:
			return &"lanes" if _rng.randf() < 0.6 else &"warren"
		RoomDefinitions.RoomType.ELITE_CHAMBER:
			return &"tiers" if _rng.randf() < 0.6 else &"colosseum"
	var roll: float = _rng.randf()
	# a room can name its own layout (tests do, to see a particular one)
	var named: String = String(_room.metadata.get("layout", ""))
	if ArenaLayouts.exists(StringName(named)):
		return StringName(named)
	if _room.type == RoomDefinitions.RoomType.SWARM:
		# swarms want floor: nothing that splits the room in two
		return _weighted(roll, [[&"open", 0.4], [&"hall", 0.2], [&"junction", 0.15], [&"colosseum", 0.15], [&"grove", 0.1]])
	return _weighted(roll, [
		[&"open", 0.16], [&"tiers", 0.12], [&"hall", 0.12], [&"junction", 0.1], [&"orbit", 0.1],
		[&"grove", 0.1], [&"bridges", 0.08], [&"colosseum", 0.08], [&"warren", 0.08], [&"spires", 0.06],
	])


## the entry of `table` ([[name, weight], ...]) that `roll` (0..1) lands in.
static func _weighted(roll: float, table: Array) -> StringName:
	var total: float = 0.0
	for entry: Array in table:
		total += float(entry[1])
	var at: float = roll * total
	for entry: Array in table:
		at -= float(entry[1])
		if at <= 0.0:
			return entry[0]
	return table[0][0]


func _decorate() -> void:
	var props: Array = _biome.props
	var ring_r: float = _arena.shape.bounding_radius()
	var count: int = 10 if _arena.shape.kind == ArenaShape.Kind.DISC or _arena.shape.kind == ArenaShape.Kind.RING else 8
	if _arena.layout == &"sanctum":
		count = 5
	for i: int in count:
		# hug the walls: walk inward from outside until inside the shape
		var a: float = TAU * float(i) / float(count) + _rng.randf() * 0.3
		var dir: Vector3 = Vector3(cos(a), 0, sin(a))
		var p: Vector3 = _arena.shape.clamp_point(dir * (ring_r + 5.0), 2.2)
		if _arena.is_blocked(p.x, p.z, 1.5):
			continue
		var prop_name: String = props[_rng.randi() % props.size()]
		var prop: Node3D = _parts.model("props", prop_name)
		if not prop:
			continue
		var s: float = _rng.randf_range(0.9, 1.5)
		prop.scale = Vector3.ONE * s
		prop.position = Vector3(p.x, 0.1, p.z)
		prop.rotation.y = atan2(-dir.x, -dir.z) + _rng.randf_range(-0.4, 0.4)
		_parts.root.add_child(prop)
		_arena.claim(p, 1.0, 1.0, 0.0)
		if prop_name == "lamp_stalk":
			_parts.lamp(prop.position + Vector3(0, 2.7 * s, 0), 15.0, 2.4)

	# every room gets a few lights even if no lamps were rolled
	var guard: int = 0
	while _parts.lamps < 3 and guard < 8:
		guard += 1
		var a: float = _rng.randf() * TAU
		var p: Vector3 = _arena.shape.clamp_point(Vector3(cos(a), 0, sin(a)) * ring_r * 0.75, 3.0)
		_parts.lamp(p + Vector3(0, 5.5, 0), 20.0, 2.0)


func _place_hazards() -> void:
	if _room.is_peaceful() or _room.is_boss():
		return
	var count: int = 0
	if _room.type == RoomDefinitions.RoomType.HAZARD:
		count = clampi(5 + int(_room.difficulty * 1.5), 6, 11)
	elif _room.difficulty >= 1.6:
		count = clampi(int((_room.difficulty - 1.3) * 2.0), 1, 4)
	var color: Color = _biome.hazard
	var tick_damage: int = maxi(4, int(5.0 + _room.difficulty * 1.5))
	for i: int in count:
		var p: Vector3 = _arena.free_point(_rng, 4.0, 2.0)
		if p == Vector3.INF:
			continue
		var zone: HazardZone = HazardZone.create(_rng.randf_range(2.0, 3.4), tick_damage, color)
		match _rng.randi() % 3:
			1:
				# a vent: off, then a warning flicker, then on
				zone.pulse_on = 1.4
				zone.pulse_off = 2.2
				zone.damage = int(tick_damage * 1.5)
			2:
				zone.slows = true
				zone.radius *= 1.2
				zone.damage = maxi(2, tick_damage / 2)
		zone.position = Vector3(p.x, 0.1, p.z)
		_hazard_root.add_child(zone)


## zero to two fields: marked ground that changes whoever stands on it, the
## brood as much as the player. never on the opening floor, never with a boss.
func _place_fields() -> void:
	if _room.is_peaceful() or _room.is_boss() or _room.floor_index <= 0:
		return
	var roll: float = _rng.randf()
	var count: int = 0 if roll < 0.3 else (1 if roll < 0.75 else 2)
	if _room.type == RoomDefinitions.RoomType.GAUNTLET:
		count = maxi(count, 1)
	if _room.metadata.get("dense_fields", false):
		count = 3
	var kinds: Array = FieldZone.KINDS.keys()
	var placed: Array[Vector3] = []
	var used: Array = []
	for i: int in count:
		var kind: StringName = kinds[_rng.randi() % kinds.size()]
		var radius: float = _rng.randf_range(3.2, 4.4)
		var p: Vector3 = _arena.free_point(_rng, 6.0, 3.0)
		if p == Vector3.INF or used.has(kind):
			continue
		var crowded: bool = false
		for other: Vector3 in placed:
			if other.distance_to(p) < 11.0:
				crowded = true
		if crowded:
			continue
		used.append(kind)
		placed.append(p)
		var zone: FieldZone = FieldZone.create(kind, radius)
		zone.position = Vector3(p.x, 0.1, p.z)
		_hazard_root.add_child(zone)
