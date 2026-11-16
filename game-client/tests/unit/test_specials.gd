extends "res://tests/unit/test_case.gd"

# weapon specials: every weapon has one, it goes off only when ready, a press
# with nothing to act on costs nothing, and the cooldown comes back.


class Probe extends BaseWeapon:
	var answer: bool = true
	var used: int = 0

	func _configure() -> void:
		weapon_id = &"probe"
		special_name = "probe"
		special_cooldown = 2.0

	func _special() -> bool:
		if answer:
			used += 1
		return answer


func _probe() -> Probe:
	var p: Probe = Probe.new()
	p._configure()
	p.is_active = true
	return p


func test_every_weapon_has_a_special() -> void:
	for id: StringName in WeaponDefs.ORDER:
		var weapon: BaseWeapon = WeaponDefs.create(id)
		weapon._configure()
		check(weapon.has_special(), "%s has a special" % id)
		check(weapon.special_cooldown >= 1.0, "%s: the special has a real cooldown" % id)
		check(String(WeaponDefs.CATALOG[id].get("special", "")).begins_with(weapon.special_name + ":"),
			"%s: the armory text starts with the special's name" % id)
		check(weapon.special_ready(), "%s: the special starts ready" % id)
		near(weapon.special_ratio(), 1.0, "%s: a ready special shows full" % id)
		weapon.free()


func test_special_goes_off_then_cools_down() -> void:
	var p: Probe = _probe()
	check(p.try_special(), "a ready special goes off")
	eq(p.used, 1, "it ran once")
	check(not p.try_special(), "it cannot go off again straight away")
	eq(p.used, 1, "and did not run again")
	check(p.special_ratio() < 0.05, "the meter empties")
	for i: int in 60:
		p.tick(0.02, false, false, false)
	check(not p.special_ready(), "not back after 1.2 of 2 seconds")
	check(p.special_ratio() > 0.5 and p.special_ratio() < 0.7, "the meter is about 60%% full (%.2f)" % p.special_ratio())
	for i: int in 45:
		p.tick_holstered(0.02)
	check(p.special_ready(), "back after 2 seconds, holstered or not")
	check(p.try_special(), "and goes off again")
	p.free()


func test_nothing_to_do_costs_nothing() -> void:
	var p: Probe = _probe()
	p.answer = false
	check(not p.try_special(), "a special with nothing to act on reports so")
	check(p.special_ready(), "and is still ready")
	p.answer = true
	check(p.try_special(), "then goes off when there is something")
	p.free()


func test_only_when_the_weapon_is_up() -> void:
	var p: Probe = _probe()
	p.is_active = false
	check(not p.try_special(), "a holstered weapon does not use its special")
	p.is_active = true
	p._equip_timer = 0.2
	check(not p.try_special(), "nor one still being raised")
	p._equip_timer = 0.0
	check(p.try_special(), "a raised one does")
	p.reset_state()
	check(p.special_ready(), "a new run starts with it ready")
	p.free()


func test_specials_are_bound_to_q_and_right_mouse() -> void:
	InputSetup.ensure()
	var key: bool = false
	var mouse: bool = false
	for ev: InputEvent in InputMap.action_get_events("ability"):
		if ev is InputEventKey and (ev as InputEventKey).physical_keycode == KEY_Q:
			key = true
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
			mouse = true
	check(key, "Q uses the special")
	check(mouse, "the right mouse button uses the special")
	check(not InputMap.has_action("alt_fire"), "the old unused alt_fire action is gone")
	var s: GameSettings = GameSettings.new()
	s.set_key_for_action("ability", KEY_F)
	mouse = false
	for ev: InputEvent in InputMap.action_get_events("ability"):
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_RIGHT:
			mouse = true
	check(mouse, "rebinding the key keeps the right mouse button")
	s.reset_key_for_action("ability")
