class_name ArenaParts
extends RefCounted

# the big pieces of an arena: walls, decks with their ramps, jump pads, speed
# strips and lamps. a piece that would stand in another one is left out.

const WALL_HEIGHT: float = 9.0
const WALL_COLLISION_HEIGHT: float = 40.0
const WALL_THICKNESS: float = 1.2
const DECK_HEIGHT: float = 1.7
const RAMP_ANGLE: float = 0.47
const MAX_LAMPS: int = 6
const WALL_SHADER: Shader = preload("res://systems/rooms/wall.gdshader")

var arena: Arena
var root: Node3D
var lamps: int = 0

var _rng: RandomNumberGenerator
var _lib: ModelLibrary
var _biome: Dictionary
var _wall_material: ShaderMaterial
var _deck_material: StandardMaterial3D
var _glow_material: StandardMaterial3D


func _init(p_arena: Arena, p_root: Node3D, rng: RandomNumberGenerator, lib: ModelLibrary, biome: Dictionary) -> void:
	arena = p_arena
	root = p_root
	_rng = rng
	_lib = lib
	_biome = biome
	_make_materials()


func _make_materials() -> void:
	_wall_material = ShaderMaterial.new()
	_wall_material.shader = WALL_SHADER
	_wall_material.set_shader_parameter("base_color", _biome.wall)
	_wall_material.set_shader_parameter("glow_color", _biome.glow)
	_wall_material.set_shader_parameter("wall_height", WALL_HEIGHT)

	_deck_material = StandardMaterial3D.new()
	_deck_material.albedo_color = (_biome.wall as Color).lightened(0.08)
	_deck_material.roughness = 0.7
	_deck_material.metallic = 0.15

	_glow_material = StandardMaterial3D.new()
	_glow_material.albedo_color = _biome.glow
	_glow_material.emission_enabled = true
	_glow_material.emission = _biome.glow
	_glow_material.emission_energy_multiplier = 1.6


# --- what every piece is made of -------------------------------------------------

static func solid() -> StaticBody3D:
	var out: StaticBody3D = StaticBody3D.new()
	out.collision_layer = Layers.WORLD
	out.collision_mask = 0
	return out


## a solid on the floor.
func block(at: Vector3, yaw: float = 0.0) -> StaticBody3D:
	var out: StaticBody3D = solid()
	out.position = Vector3(at.x, 0.1, at.z)
	out.rotation.y = yaw
	return out


func add_box(body: StaticBody3D, size: Vector3, offset: Vector3, yaw: float = 0.0) -> void:
	var col: CollisionShape3D = CollisionShape3D.new()
	var shape3d: BoxShape3D = BoxShape3D.new()
	shape3d.size = size
	col.shape = shape3d
	col.position = offset
	col.rotation.y = yaw
	body.add_child(col)


## a part of the models, in the biome's skin. null if there is none by that name.
func model(set_name: String, part_name: String) -> Node3D:
	var out: Node3D = _lib.part(set_name, part_name)
	if out:
		Skins.apply(out, _biome.obstacle_skin)
	return out


func model_group(set_name: String, part_names: Array) -> Node3D:
	var out: Node3D = _lib.group(set_name, part_names)
	Skins.apply(out, _biome.obstacle_skin)
	return out


func add_model(body: Node3D, part_name: String, model_scale: Vector3, offset: Vector3 = Vector3.ZERO, yaw: float = 0.0) -> Node3D:
	var piece: Node3D = model("obstacles", part_name)
	if not piece:
		return null
	piece.scale = model_scale
	piece.position = offset
	piece.rotation.y = yaw
	body.add_child(piece)
	return piece


# --- pieces ----------------------------------------------------------------------

func raise_walls() -> void:
	var pts: PackedVector2Array = arena.shape.outline(28)
	var count: int = pts.size()
	for i: int in count:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % count]
		var mid: Vector2 = (a + b) * 0.5
		var along: Vector2 = b - a
		var length: float = along.length()
		if length < 0.1:
			continue
		# push the wall out so its inner face sits on the boundary line
		var outward: Vector2 = Vector2(along.y, -along.x).normalized()
		if outward.dot(mid) < 0.0:
			outward = -outward
		var centre: Vector2 = mid + outward * WALL_THICKNESS * 0.5

		var wall: StaticBody3D = solid()
		wall.position = Vector3(centre.x, 0, centre.y)
		wall.rotation.y = -atan2(along.y, along.x)

		var mesh: MeshInstance3D = MeshInstance3D.new()
		var box: BoxMesh = BoxMesh.new()
		box.size = Vector3(length + WALL_THICKNESS, WALL_HEIGHT, WALL_THICKNESS)
		mesh.mesh = box
		mesh.position.y = WALL_HEIGHT * 0.5
		mesh.material_override = _wall_material
		wall.add_child(mesh)

		# the collider is far taller than the wall you can see, so a jump pad
		# can never throw anyone out of the room
		var col: CollisionShape3D = CollisionShape3D.new()
		var cshape: BoxShape3D = BoxShape3D.new()
		cshape.size = Vector3(length + WALL_THICKNESS, WALL_COLLISION_HEIGHT, WALL_THICKNESS)
		col.shape = cshape
		col.position.y = WALL_COLLISION_HEIGHT * 0.5
		wall.add_child(col)
		root.add_child(wall)

		# a bone rib at every other corner breaks up the flat wall
		if i % 2 == 0 or (arena.shape.kind != ArenaShape.Kind.DISC and arena.shape.kind != ArenaShape.Kind.RING):
			var rib: Node3D = model("obstacles", "bone_spire")
			if rib:
				rib.scale = Vector3(2.2, WALL_HEIGHT * 1.15 / 4.57, 2.2)
				rib.position = Vector3(a.x, 0, a.y) + Vector3(outward.x, 0, outward.y) * 0.2
				root.add_child(rib)


