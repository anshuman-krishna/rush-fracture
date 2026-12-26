class_name ArenaCover
extends RefCounted

# what there is to hide behind, jump off or shoot to pieces. every piece is a
# little different each time, and none stands where something else does.

var _parts: ArenaParts
var _rng: RandomNumberGenerator


func _init(parts: ArenaParts, rng: RandomNumberGenerator) -> void:
	_parts = parts
	_rng = rng


func scatter(count: int) -> void:
	for i: int in maxi(0, count):
		var p: Vector3 = _parts.arena.free_point(_rng, 5.0, 2.5)
		if p == Vector3.INF:
			continue
		var facing: float = atan2(p.x, p.z) + _rng.randf_range(-0.6, 0.6)
		match _rng.randi() % 10:
			0: pillar(p)
			1: low_wall(p, facing)
			2: egg_crates(p)
			3: ramp_prop(p, facing)
			4: tall_pillar(p)
			5: trunk(p)
			6: half_cover(p, facing)
			7: barrier_arc(p, facing)
			_: breakable_wall(p, facing)


func pillar(at: Vector3) -> void:
	var w: float = _rng.randf_range(1.0, 1.6)
	var h: float = _rng.randf_range(2.2, 3.8)
	if not _parts.arena.claim(at, w * 0.5, w * 0.5):
		return
	var body: StaticBody3D = _parts.block(at)
	_parts.add_box(body, Vector3(w, h, w), Vector3(0, h * 0.5, 0))
	_parts.add_model(body, "pillar_rib_arch", Vector3(w / 1.1, h / 3.44, w / 1.1))
	_parts.root.add_child(body)


func tall_pillar(at: Vector3) -> void:
	var w: float = _rng.randf_range(0.8, 1.2)
	var h: float = _rng.randf_range(4.5, 6.5)
	if not _parts.arena.claim(at, w * 0.5, w * 0.5):
		return
	var body: StaticBody3D = _parts.block(at)
	_parts.add_box(body, Vector3(w, h, w), Vector3(0, h * 0.5, 0))
	_parts.add_model(body, "bone_spire", Vector3(w / 0.78, h / 4.57, w / 0.78))
	_parts.root.add_child(body)


func trunk(at: Vector3, size_mult: float = 1.0) -> void:
	var r: float = _rng.randf_range(0.8, 1.3) * size_mult
	var h: float = _rng.randf_range(2.8, 4.6) * size_mult
	if not _parts.arena.claim(at, r, r):
		return
	var body: StaticBody3D = _parts.block(at)
	var col: CollisionShape3D = CollisionShape3D.new()
	var shape3d: CylinderShape3D = CylinderShape3D.new()
	shape3d.radius = r
	shape3d.height = h
	col.shape = shape3d
	col.position.y = h * 0.5
	body.add_child(col)
	_parts.add_model(body, "swollen_trunk", Vector3(r / 0.95, h / 3.25, r / 0.95))
	_parts.root.add_child(body)


func low_wall(at: Vector3, yaw: float) -> void:
	var length: float = _rng.randf_range(3.0, 5.5)
	var h: float = _rng.randf_range(1.0, 1.4)
	if not _parts.arena.claim(at, length * 0.5, length * 0.5, 0.4):
		return
	var body: StaticBody3D = _parts.block(at, yaw)
	_parts.add_box(body, Vector3(length, h, 0.5), Vector3(0, h * 0.5, 0))
	_parts.add_model(body, "rib_fence", Vector3(length / 3.46, h / 1.15, 1.0))
	_parts.root.add_child(body)


func half_cover(at: Vector3, yaw: float) -> void:
	# a screen with a gap in the middle to shoot through
	var length: float = _rng.randf_range(4.5, 6.5)
	var h: float = _rng.randf_range(1.5, 1.9)
	var gap: float = length * 0.24
	if not _parts.arena.claim(at, length * 0.5, length * 0.5, 0.4):
		return
	var body: StaticBody3D = _parts.block(at, yaw)
	var half_len: float = (length - gap) * 0.5
	for s: float in [-1.0, 1.0]:
		_parts.add_box(body, Vector3(half_len, h, 0.4), Vector3(s * (half_len + gap) * 0.5, h * 0.5, 0))
	_parts.add_model(body, "split_carapace_screen", Vector3(length / 5.06, h / 1.713, 1.0))
	_parts.root.add_child(body)


