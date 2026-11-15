class_name InputProvider
extends RefCounted

# abstraction for player input.
# the default implementation reads input actions, which carry the keyboard,
# the mouse and any connected controller alike (InputSetup binds the pad).
# override it for bots, network puppets, or replays: the player and weapon
# code only ever talk to this interface.

## presses are ignored until this moment (see `suppress`)
static var _quiet_until_msec: int = 0


## swallows button presses for a moment. a panel calls this as it closes, so
## the press that chose a card or left the pause menu is not also a jump or
## a dash: on a pad those are the same buttons.
static func suppress(seconds: float = 0.15) -> void:
	_quiet_until_msec = maxi(_quiet_until_msec, Time.get_ticks_msec() + int(seconds * 1000.0))


static func _quiet() -> bool:
	return Time.get_ticks_msec() < _quiet_until_msec


## a controller is working a panel: its sticks are moving between cards and
## its buttons are choosing them, so none of that is meant for the player.
static func _pad_in_menu() -> bool:
	return InputSetup.pad_active and UiModal.any_open()


func get_move_vector() -> Vector2:
	if _pad_in_menu():
		return Vector2.ZERO
	return Input.get_vector("move_left", "move_right", "move_forward", "move_backward")


## right-stick camera look, already curved: small tilts are fine aim, a full
## tilt is a full turn. mouse look is event-driven and handled in the player
## controller; this only covers the controller.
func get_look_vector() -> Vector2:
	if not InputMap.has_action("look_left") or _pad_in_menu():
		return Vector2.ZERO
	var v: Vector2 = Input.get_vector("look_left", "look_right", "look_up", "look_down")
	return v * v.length()


func is_jump_pressed() -> bool:
	return _just_pressed("jump")


func is_dash_pressed() -> bool:
	return _just_pressed("dash")


func is_slide_held() -> bool:
	return _action_pressed("slide")


func is_slide_pressed() -> bool:
	return _just_pressed("slide")


func is_shoot_held() -> bool:
	return _action_pressed("shoot")


func is_ability_pressed() -> bool:
	return _just_pressed("ability")


func is_interact_pressed() -> bool:
	return _just_pressed("interact")


func is_weapon_1_pressed() -> bool:
	return _just_pressed("weapon_1")


func is_weapon_2_pressed() -> bool:
	return _just_pressed("weapon_2")


func is_weapon_3_pressed() -> bool:
	return _just_pressed("weapon_3")


## +1 for next weapon, -1 for previous, 0 for none: the mouse wheel, or
## whatever the pad layout puts there.
func get_weapon_cycle() -> int:
	var step: int = 0
	if _just_pressed("weapon_next"):
		step += 1
	if _just_pressed("weapon_prev"):
		step -= 1
	return clampi(step, -1, 1)


# the extra actions are registered at runtime (see InputSetup); guard so a
# scene that skipped that setup doesn't spam "action doesn't exist" errors.
func _action_pressed(action: String) -> bool:
	return InputMap.has_action(action) and Input.is_action_pressed(action) and not _pad_in_menu()


func _just_pressed(action: String) -> bool:
	return InputMap.has_action(action) and Input.is_action_just_pressed(action) and not _quiet() and not _pad_in_menu()
