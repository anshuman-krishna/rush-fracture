class_name Breakables
extends Node

# the cover that can be shot to pieces. everybody may break it, and tells the
# others which one it was.

## in the order they were built, which is the same on every peer. one that is
## gone leaves a null, so the rest keep their numbers.
var _walls: Array[StaticBody3D] = []
var _dust: Color


func collect(arena_root: Node3D, biome: StringName) -> void:
	_dust = Biome.glow(biome)
	for child: Node in arena_root.get_children():
		if child is StaticBody3D and child.has_meta("breakable"):
			_walls.append(child as StaticBody3D)


func forget() -> void:
	_walls.clear()


func hit(wall: StaticBody3D, hits: int = 1) -> void:
	if not is_instance_valid(wall) or not wall.has_meta("breakable"):
		return
	var left: int = int(wall.get_meta("hit_points")) - hits
	wall.set_meta("hit_points", left)
	_shake(wall)
	if left > 0:
		return
	var number: int = _walls.find(wall)
	_break(wall)
	if Game.is_online() and number >= 0:
		_rpc_broken.rpc(number)


func hit_around(centre: Vector3, radius: float) -> void:
	for wall: StaticBody3D in _walls.duplicate():
		if is_instance_valid(wall) and wall.global_position.distance_to(centre) <= radius + 1.5:
			hit(wall, 3)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_broken(number: int) -> void:
	if number >= 0 and number < _walls.size() and is_instance_valid(_walls[number]):
		_break(_walls[number])


func _shake(wall: StaticBody3D) -> void:
	var model: Node3D = wall.get_node_or_null("WallModel") as Node3D
	if model:
		var tw: Tween = model.create_tween()
		for x: float in [0.06, -0.06, 0.0]:
			tw.tween_property(model, "position:x", x, 0.03)


func _break(wall: StaticBody3D) -> void:
	var at: Vector3 = wall.global_position + Vector3(0, 1.0, 0)
	Vfx.chunks(at, _dust.darkened(0.4), 7.0)
	Vfx.sparks(at, Vector3.UP, _dust, 6.0, 160.0)
	Game.sfx_at(&"wall_break", at, -5.0, 0.15)
	var number: int = _walls.find(wall)
	if number >= 0:
		_walls[number] = null
	wall.queue_free()
