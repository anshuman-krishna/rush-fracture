class_name RoomLook
extends Node3D

# what surrounds an arena: the floor under it, sky, sun and fog, and the motes
# in the air, all in the colours of the biome.

const FLOOR_SIZE: float = 160.0
const FLOOR_SHADER: Shader = preload("res://systems/rooms/floor.gdshader")

var _environment: Environment = Environment.new()
var _sky: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
var _sun: DirectionalLight3D
var _motes: AmbientMotes = AmbientMotes.new()
var _floor: ShaderMaterial = ShaderMaterial.new()
var _lines: Color


func _init(world: WorldEnvironment, sun: DirectionalLight3D) -> void:
	name = "RoomLook"
	_sun = sun
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 90.0
	_sun.shadow_bias = 0.06
	_set_up_environment()
	world.environment = _environment
	add_child(_motes)
	_lay_floor()
	add_to_group(SafeColors.PAINTED)
	wear(&"hatchery", false)


func _process(_delta: float) -> void:
	if _motes.visible:
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam:
			_motes.follow(cam.global_position)


## graphics quality from settings: 0 low, 1 medium, 2 high.
func set_quality(level: int) -> void:
	_environment.ssao_enabled = level >= 2
	_environment.glow_enabled = level >= 1
	_motes.set_quality(level)
	_sun.shadow_enabled = level >= 1
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if level >= 2 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS


func wear(biome: StringName, boss_room: bool) -> void:
	var b: Dictionary = Biome.get_def(biome)
	_sky.sky_top_color = b.sky_top
	_sky.sky_horizon_color = b.sky_horizon
	_sky.ground_bottom_color = b.ground
	_sky.ground_horizon_color = (b.sky_horizon as Color).darkened(0.25)

	_environment.ambient_light_color = b.ambient
	_environment.ambient_light_energy = b.ambient_energy * (0.8 if boss_room else 1.0)
	_environment.fog_light_color = b.fog
	_environment.fog_density = b.fog_density * (1.35 if boss_room else 1.0)

	_sun.light_color = b.sun
	_sun.light_energy = b.sun_energy * (0.85 if boss_room else 1.0)
	_sun.rotation_degrees = Vector3(b.sun_pitch, b.sun_yaw, 0)

	_motes.set_look(b.glow, boss_room)
	_floor.set_shader_parameter("base_color", b.floor)
	_floor.set_shader_parameter("line_energy", 0.8 if boss_room else 0.6)
	_lines = b.floor_line
	repaint()


func repaint() -> void:
	_floor.set_shader_parameter("line_color", SafeColors.for_lines(_lines))


## until the next room is worn.
func thicken_fog(times: float) -> void:
	_environment.fog_density *= times


func _set_up_environment() -> void:
	_sky.sun_angle_max = 12.0
	_sky.sun_curve = 0.08
	var sky: Sky = Sky.new()
	sky.sky_material = _sky
	_environment.background_mode = Environment.BG_SKY
	_environment.sky = sky
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_environment.tonemap_white = 6.0
	_environment.tonemap_exposure = 1.3
	_environment.glow_enabled = true
	_environment.glow_intensity = 0.85
	_environment.glow_bloom = 0.12
	_environment.glow_hdr_threshold = 0.95
	_environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	_environment.fog_enabled = true
	_environment.fog_sky_affect = 0.35
	_environment.adjustment_enabled = true
	_environment.adjustment_contrast = 1.06
	_environment.adjustment_saturation = 1.12


func _lay_floor() -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Floor"
	body.collision_layer = Layers.WORLD
	body.collision_mask = 0
	var col: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(FLOOR_SIZE, 2.0, FLOOR_SIZE)
	col.shape = box
	col.position.y = -0.9
	body.add_child(col)

	var mesh: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(FLOOR_SIZE, FLOOR_SIZE)
	mesh.mesh = plane
	mesh.position.y = 0.1
	_floor.shader = FLOOR_SHADER
	mesh.material_override = _floor
	body.add_child(mesh)
	add_child(body)
