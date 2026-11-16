class_name Ripper
extends BaseWeapon

# "ripper" — throws a saw disc that cuts through bodies and bounces off
# walls. in a tight room one disc can hit the same pack three times.

const SPEED: float = 42.0
const MAX_DISCS: int = 3
const TWIN_ANGLE: float = 0.07
const TWIN_DAMAGE: float = 0.65

var bounces: int = 4
## discs this ripper has thrown that are still in the air
var _discs: Array = []


func _configure() -> void:
	weapon_id = &"ripper"
	display_name = "ripper"
	model_path = "res://assets/models/grafted-brood-ripper.glb"
	grip_lift = 0.08
	base_damage = 38.0
	fire_interval = 0.72
	weapon_range = 90.0
	weak_mult = 1.3
	recoil_pitch = 1.1
	shake_on_fire = 1.8
	view_kick = 0.06
	tracer_color = Color(1.0, 0.85, 0.5)
	fire_sound = &"disc_fire"
	fire_volume = -4.0
	special_name = "recall"
	special_cooldown = 4.0


func reset_state() -> void:
	super.reset_state()
	_discs.clear()


## discs still flying. a room ending removes projectiles without telling
## anyone, so this asks the discs rather than keeping a running count.
func live_discs() -> int:
	var out: Array = []
	for shot: ProjectileManager.Shot in _discs:
		if shot.alive:
			out.append(shot)
	_discs = out
	return _discs.size()


func _tick(_delta: float, held: bool, _pressed: bool, _released: bool) -> void:
	if not held or not _can_fire() or live_discs() >= _max_live() - (1 if has_flag(&"twin") else 0):
		return
	var pm: ProjectileManager = Game.projectiles()
	if not pm:
		return
	_start_cooldown()
	if has_flag(&"twin"):
		var aim: Vector3 = _aim_dir()
		_throw(pm, aim.rotated(Vector3.UP, TWIN_ANGLE), TWIN_DAMAGE)
		_throw(pm, aim.rotated(Vector3.UP, -TWIN_ANGLE), TWIN_DAMAGE)
	else:
		_throw(pm, _aim_dir(), 1.0)
	_after_shot()


func _throw(pm: ProjectileManager, dir: Vector3, damage_scale: float) -> void:
	var shot: ProjectileManager.Shot = pm.fire_player({
		"position": _aim_origin() + dir * 0.7,
		"velocity": dir * SPEED,
		"life": 3.4,
		"radius": 0.3,
		"color": tracer_color,
		"shape": "disc",
		"spin": 38.0,
		"bounces": bounces + int(flag_value(&"extra_bounces", 0)),
		"pierce": true,
		"source": owner_player,
		"on_hit": _on_hit,
		"on_expire": _on_expire,
		"data": {"scale": damage_scale},
	})
	if shot:
		_discs.append(shot)


## pulls every disc in the air straight back, cutting harder on the way.
func _special() -> bool:
	var home: Vector3 = _aim_origin()
	var any: bool = false
	live_discs()
	for shot: ProjectileManager.Shot in _discs:
		var to: Vector3 = home - shot.position
		var dist: float = to.length()
		if dist < 1.0:
			continue
		var speed: float = SPEED * 1.3
		shot.velocity = to / dist * speed
		shot.life = dist / speed
		shot.bounces = 0
		shot.hit_cooldowns.clear()
		shot.data["scale"] = float(shot.data.get("scale", 1.0)) * 1.3
		any = true
	if any:
		Game.sfx(&"disc_fire", -8.0, 0.1)
	return any


## returns false so the disc keeps flying through the body it just cut.
func _on_hit(shot: ProjectileManager.Shot, collider: Object, pos: Vector3, normal: Vector3) -> bool:
	var dir: Vector3 = shot.velocity.normalized()
	var info: DamageInfo = _resolve_hit(collider, pos, normal, dir, base_damage * float(shot.data.get("scale", 1.0)), {"kind": DamageInfo.KIND_PROJECTILE})
	if info:
		Game.sfx_at(&"disc_hit", pos, -8.0, 0.15)
		if has_flag(&"serrated") and collider.has_method("apply_status"):
			collider.apply_status(&"burn", 3.0, base_damage * 0.35, owner_player)
	return false


func _on_expire(shot: ProjectileManager.Shot, at: Vector3) -> void:
	_discs.erase(shot)
	Vfx.sparks(at, Vector3.UP, tracer_color, 5.0, 120.0)


func hud_state() -> Dictionary:
	var limit: int = _max_live()
	return {"meter": float(limit - mini(live_discs(), limit)) / float(limit), "meter_color": tracer_color, "label": "discs", "invert": true}


## how many discs may be in the air at once: two throws' worth when they come in pairs.
func _max_live() -> int:
	return MAX_DISCS + 1 if has_flag(&"twin") else MAX_DISCS
