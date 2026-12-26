class_name PlayerMovement
extends RefCounted

# how a player moves. it is built around keeping speed: dash and slide push you
# past your normal run speed, air strafing steers that speed without bleeding
# it, and landing into a jump or slide carries it on.

signal dashed
## a speed strip pushed this player
signal boosted
signal jumped
signal landed(fall_speed: float)
signal slide_started
signal slammed(impact_position: Vector3, fall_speed: float)

const COYOTE_TIME: float = 0.12
const JUMP_BUFFER: float = 0.13
const BHOP_GRACE: float = 0.12
const SLIDE_MIN_SPEED: float = 6.0
const SLIDE_END_SPEED: float = 4.5
const SLIDE_BOOST: float = 4.0
const SLIDE_COOLDOWN: float = 0.35
const SLAM_SPEED: float = 44.0
const SLAM_MIN_HEIGHT: float = 1.6
const DASH_INVULN: float = 0.18
const MAX_HORIZONTAL_SPEED: float = 46.0
const MASK: int = Layers.WORLD | Layers.ENEMY

var is_dashing: bool = false
var is_sliding: bool = false
var is_slamming: bool = false
var dash_charges_ready: int = 1
## slide on a press and stand on the next, instead of holding (settings)
var toggle_slide: bool = false:
	set(value):
		toggle_slide = value
		_slide_latched = false

var _body: PlayerController
var _slide_latched: bool = false
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _dash_timer: float = 0.0
var _dash_recharge: float = 0.0
var _dash_direction: Vector3 = Vector3.ZERO
var _coyote: float = 0.0
var _jump_buffer: float = 0.0
var _air_jumps_used: int = 0
var _landing_grace: float = 0.0
var _slide_cooldown: float = 0.0
var _was_on_floor: bool = true
var _fall_speed: float = 0.0
var _slam_start_y: float = 0.0
var _step_distance: float = 0.0
var _launch_lock: float = 0.0
## a speed strip's push: while above zero, running speed bleeds off slowly
var _boost_hold: float = 0.0


func _init(body: PlayerController) -> void:
	_body = body


func reset() -> void:
	stop()
	_dash_recharge = 0.0
	_air_jumps_used = 0
	_launch_lock = 0.0
	_boost_hold = 0.0
	dash_charges_ready = dash_charges()


## stops whatever was going on. the dead only fall.
func stop() -> void:
	is_dashing = false
	is_slamming = false
	_body.collision_mask = MASK
	_end_slide()
	_slide_latched = false


# --- each physics frame -----------------------------------------------------------

func cool_down(delta: float) -> void:
	_slide_cooldown = maxf(0.0, _slide_cooldown - delta)
	_launch_lock = maxf(0.0, _launch_lock - delta)
	_boost_hold = maxf(0.0, _boost_hold - delta)
	_recharge_dash(delta)


func fall(delta: float) -> void:
	_body.velocity.x = move_toward(_body.velocity.x, 0.0, 20.0 * delta)
	_body.velocity.z = move_toward(_body.velocity.z, 0.0, 20.0 * delta)
	_body.velocity.y -= _gravity * delta
	_body.move_and_slide()


