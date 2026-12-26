class_name SpeedStrip
extends Area3D

# a glowing strip on the floor that throws a player forward along it. the
# speed is held for a moment, so running over one into a jump or a slide
# carries it on. arenas put them on long straight runs.

const COOLDOWN: float = 0.5
const BOOST_SPEED: float = 25.0
const HOLD: float = 0.6
const WIDTH: float = 2.4

const SHADER_CODE: String = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, shadows_disabled, depth_draw_never;
uniform vec4 tint : source_color = vec4(0.6, 1.0, 0.4, 1.0);
uniform float reps = 4.0;
void fragment() {
	float side = abs(UV.x - 0.5);
	float edge = smoothstep(0.5, 0.42, side);
	float rim = smoothstep(0.36, 0.46, side) * edge;
	float v = fract(UV.y * reps + TIME * 1.6 - side * 1.4);
	float chevron = smoothstep(0.0, 0.08, v) * smoothstep(0.42, 0.32, v) * smoothstep(0.42, 0.3, side);
	ALBEDO = tint.rgb;
	ALPHA = clamp(0.12 * edge + rim * 0.55 + chevron * 0.75, 0.0, 1.0) * tint.a;
}
"""

static var _shader: Shader

## which way it throws (flat, normalised by the builder)
var direction: Vector3 = Vector3.FORWARD
var length: float = 8.0
var color: Color = Color(0.62, 1.0, 0.36)
var _cool: Dictionary = {}
var _material: ShaderMaterial = ShaderMaterial.new()


func _ready() -> void:
	collision_layer = 0
	collision_mask = Layers.PLAYER
	monitorable = false
	var col: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(WIDTH, 1.4, length)
	col.shape = box
	col.position.y = 0.7
	add_child(col)

	if not _shader:
		_shader = Shader.new()
		_shader.code = SHADER_CODE
	_material.shader = _shader
	_material.set_shader_parameter("reps", maxf(1.0, length / 2.2))
	add_to_group(SafeColors.PAINTED)
	repaint()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(WIDTH, length)
	var mesh: MeshInstance3D = MeshInstance3D.new()
	mesh.mesh = plane
	mesh.material_override = _material
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.position.y = 0.03
	add_child(mesh)

	body_entered.connect(_on_body_entered)


func repaint() -> void:
	_material.set_shader_parameter("tint", SafeColors.for_help(color))


func _process(delta: float) -> void:
	for key: Variant in _cool.keys():
		_cool[key] -= delta
		if _cool[key] <= 0.0:
			_cool.erase(key)


func _on_body_entered(body: Node3D) -> void:
	var player: PlayerController = body as PlayerController
	if not player or player.is_dead or (Game.is_online() and not player.is_multiplayer_authority()):
		return
	var id: int = player.get_instance_id()
	if _cool.has(id):
		return
	_cool[id] = COOLDOWN
	player.movement.boost(direction, BOOST_SPEED, HOLD)
	Vfx.ring(player.global_position + Vector3(0, 0.2, 0), 1.8, SafeColors.for_help(color), 0.25, 0.6, 0.2)
	Game.sfx_at(&"jump_pad", global_position, -9.0, 0.15)
