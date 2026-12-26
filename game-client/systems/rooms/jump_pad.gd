class_name JumpPad
extends Area3D

# throws a player into the air along a fixed arc. arenas use these to link
# the floor to raised decks and to give you a fast way out of a corner.

const COOLDOWN: float = 0.35

var launch_velocity: Vector3 = Vector3(0, 21, 0)
var color: Color = Color(0.62, 1.0, 0.36)
var _cool: Dictionary = {}
var _ring: MeshInstance3D
var _pulse: float = 0.0


func _ready() -> void:
	collision_layer = 0
	collision_mask = Layers.PLAYER
	monitorable = false
	var col: CollisionShape3D = CollisionShape3D.new()
	var shape: CylinderShape3D = CylinderShape3D.new()
	shape.radius = 0.95
	shape.height = 1.0
	col.shape = shape
	col.position.y = 0.6
	add_child(col)

	_ring = Vfx.make_flat(0.8, SafeColors.for_help(color))
	_ring.scale = Vector3(1.15, 1.0, 1.15)
	_ring.position.y = 0.26
	add_child(_ring)
	add_to_group(SafeColors.PAINTED)
	repaint()

	body_entered.connect(_on_body_entered)


## the model glows like everything else in its biome, and in one of them that is pink
func repaint() -> void:
	for part: Node in find_children("*", "MeshInstance3D", true, false):
		var mesh: MeshInstance3D = part as MeshInstance3D
		if Skins.source_material_name(mesh) == "biolum":
			mesh.material_override = SafeColors.lamp_material()


func _process(delta: float) -> void:
	_pulse += delta * 3.0
	_ring.set_instance_shader_parameter("tint", Color(SafeColors.for_help(color), 0.55 + 0.45 * sin(_pulse)))
	for key: Variant in _cool.keys():
		_cool[key] -= delta
		if _cool[key] <= 0.0:
			_cool.erase(key)


func _on_body_entered(body: Node3D) -> void:
	var player: PlayerController = body as PlayerController
	if not player or (Game.is_online() and not player.is_multiplayer_authority()):
		return
	var id: int = player.get_instance_id()
	if _cool.has(id):
		return
	_cool[id] = COOLDOWN
	# keep some of the speed they came in with, so pads chain into movement
	var carry: Vector3 = Vector3(player.velocity.x, 0, player.velocity.z) * 0.6
	player.movement.launch(launch_velocity + carry, 0.15)
	Vfx.ring(global_position + Vector3(0, 0.2, 0), 2.6, SafeColors.for_help(color), 0.3, 0.8, 0.25)
	Game.sfx_at(&"jump_pad", global_position, -5.0, 0.08)