func move(delta: float) -> void:
	var on_floor: bool = _body.is_on_floor()
	if on_floor:
		_coyote = COYOTE_TIME
		_air_jumps_used = 0
	else:
		_coyote = maxf(0.0, _coyote - delta)
		_fall_speed = maxf(_fall_speed, -_body.velocity.y)
	_landing_grace = maxf(0.0, _landing_grace - delta)

	var wish: Vector3 = Vector3.ZERO
	if not _body.controls_locked:
		var mv: Vector2 = _body.input.get_move_vector()
		if mv.length() > 1.0:
			mv = mv.normalized()
		wish = _body.transform.basis * Vector3(mv.x, 0, mv.y)
		wish.y = 0.0

		if _body.input.is_jump_pressed():
			_jump_buffer = JUMP_BUFFER
		if _body.input.is_dash_pressed():
			_try_dash(wish)
		_handle_slide_input(on_floor)
	_jump_buffer = maxf(0.0, _jump_buffer - delta)

	if is_dashing:
		_dash_timer -= delta
		_body.velocity = _dash_direction * _body.stats.value(&"dash_force")
		if _dash_timer <= 0.0:
			_end_dash()
	else:
		_apply_gravity(delta, on_floor)
		_try_jump(on_floor)
		if is_sliding:
			_move_slide(delta, wish, on_floor)
		elif on_floor:
			_move_ground(delta, wish)
		else:
			_move_air(delta, wish)

	_limit_speed()
	_body.move_and_slide()

	var now_on_floor: bool = _body.is_on_floor()
	if now_on_floor and not _was_on_floor:
		_on_landed()
	_was_on_floor = now_on_floor
	if now_on_floor:
		_step_tick(delta)


func _apply_gravity(delta: float, on_floor: bool) -> void:
	if is_slamming:
		_body.velocity.y = -SLAM_SPEED
		return
	if not on_floor:
		_body.velocity.y -= _gravity * _body.stats.value(&"gravity_scale") * delta


func _move_ground(delta: float, wish: Vector3) -> void:
	var cap: float = _body.stats.value(&"move_speed")
	var hvel: Vector3 = Vector3(_body.velocity.x, 0, _body.velocity.z)
	var speed: float = hvel.length()

	# just landed while moving faster than a run: hold that speed for a
	# moment so a well-timed jump or slide carries it on
	if speed > cap + 0.5 and _landing_grace > 0.0:
		return

	if wish.length() > 0.01:
		var target: Vector3 = wish.normalized() * cap * minf(wish.length(), 1.0)
		var rate: float = _body.stats.value(&"acceleration")
		if speed > cap + 0.5:
			# over speed: bleed toward run speed at friction rate, still steerable.
			# just off a speed strip it bleeds far slower
			rate = _body.stats.value(&"friction") * (0.15 if _boost_hold > 0.0 else 1.0)
			target = wish.normalized() * cap
		hvel = hvel.move_toward(target, rate * delta)
	else:
		hvel = hvel.move_toward(Vector3.ZERO, _body.stats.value(&"friction") * delta)
	_body.velocity.x = hvel.x
	_body.velocity.z = hvel.z


func _move_air(delta: float, wish: Vector3) -> void:
	var cap: float = _body.stats.value(&"move_speed")
	var hvel: Vector3 = Vector3(_body.velocity.x, 0, _body.velocity.z)
	if _launch_lock <= 0.0 and wish.length() > 0.01:
		# classic air strafe: only add speed along the wish direction up to the
		# run cap, which lets you redirect momentum without ever losing it
		var dir: Vector3 = wish.normalized()
		var along: float = hvel.dot(dir)
		var add: float = clampf(cap - along, 0.0, _body.stats.value(&"air_acceleration") * delta)
		hvel += dir * add
	else:
		var drag: float = _body.stats.value(&"air_friction") * delta
		hvel = hvel.move_toward(Vector3.ZERO, drag)
	_body.velocity.x = hvel.x
	_body.velocity.z = hvel.z


func _move_slide(delta: float, wish: Vector3, on_floor: bool) -> void:
	var hvel: Vector3 = Vector3(_body.velocity.x, 0, _body.velocity.z)
	var speed: float = hvel.length()
	if on_floor:
		speed = maxf(0.0, speed - _body.stats.value(&"slide_friction") * delta)
	if speed > 0.01:
		var dir: Vector3 = hvel.normalized()
		if wish.length() > 0.01:
			# gentle steering: lean the slide toward where you're holding
			dir = dir.slerp(wish.normalized(), clampf(2.2 * delta, 0.0, 1.0)).normalized()
		hvel = dir * speed
	_body.velocity.x = hvel.x
	_body.velocity.z = hvel.z
	if on_floor and speed < SLIDE_END_SPEED:
		_end_slide()