func barrier_arc(at: Vector3, yaw: float) -> void:
	var arc_radius: float = _rng.randf_range(2.6, 3.8)
	var h: float = _rng.randf_range(1.1, 1.6)
	if not _parts.arena.claim(at, arc_radius, arc_radius, 0.4):
		return
	var body: StaticBody3D = _parts.block(at, yaw)
	var segments: int = 3
	for i: int in segments:
		var a: float = (float(i) / float(segments - 1) - 0.5) * PI * 0.6
		var seg_pos: Vector3 = Vector3(sin(a) * arc_radius, 0, cos(a) * arc_radius - arc_radius)
		var seg_len: float = 2.0 * arc_radius * sin(PI * 0.6 / float(2 * segments)) + 0.5
		_parts.add_box(body, Vector3(seg_len, h, 0.35), seg_pos + Vector3(0, h * 0.5, 0), a)
		_parts.add_model(body, "corral_segment", Vector3(seg_len / 1.76, h / 1.1, 1.0), seg_pos, a)
	_parts.root.add_child(body)


func egg_crates(at: Vector3) -> void:
	if not _parts.arena.claim(at, 1.6, 1.6):
		return
	var sizes: Array[float] = [0.84, 0.68, 0.6, 0.6]
	for i: int in 2 + _rng.randi() % 3:
		var s: float = _rng.randf_range(0.8, 1.3)
		var h: float = _rng.randf_range(0.8, 1.5)
		var offset: Vector3 = Vector3(_rng.randf_range(-1.0, 1.0), 0, _rng.randf_range(-1.0, 1.0))
		var body: StaticBody3D = _parts.block(at + offset)
		_parts.add_box(body, Vector3(s, h, s), Vector3(0, h * 0.5, 0))
		var variant: int = i % 4
		var egg: Node3D = _parts.model_group("obstacles", ["eggsac_%d" % (variant + 1), "eggsac_core_%d" % (variant + 1)])
		var natural: float = sizes[variant]
		egg.scale = Vector3(s / natural, h / (natural * 1.25), s / natural)
		egg.position.y = h * 0.5
		body.add_child(egg)
		_parts.root.add_child(body)


func ramp_prop(at: Vector3, yaw: float) -> void:
	# a small kicker ramp: run up it for a free jump
	var length: float = _rng.randf_range(3.0, 4.4)
	var width: float = _rng.randf_range(1.8, 2.6)
	var tilt: float = 0.42
	var h: float = length * tan(tilt)
	if not _parts.arena.claim(at, length * 0.5, length * 0.5, 0.4):
		return
	var body: StaticBody3D = _parts.block(at, yaw)
	var col: CollisionShape3D = CollisionShape3D.new()
	var shape3d: BoxShape3D = BoxShape3D.new()
	shape3d.size = Vector3(width, 0.2, length / cos(tilt))
	col.shape = shape3d
	col.position = Vector3(0, h * 0.5, 0)
	col.rotation.x = -tilt
	body.add_child(col)
	var slope: float = length / 2.6
	_parts.add_model(body, "carapace_ramp", Vector3(width / 1.5, slope, slope))
	_parts.root.add_child(body)


func breakable_wall(at: Vector3, yaw: float) -> void:
	var length: float = _rng.randf_range(3.2, 5.0)
	var h: float = _rng.randf_range(1.8, 2.3)
	if not _parts.arena.claim(at, length * 0.5, length * 0.5, 0.4):
		return
	var body: StaticBody3D = _parts.block(at, yaw)
	body.set_meta("breakable", true)
	body.set_meta("hit_points", 6)
	body.set_meta("max_hit_points", 6)
	body.add_to_group("breakables")
	_parts.add_box(body, Vector3(length, h, 0.45), Vector3(0, h * 0.5, 0))
	var model: Node3D = _parts.add_model(body, "breakable_membrane_wall", Vector3(length / 2.23, h / 2.02, 1.0))
	if model:
		model.name = "WallModel"
	_parts.root.add_child(body)
