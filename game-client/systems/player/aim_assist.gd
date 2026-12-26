class_name AimAssist
extends RefCounted

# aim help for players on a controller. a thumbstick cannot flick or hold a
# moving target the way a mouse can, so the game does two things for it:
#
#   friction  the view turns more slowly while the crosshair is on an enemy
#   pull      the view drifts toward the enemy nearest the crosshair
#
# "light" does a little of each and only while the player is doing something.
# "strong" holds the nearest enemy on its own, which is close to an aimbot.
# mouse players never get any of it.

const OFF: int = 0
const LIGHT: int = 1
const STRONG: int = 2
const LEVEL_NAMES: Array[String] = ["off", "light", "strong"]

## cone: how far off the crosshair an enemy can be and still be helped, radians
## pull: how fast the view closes the gap, as a fraction of it per second
## slow: stick speed while on target
## reach: how far away an enemy can be, metres
## track: how much of the target's own movement across the view is followed
## each frame. without it the pull always trails a moving enemy.
const LEVELS: Array[Dictionary] = [
	{},
	{"cone": 0.16, "pull": 2.2, "slow": 0.55, "reach": 45.0, "needs_input": true, "track": 0.5},
	{"cone": 0.34, "pull": 9.0, "slow": 0.4, "reach": 60.0, "needs_input": false, "track": 1.0},
]


static func valid(level: int) -> int:
	return clampi(level, OFF, STRONG)


## what to do to this player's view this frame: how much to slow the stick
## ("slow"), how far to turn it ("yaw", "pitch"), and toward whom ("target").
## nothing at all unless they are on a pad.
static func help(player: PlayerController, look: Vector2, delta: float) -> Dictionary:
	var none: Dictionary = {"yaw": 0.0, "pitch": 0.0, "slow": 1.0, "target": null}
	var level: int = valid(player.aim_assist)
	if level == OFF or not InputSetup.pad_active or player.controls_locked:
		return none
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and DisplayServer.get_name() != "headless":
		# a panel is open
		return none
	var origin: Vector3 = player.head.global_position
	var yaw: float = player.global_rotation.y
	var pitch: float = player.head.rotation.x
	var targets: Array = _in_reach(player.get_tree(), origin, float(LEVELS[level].reach))
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	# the nearest to the crosshair that can actually be seen; three tries
	var skip: Array = []
	for attempt: int in 3:
		var index: int = pick(origin, yaw, pitch, targets, level, skip)
		if index < 0:
			return none
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, targets[index].point, Layers.WORLD)
		if space.intersect_ray(query).is_empty():
			var engaged: bool = look != Vector2.ZERO or player.input.is_shoot_held() or player.input.get_move_vector() != Vector2.ZERO
			return steer(origin, yaw, pitch, targets[index], level, delta, engaged).merged({"target": targets[index].enemy})
		skip.append(index)
	return none


static func _in_reach(tree: SceneTree, origin: Vector3, reach: float) -> Array:
	var out: Array = []
	for enemy: EnemyBase in tree.get_nodes_in_group("enemies"):
		if enemy.is_dying or not enemy.health or not enemy.health.is_alive():
			continue
		var point: Vector3 = enemy.aim_point()
		if origin.distance_squared_to(point) <= reach * reach:
			out.append({"point": point, "radius": maxf(0.35, enemy.body_radius), "enemy": enemy, "velocity": enemy.velocity})
	return out


## the direction a view with this yaw and pitch looks along.
static func forward(yaw: float, pitch: float) -> Vector3:
	return Basis.from_euler(Vector3(pitch, yaw, 0.0)) * Vector3.FORWARD


## the yaw and pitch that look from `origin` at `point`.
static func angles_to(origin: Vector3, point: Vector3) -> Vector2:
	var dir: Vector3 = point - origin
	var flat: float = Vector2(dir.x, dir.z).length()
	return Vector2(atan2(-dir.x, -dir.z), atan2(dir.y, flat))


## which target the crosshair is nearest, or -1. a target is a dictionary with
## a "point" and a "radius". `skip` lists indices to ignore (out of sight).
static func pick(origin: Vector3, yaw: float, pitch: float, targets: Array, level: int, skip: Array = []) -> int:
	var cfg: Dictionary = LEVELS[valid(level)]
	if cfg.is_empty():
		return -1
	var fwd: Vector3 = forward(yaw, pitch)
	var best: int = -1
	var best_score: float = INF
	for i: int in targets.size():
		if skip.has(i):
			continue
		var point: Vector3 = targets[i].point
		var dist: float = origin.distance_to(point)
		if dist < 0.6 or dist > float(cfg.reach):
			continue
		var off: float = fwd.angle_to(point - origin)
		var body: float = atan(float(targets[i].get("radius", 0.5)) / dist)
		var gap: float = maxf(0.0, off - body)
		if gap > float(cfg.cone):
			continue
		# nearest to the crosshair wins; between equals, the closer enemy
		var score: float = gap + dist * 0.0005
		if score < best_score:
			best_score = score
			best = i
	return best


## how to adjust the view this frame for one target.
## a target is a dictionary with a "point", a "radius" and optionally a
## "velocity" (metres a second).
## returns "yaw" and "pitch" to add to the view, and "slow", a multiplier for
## the player's own stick turn. `engaged`: the player is steering, moving or
## firing (the light level only pulls then).
static func steer(origin: Vector3, yaw: float, pitch: float, target: Dictionary, level: int, delta: float, engaged: bool) -> Dictionary:
	var out: Dictionary = {"yaw": 0.0, "pitch": 0.0, "slow": 1.0}
	var cfg: Dictionary = LEVELS[valid(level)]
	if cfg.is_empty():
		return out
	var point: Vector3 = target.point
	var dist: float = origin.distance_to(point)
	if dist < 0.6:
		return out
	var want: Vector2 = angles_to(origin, point)
	var d_yaw: float = wrapf(want.x - yaw, -PI, PI)
	var d_pitch: float = want.y - pitch
	var off: float = forward(yaw, pitch).angle_to(point - origin)
	var body: float = atan(float(target.get("radius", 0.5)) / dist)

	# friction: full on the body, fading out to nothing a body-width past it
	var on_target: float = 1.0 - clampf((off - body) / maxf(body, 0.02), 0.0, 1.0)
	out.slow = lerpf(1.0, float(cfg.slow), on_target)

	if cfg.needs_input and not engaged:
		return out
	# pull hardest at the edge of the cone's inner half, never past the target
	var gap: float = maxf(0.0, off - body)
	var weight: float = 1.0 - clampf(gap / float(cfg.cone), 0.0, 1.0) * 0.5
	var step: float = clampf(float(cfg.pull) * delta * weight, 0.0, 1.0)
	out.yaw = d_yaw * step
	out.pitch = d_pitch * step

	# follow the target's own movement this frame, then pull on top of that
	var velocity: Vector3 = target.get("velocity", Vector3.ZERO)
	if velocity != Vector3.ZERO:
		var next: Vector2 = angles_to(origin, point + velocity * delta)
		var track: float = float(cfg.get("track", 0.0))
		out.yaw += wrapf(next.x - want.x, -PI, PI) * track
		out.pitch += (next.y - want.y) * track
	return out