func _limit_speed() -> void:
	var hvel: Vector2 = Vector2(_body.velocity.x, _body.velocity.z)
	if hvel.length() > MAX_HORIZONTAL_SPEED:
		hvel = hvel.normalized() * MAX_HORIZONTAL_SPEED
		_body.velocity.x = hvel.x
		_body.velocity.z = hvel.y
	_body.velocity.y = clampf(_body.velocity.y, -60.0, 60.0)


func _on_landed() -> void:
	var speed: float = _fall_speed
	_fall_speed = 0.0
	_landing_grace = BHOP_GRACE
	if is_slamming:
		is_slamming = false
		var drop: float = maxf(0.0, _slam_start_y - _body.global_position.y)
		slammed.emit(_body.global_position - Vector3(0, PlayerController.STAND_HEIGHT * 0.5, 0), maxf(speed, drop * 6.0))
	landed.emit(speed)


func _step_tick(delta: float) -> void:
	if is_sliding or is_dashing:
		return
	var speed: float = _body.horizontal_speed()
	if speed < 3.0:
		_step_distance = 0.0
		return
	_step_distance += speed * delta
	if _step_distance >= 3.2:
		_step_distance = 0.0
		Game.sfx(&"step", -16.0, 0.15)


# --- slide and slam ----------------------------------------------------------------

func _handle_slide_input(on_floor: bool) -> void:
	var held: bool = _body.input.is_slide_held()
	var pressed: bool = _body.input.is_slide_pressed()
	if toggle_slide:
		if pressed:
			_slide_latched = not _slide_latched
		held = _slide_latched

	if is_sliding:
		if not held:
			_end_slide()
		return

	if pressed and not on_floor and not is_slamming and not is_dashing:
		if _height_above_ground() >= SLAM_MIN_HEIGHT:
			# a slam is its own thing: it should not leave a slide waiting
			_slide_latched = false
			is_slamming = true
			_slam_start_y = _body.global_position.y
			_body.velocity.x *= 0.35
			_body.velocity.z *= 0.35
			return

	if held and on_floor and _slide_cooldown <= 0.0 and not is_dashing and _body.horizontal_speed() >= SLIDE_MIN_SPEED:
		_start_slide()


func _height_above_ground() -> float:
	var space: PhysicsDirectSpaceState3D = _body.get_world_3d().direct_space_state
	var from: Vector3 = _body.global_position
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + Vector3(0, -30.0, 0), Layers.WORLD)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return 30.0
	return from.y - PlayerController.STAND_HEIGHT * 0.5 - hit.position.y


func _start_slide() -> void:
	is_sliding = true
	_body.crouch(true)
	var hvel: Vector3 = Vector3(_body.velocity.x, 0, _body.velocity.z)
	var speed: float = minf(hvel.length() + SLIDE_BOOST, maxf(hvel.length(), _body.stats.value(&"move_speed") * 1.9))
	hvel = hvel.normalized() * speed
	_body.velocity.x = hvel.x
	_body.velocity.z = hvel.z
	slide_started.emit()


func _end_slide() -> void:
	if not is_sliding:
		return
	is_sliding = false
	_slide_latched = false
	_slide_cooldown = SLIDE_COOLDOWN
	_body.crouch(false)


# --- jump and dash -----------------------------------------------------------------

func _try_jump(on_floor: bool) -> void:
	if _jump_buffer <= 0.0:
		return
	var force: float = _body.stats.value(&"jump_force")
	if on_floor or _coyote > 0.0:
		_jump_buffer = 0.0
		_coyote = 0.0
		is_slamming = false
		_body.velocity.y = force
		if is_sliding:
			# slide hop: leave the ground with the slide's speed intact
			_end_slide()
			var hvel: Vector3 = Vector3(_body.velocity.x, 0, _body.velocity.z) * 1.06
			_body.velocity.x = hvel.x
			_body.velocity.z = hvel.z
		jumped.emit()
	elif _air_jumps_used < int(round(_body.stats.value(&"air_jumps"))) and not is_slamming:
		_jump_buffer = 0.0
		_air_jumps_used += 1
		_body.velocity.y = force * 0.95
		jumped.emit()