func central_mass(radius: float) -> void:
	arena.claim(Vector3.ZERO, radius, radius, 0.0)
	var body: StaticBody3D = solid()
	var col: CollisionShape3D = CollisionShape3D.new()
	var shape3d: CylinderShape3D = CylinderShape3D.new()
	shape3d.radius = radius
	shape3d.height = WALL_COLLISION_HEIGHT
	col.shape = shape3d
	col.position.y = WALL_COLLISION_HEIGHT * 0.5
	body.add_child(col)

	var mesh: MeshInstance3D = MeshInstance3D.new()
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = radius * 0.82
	cyl.bottom_radius = radius
	cyl.height = WALL_HEIGHT * 1.3
	cyl.radial_segments = 20
	mesh.mesh = cyl
	mesh.position.y = WALL_HEIGHT * 0.65
	mesh.material_override = _wall_material
	body.add_child(mesh)
	root.add_child(body)

	for i: int in 7:
		var a: float = TAU * float(i) / 7.0
		var trunk: Node3D = model("obstacles", "swollen_trunk")
		if trunk:
			var s: float = _rng.randf_range(1.5, 2.3)
			trunk.scale = Vector3(s, s * _rng.randf_range(1.4, 2.0), s)
			trunk.position = Vector3(cos(a), 0, sin(a)) * (radius - 0.3)
			trunk.rotation.y = _rng.randf() * TAU
			root.add_child(trunk)
	lamp(Vector3(0, WALL_HEIGHT * 1.4, 0), 26.0, 3.0)


## which side of a deck (as deck() numbers them) faces along `v`.
static func side_toward(v: Vector3) -> int:
	if absf(v.x) >= absf(v.z):
		return 0 if v.x > 0.0 else 1
	return 2 if v.z > 0.0 else 3


## a raised platform. `ramp_sides` lists which sides get a ramp:
## 0 = +x, 1 = -x, 2 = +z, 3 = -z.
func deck(centre: Vector3, size: Vector3, ramp_sides: Array) -> void:
	if not arena.claim(centre, size.x * 0.5, size.z * 0.5, 0.5):
		return
	var body: StaticBody3D = solid()
	body.position = Vector3(centre.x, 0, centre.z)

	var mesh: MeshInstance3D = MeshInstance3D.new()
	var box: BoxMesh = BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.position.y = size.y * 0.5
	mesh.material_override = _deck_material
	body.add_child(mesh)
	var col: CollisionShape3D = CollisionShape3D.new()
	var cshape: BoxShape3D = BoxShape3D.new()
	cshape.size = size
	col.shape = cshape
	col.position.y = size.y * 0.5
	body.add_child(col)

	# glowing lip around the top edge
	for edge: Array in [
		[Vector3(size.x + 0.1, 0.08, 0.1), Vector3(0, size.y, size.z * 0.5)],
		[Vector3(size.x + 0.1, 0.08, 0.1), Vector3(0, size.y, -size.z * 0.5)],
		[Vector3(0.1, 0.08, size.z + 0.1), Vector3(size.x * 0.5, size.y, 0)],
		[Vector3(0.1, 0.08, size.z + 0.1), Vector3(-size.x * 0.5, size.y, 0)],
	]:
		var trim: MeshInstance3D = MeshInstance3D.new()
		var tbox: BoxMesh = BoxMesh.new()
		tbox.size = edge[0]
		trim.mesh = tbox
		trim.position = edge[1]
		trim.material_override = _glow_material
		trim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(trim)
	root.add_child(body)

	var dirs: Array[Vector3] = [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]
	for side: Variant in ramp_sides:
		var dir: Vector3 = dirs[int(side)]
		var half_extent: float = size.x * 0.5 if int(side) < 2 else size.z * 0.5
		var span: float = size.z if int(side) < 2 else size.x
		_ramp(Vector3(centre.x, 0, centre.z) + dir * half_extent, dir, minf(span * 0.6, 4.5), size.y)


