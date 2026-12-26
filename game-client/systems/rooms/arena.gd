class_name Arena
extends RefCounted

# the ground a room is played on: how far it reaches, what is taken up, and
# where everybody starts.

var shape: ArenaShape
var layout: StringName = &"open"
var player_spawn: Vector3 = Vector3(0, 2, 0)
var boss_spawn: Vector3 = Vector3(0, 0.2, -12)
## where the altar or font of a peaceful room stands
var focus_point: Vector3 = Vector3.ZERO

var _taken: Array[Rect2] = []


## reserves a footprint. returns false if it overlaps something already there.
func claim(centre: Vector3, half_x: float, half_z: float, margin: float = 1.2) -> bool:
	var r: Rect2 = Rect2(centre.x - half_x - margin, centre.z - half_z - margin, (half_x + margin) * 2.0, (half_z + margin) * 2.0)
	for existing: Rect2 in _taken:
		if existing.intersects(r):
			return false
	take(centre, half_x, half_z)
	return true


## reserves a footprint without asking, for what will stand there in any case.
func take(centre: Vector3, half_x: float, half_z: float) -> void:
	_taken.append(Rect2(centre.x - half_x, centre.z - half_z, half_x * 2.0, half_z * 2.0))


func is_blocked(x: float, z: float, margin: float = 0.8) -> bool:
	for r: Rect2 in _taken:
		if r.grow(margin).has_point(Vector2(x, z)):
			return true
	return false


## a random free point inside the arena, away from the walls. INF if none found.
func free_point(rng: RandomNumberGenerator, wall_margin: float, clearance: float) -> Vector3:
	for attempt: int in 14:
		var p: Vector3 = shape.random_point(rng, wall_margin)
		if p.distance_to(Vector3(player_spawn.x, 0, player_spawn.z)) < 6.0:
			continue
		if is_blocked(p.x, p.z, clearance):
			continue
		return p
	return Vector3.INF