func _try_dash(wish: Vector3) -> void:
	if is_dashing or dash_charges_ready <= 0:
		return
	if wish.length() > 0.01:
		_dash_direction = wish.normalized()
	else:
		_dash_direction = -_body.transform.basis.z
		_dash_direction.y = 0.0
		_dash_direction = _dash_direction.normalized()

	dash_charges_ready -= 1
	if _dash_recharge <= 0.0:
		_dash_recharge = maxf(0.05, _body.stats.value(&"dash_cooldown"))
	is_dashing = true
	is_slamming = false
	_end_slide()
	_dash_timer = _body.stats.value(&"dash_duration")
	_body.grant_invulnerability(DASH_INVULN)
	# pass through enemies while dashing
	_body.collision_mask = Layers.WORLD
	_body.velocity = _dash_direction * _body.stats.value(&"dash_force")
	dashed.emit()


func _end_dash() -> void:
	is_dashing = false
	_body.collision_mask = MASK
	# come out of the dash still carrying more than run speed
	var carry: float = maxf(_body.stats.value(&"move_speed") * 1.45, 0.0)
	_body.velocity = _dash_direction * carry
	_landing_grace = BHOP_GRACE


func _recharge_dash(delta: float) -> void:
	var max_charges: int = dash_charges()
	if dash_charges_ready >= max_charges:
		_dash_recharge = 0.0
		return
	if _dash_recharge <= 0.0:
		_dash_recharge = maxf(0.05, _body.stats.value(&"dash_cooldown"))
	_dash_recharge -= delta
	if _dash_recharge <= 0.0:
		dash_charges_ready += 1
		if dash_charges_ready < max_charges:
			_dash_recharge = maxf(0.05, _body.stats.value(&"dash_cooldown"))


func dash_charges() -> int:
	return maxi(1, int(round(_body.stats.value(&"dash_charges"))))


## 0..1 progress toward the next dash charge (1 when a charge is ready and none recharging).
func dash_recharge_ratio() -> float:
	if dash_charges_ready >= dash_charges():
		return 1.0
	var cd: float = maxf(0.05, _body.stats.value(&"dash_cooldown"))
	return clampf(1.0 - _dash_recharge / cd, 0.0, 1.0)


## takes `ratio` of a full cooldown off the dash charge that is recharging.
func refund_dash(ratio: float) -> void:
	if dash_charges_ready < dash_charges():
		_recharge_dash(maxf(0.05, _body.stats.value(&"dash_cooldown")) * ratio)


# --- pushed by something else ------------------------------------------------------

## throws the player (jump pads, knock-ups). `lock` briefly suspends air
## steering so the arc is not cancelled by held input.
func launch(new_velocity: Vector3, lock: float = 0.0) -> void:
	is_slamming = false
	is_dashing = false
	_body.collision_mask = MASK
	_end_slide()
	_body.velocity = new_velocity
	_launch_lock = lock
	_air_jumps_used = 0
	_coyote = 0.0


## a speed strip: at least `speed` along `dir`, kept for `hold` seconds so
## it carries into a jump or a slide. sideways speed is left alone.
func boost(dir: Vector3, speed: float, hold: float = 0.6) -> void:
	var d: Vector3 = Vector3(dir.x, 0, dir.z)
	if d.length() < 0.01:
		return
	d = d.normalized()
	var hvel: Vector3 = Vector3(_body.velocity.x, 0, _body.velocity.z)
	var along: float = hvel.dot(d)
	if along < speed:
		hvel += d * (speed - along)
	_body.velocity.x = hvel.x
	_body.velocity.z = hvel.z
	_boost_hold = maxf(_boost_hold, hold)
	_landing_grace = maxf(_landing_grace, BHOP_GRACE)
	boosted.emit()
