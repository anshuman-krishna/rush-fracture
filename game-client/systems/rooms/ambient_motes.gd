class_name AmbientMotes
extends GPUParticles3D

# slow specks of light drifting in the air around the player: spores, ash,
# whatever the biome is breathing out. purely for the look; they follow the
# camera so there are always some in view, and the quality setting decides
# how many (none on low).

const AREA: Vector3 = Vector3(44.0, 12.0, 44.0)
const COUNTS: Array[int] = [0, 110, 240]

var _process_mat: ParticleProcessMaterial
var _draw_mat: StandardMaterial3D


func _init() -> void:
	name = "AmbientMotes"
	lifetime = 9.0
	preprocess = 9.0
	amount = COUNTS[2]
	local_coords = false
	draw_order = GPUParticles3D.DRAW_ORDER_INDEX
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_aabb = AABB(-AREA, AREA * 2.0)

	_process_mat = ParticleProcessMaterial.new()
	_process_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_process_mat.emission_box_extents = AREA * 0.5
	_process_mat.direction = Vector3(0.3, 1.0, 0.1)
	_process_mat.spread = 60.0
	_process_mat.initial_velocity_min = 0.1
	_process_mat.initial_velocity_max = 0.45
	_process_mat.gravity = Vector3(0, 0.02, 0)
	_process_mat.turbulence_enabled = true
	_process_mat.turbulence_noise_strength = 0.6
	_process_mat.turbulence_noise_speed_random = 0.3
	_process_mat.scale_min = 0.5
	_process_mat.scale_max = 1.4
	var fade: Gradient = Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.add_point(0.2, Color(1, 1, 1, 1))
	fade.add_point(0.8, Color(1, 1, 1, 1))
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0))
	var ramp: GradientTexture1D = GradientTexture1D.new()
	ramp.gradient = fade
	_process_mat.color_ramp = ramp
	process_material = _process_mat

	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.06, 0.06)
	_draw_mat = StandardMaterial3D.new()
	_draw_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_draw_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_draw_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_draw_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_draw_mat.vertex_color_use_as_albedo = true
	_draw_mat.albedo_color = Color(0.62, 1.0, 0.36, 0.7)
	# a soft round speck, not a square
	var dot: GradientTexture2D = GradientTexture2D.new()
	dot.width = 32
	dot.height = 32
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(0.5, 0.0)
	var soft: Gradient = Gradient.new()
	soft.set_color(0, Color(1, 1, 1, 1))
	soft.set_color(1, Color(1, 1, 1, 0))
	dot.gradient = soft
	_draw_mat.albedo_texture = dot
	quad.material = _draw_mat
	draw_pass_1 = quad


## the biome's glow colour; a boss room's motes are fewer and redder.
func set_look(color: Color, boss_room: bool) -> void:
	var c: Color = color.lerp(Color(1.0, 0.35, 0.25), 0.35) if boss_room else color
	_draw_mat.albedo_color = Color(c.r, c.g, c.b, 0.55 if boss_room else 0.7)
	_process_mat.initial_velocity_max = 0.9 if boss_room else 0.45


## 0 low (off), 1 medium, 2 high.
func set_quality(level: int) -> void:
	var n: int = COUNTS[clampi(level, 0, COUNTS.size() - 1)]
	emitting = n > 0
	visible = n > 0
	if n > 0 and n != amount:
		amount = n


## keeps the cloud centred on whoever is watching.
func follow(point: Vector3) -> void:
	global_position = point