## a ramp from the floor up to `height`, rising toward `edge` from `dir_out`.
func _ramp(edge: Vector3, dir_out: Vector3, width: float, height: float) -> void:
	var run: float = height / tan(RAMP_ANGLE)
	var slope: float = sqrt(run * run + height * height)
	var centre: Vector3 = edge + dir_out * run * 0.5
	arena.claim(centre, (run * 0.5 if absf(dir_out.x) > 0.5 else width * 0.5), (run * 0.5 if absf(dir_out.z) > 0.5 else width * 0.5), 0.0)

	var body: StaticBody3D = solid()
	body.position = Vector3(centre.x, height * 0.5 - 0.14, centre.z)
	# local +z runs down the slope, away from the deck
	body.rotation = Vector3(RAMP_ANGLE, atan2(dir_out.x, dir_out.z), 0)

	var mesh: MeshInstance3D = MeshInstance3D.new()
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(width, 0.28, slope)
	mesh.mesh = box
	mesh.material_override = _deck_material
	body.add_child(mesh)
	var col: CollisionShape3D = CollisionShape3D.new()
	var cshape: BoxShape3D = BoxShape3D.new()
	cshape.size = Vector3(width, 0.28, slope)
	col.shape = cshape
	body.add_child(col)
	for s: float in [-1.0, 1.0]:
		var rail: MeshInstance3D = MeshInstance3D.new()
		var rbox: BoxMesh = BoxMesh.new()
		rbox.size = Vector3(0.08, 0.06, slope)
		rail.mesh = rbox
		rail.position = Vector3(s * width * 0.5, 0.16, 0)
		rail.material_override = _glow_material
		rail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(rail)
	root.add_child(body)
	_ramp_fill(edge, dir_out, width, height, run)


## closes the space under a ramp. the slope itself is a thin slab; left open,
## the wedge of air beneath it is a pocket that enemies walk into and cannot
## leave, and that a sliding player fits under but cannot stand up in.
func _ramp_fill(edge: Vector3, dir_out: Vector3, width: float, height: float, run: float) -> void:
	var half: float = width * 0.5
	var fill: StaticBody3D = solid()
	fill.position = edge
	# local +z points away from the deck, like the slab above it
	fill.rotation.y = atan2(dir_out.x, dir_out.z)

	# a hair below the slab, so feet still land on the slab's surface
	var top: float = height - 0.06
	var col: CollisionShape3D = CollisionShape3D.new()
	var wedge: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
	wedge.points = PackedVector3Array([
		Vector3(-half, 0, 0), Vector3(half, 0, 0), Vector3(-half, top, 0), Vector3(half, top, 0),
		Vector3(-half, 0, run), Vector3(half, 0, run),
	])
	col.shape = wedge
	fill.add_child(col)

	# the two triangular sides are the only faces anyone can see
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s: float in [-1.0, 1.0]:
		var a: Vector3 = Vector3(s * half, 0, 0)
		var b: Vector3 = Vector3(s * half, top, 0)
		var c: Vector3 = Vector3(s * half, 0, run)
		st.set_normal(Vector3(s, 0, 0))
		for v: Vector3 in ([a, b, c] if s > 0.0 else [a, c, b]):
			st.add_vertex(v)
	var side: MeshInstance3D = MeshInstance3D.new()
	side.mesh = st.commit()
	# seen from either side whichever way the triangle winds
	var mat: StandardMaterial3D = _deck_material.duplicate()
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	side.material_override = mat
	fill.add_child(side)
	root.add_child(fill)


func jump_pad(at: Vector3, launch: Vector3) -> void:
	var p: Vector3 = arena.shape.clamp_point(Vector3(at.x, 0, at.z), 2.5)
	if not arena.claim(p, 1.3, 1.3, 0.3):
		return
	var pad: JumpPad = JumpPad.new()
	pad.launch_velocity = launch
	pad.color = _biome.glow
	pad.position = Vector3(p.x, 0.1, p.z)
	var piece: Node3D = model("props", "jump_pad")
	if piece:
		pad.add_child(piece)
	root.add_child(pad)


func speed_strip(at: Vector3, dir: Vector3, length: float) -> void:
	var d: Vector3 = Vector3(dir.x, 0, dir.z).normalized()
	var p: Vector3 = arena.shape.clamp_point(Vector3(at.x, 0, at.z), 3.0 + length * 0.5)
	var half_x: float = absf(d.x) * length * 0.5 + absf(d.z) * SpeedStrip.WIDTH * 0.5
	var half_z: float = absf(d.z) * length * 0.5 + absf(d.x) * SpeedStrip.WIDTH * 0.5
	if not arena.claim(p, half_x, half_z, 0.3):
		return
	var strip: SpeedStrip = SpeedStrip.new()
	strip.direction = d
	strip.length = length
	strip.color = _biome.glow
	strip.position = Vector3(p.x, 0.1, p.z)
	strip.rotation.y = atan2(d.x, d.z)
	strip.add_to_group(&"speed_strip")
	root.add_child(strip)


func lamp(at: Vector3, light_range: float, energy: float) -> void:
	if lamps >= MAX_LAMPS:
		return
	lamps += 1
	var l: OmniLight3D = OmniLight3D.new()
	l.light_color = _biome.glow
	l.light_energy = energy
	l.omni_range = light_range
	l.omni_attenuation = 1.4
	l.shadow_enabled = false
	l.position = at
	root.add_child(l)
