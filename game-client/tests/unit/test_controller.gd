extends "res://tests/unit/test_case.gd"

# controllers: which button does what, what each button is called on an
# xbox, playstation or nintendo pad, and the aim assist maths.


func before_each() -> void:
	InputSetup.ensure()
	InputSetup.apply_pad(InputSetup.DEFAULT_LAYOUT, false, 0.2)
	InputSetup.pad_active = false
	InputSetup.style_override = ""


func after_each() -> void:
	InputSetup.apply_pad(InputSetup.DEFAULT_LAYOUT, false, 0.2)
	InputSetup.pad_active = false
	InputSetup.style_override = ""


func _button(index: JoyButton) -> InputEventJoypadButton:
	var ev: InputEventJoypadButton = InputEventJoypadButton.new()
	ev.button_index = index
	ev.pressed = true
	ev.device = 0
	return ev


func _axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var ev: InputEventJoypadMotion = InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	ev.device = 0
	return ev


func _key(code: Key) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = true
	return ev


func test_standard_layout_reaches_every_action() -> void:
	check(_button(JOY_BUTTON_A).is_action_pressed("jump"), "A jumps")
	check(_button(JOY_BUTTON_B).is_action_pressed("dash"), "B dashes")
	check(_button(JOY_BUTTON_RIGHT_STICK).is_action_pressed("slide"), "clicking the right stick slides")
	check(_button(JOY_BUTTON_LEFT_SHOULDER).is_action_pressed("slide"), "the left bumper slides")
	check(_axis(JOY_AXIS_TRIGGER_LEFT, 1.0).is_action_pressed("ability"), "the left trigger is the weapon special")
	check(not _axis(JOY_AXIS_TRIGGER_LEFT, 1.0).is_action_pressed("slide"), "and no longer slides")
	check(_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0).is_action_pressed("shoot"), "the right trigger fires")
	check(not _axis(JOY_AXIS_TRIGGER_RIGHT, 0.1).is_action_pressed("shoot"), "a resting trigger does not fire")
	check(_button(JOY_BUTTON_DPAD_LEFT).is_action_pressed("weapon_1"), "d-pad left is weapon 1")
	check(_button(JOY_BUTTON_DPAD_UP).is_action_pressed("weapon_2"), "d-pad up is weapon 2")
	check(_button(JOY_BUTTON_DPAD_RIGHT).is_action_pressed("weapon_3"), "d-pad right is weapon 3")
	check(_button(JOY_BUTTON_RIGHT_SHOULDER).is_action_pressed("weapon_next"), "right bumper is next weapon")
	check(_button(JOY_BUTTON_DPAD_DOWN).is_action_pressed("weapon_prev"), "d-pad down is previous weapon")
	check(_button(JOY_BUTTON_Y).is_action_pressed("reroll"), "Y deals the cards again")
	check(_button(JOY_BUTTON_START).is_action_pressed("pause"), "start pauses")


func test_sticks_move_and_look() -> void:
	check(_axis(JOY_AXIS_LEFT_X, -1.0).is_action_pressed("move_left"), "left stick left")
	check(_axis(JOY_AXIS_LEFT_X, 1.0).is_action_pressed("move_right"), "left stick right")
	check(_axis(JOY_AXIS_LEFT_Y, -1.0).is_action_pressed("move_forward"), "left stick up")
	check(_axis(JOY_AXIS_LEFT_Y, 1.0).is_action_pressed("move_backward"), "left stick down")
	check(_axis(JOY_AXIS_RIGHT_X, -1.0).is_action_pressed("look_left"), "right stick left")
	check(_axis(JOY_AXIS_RIGHT_Y, 1.0).is_action_pressed("look_down"), "right stick down")
	check(not _axis(JOY_AXIS_LEFT_X, -0.1).is_action_pressed("move_left"), "inside the dead zone nothing moves")
	check(not _axis(JOY_AXIS_RIGHT_X, 1.0).is_action_pressed("move_right"), "the right stick does not move you")


## the bug this layer exists to prevent: on a pad, "back" is the dash button.
func test_dash_button_does_not_open_the_pause_menu() -> void:
	var b: InputEventJoypadButton = _button(JOY_BUTTON_B)
	check(b.is_action_pressed("ui_cancel"), "B is 'back' in menus (which is why pause needs its own action)")
	check(_button(JOY_BUTTON_A).is_action_pressed("ui_accept"), "A presses the focused button in menus")
	check(not b.is_action_pressed("pause"), "B does not pause")
	check(_key(KEY_ESCAPE).is_action_pressed("pause"), "escape pauses")


func test_keyboard_bindings_survive_a_layout_change() -> void:
	for layout: String in InputSetup.LAYOUT_ORDER:
		InputSetup.apply_pad(layout, true, 0.3)
		check(_key(KEY_SPACE).is_action_pressed("jump"), "space still jumps (%s)" % layout)
		check(_key(KEY_W).is_action_pressed("move_forward"), "W still moves (%s)" % layout)
		check(_key(KEY_CTRL).is_action_pressed("slide"), "ctrl still slides (%s)" % layout)
		eq(InputSetup.key_label("jump"), "Space", "the key label ignores pad events (%s)" % layout)


func test_bumper_jumper_and_back_again() -> void:
	InputSetup.apply_pad("bumper jumper", false, 0.2)
	check(_button(JOY_BUTTON_LEFT_SHOULDER).is_action_pressed("jump"), "left bumper jumps")
	check(_button(JOY_BUTTON_A).is_action_pressed("jump"), "A still jumps")
	check(_button(JOY_BUTTON_RIGHT_SHOULDER).is_action_pressed("dash"), "right bumper dashes")
	check(not _button(JOY_BUTTON_B).is_action_pressed("dash"), "B no longer dashes")
	check(not _button(JOY_BUTTON_LEFT_SHOULDER).is_action_pressed("slide"), "left bumper no longer slides")
	check(_axis(JOY_AXIS_TRIGGER_LEFT, 1.0).is_action_pressed("ability"), "the left trigger is still the special")
	check(_button(JOY_BUTTON_X).is_action_pressed("slide"), "X slides")
	InputSetup.apply_pad("standard", false, 0.2)
	check(not _button(JOY_BUTTON_LEFT_SHOULDER).is_action_pressed("jump"), "back on standard the bumper does not jump")
	check(_button(JOY_BUTTON_B).is_action_pressed("dash"), "back on standard B dashes")
	eq(InputSetup.valid_layout("no such layout"), InputSetup.DEFAULT_LAYOUT, "an unknown layout falls back")


func test_no_button_does_two_things_in_one_layout() -> void:
	for layout: String in InputSetup.PAD_LAYOUTS:
		var seen: Dictionary = {}
		var map: Dictionary = InputSetup.PAD_LAYOUTS[layout]
		for action: String in map:
			check(InputMap.has_action(action), "%s: %s is a real action" % [layout, action])
			for code: int in map[action]:
				check(not seen.has(code), "%s: %s and %s share a button" % [layout, action, seen.get(code, "")])
				seen[code] = action
		for needed: String in ["shoot", "ability", "jump", "dash", "slide", "weapon_next", "weapon_prev", "reroll", "pause"]:
			check(map.has(needed), "%s binds %s" % [layout, needed])


func test_swap_sticks() -> void:
	InputSetup.apply_pad("standard", true, 0.2)
	check(_axis(JOY_AXIS_RIGHT_X, -1.0).is_action_pressed("move_left"), "swapped: right stick moves")
	check(_axis(JOY_AXIS_LEFT_X, -1.0).is_action_pressed("look_left"), "swapped: left stick looks")
	check(not _axis(JOY_AXIS_LEFT_X, -1.0).is_action_pressed("move_left"), "swapped: left stick no longer moves")
	eq(InputSetup.pad_label("move_left"), "right stick", "the label follows the swap")


func test_button_names_per_pad() -> void:
	eq(InputSetup.code_label(JOY_BUTTON_A, "xbox"), "A", "xbox bottom button")
	eq(InputSetup.code_label(JOY_BUTTON_A, "playstation"), "Cross", "playstation bottom button")
	eq(InputSetup.code_label(JOY_BUTTON_A, "nintendo"), "B", "nintendo bottom button")
	eq(InputSetup.code_label(JOY_BUTTON_B, "playstation"), "Circle", "playstation right button")
	eq(InputSetup.code_label(JOY_BUTTON_Y, "playstation"), "Triangle", "playstation top button")
	eq(InputSetup.code_label(InputSetup.RT, "xbox"), "RT", "xbox right trigger")
	eq(InputSetup.code_label(InputSetup.RT, "playstation"), "R2", "playstation right trigger")
	eq(InputSetup.code_label(InputSetup.LT, "nintendo"), "ZL", "nintendo left trigger")
	eq(InputSetup.code_label(JOY_BUTTON_START, "playstation"), "Options", "playstation start")
	eq(InputSetup.code_label(JOY_BUTTON_START, "xbox"), "Menu", "xbox start")
	eq(InputSetup.code_label(JOY_BUTTON_DPAD_UP, "playstation"), "D-pad up", "d-pad is the same everywhere")
	# every button a layout uses has a name on every pad
	for style: String in InputSetup.PAD_STYLES:
		for layout: String in InputSetup.PAD_LAYOUTS:
			for action: String in InputSetup.PAD_LAYOUTS[layout]:
				for code: int in InputSetup.PAD_LAYOUTS[layout][action]:
					ne(InputSetup.code_label(code, style), "?", "%s has a name for code %d" % [style, code])
	eq(InputSetup.pad_label("jump", "playstation"), "Cross", "action to label")
	eq(InputSetup.pad_label("no_such_action", "xbox"), "?", "an unbound action has no label")


func test_pad_family_from_its_name() -> void:
	eq(InputSetup.style_for_name("Xbox Series X Controller"), "xbox", "xbox series")
	eq(InputSetup.style_for_name("XInput Gamepad"), "xbox", "xinput")
	eq(InputSetup.style_for_name("Xbox Wireless Controller"), "xbox", "an xbox pad that says 'wireless controller'")
	eq(InputSetup.style_for_name("PS5 Controller"), "playstation", "ps5")
	eq(InputSetup.style_for_name("Sony DualSense Wireless Controller"), "playstation", "dualsense")
	eq(InputSetup.style_for_name("PS4 Controller"), "playstation", "ps4")
	eq(InputSetup.style_for_name("Wireless Controller"), "playstation", "a sony pad's bare name")
	eq(InputSetup.style_for_name("Nintendo Switch Pro Controller"), "nintendo", "switch pro")
	eq(InputSetup.style_for_name("Some Unknown Gamepad"), "xbox", "unknown pads get xbox names")
	InputSetup.style_override = "playstation"
	eq(InputSetup.pad_style(), "playstation", "the setting wins over detection")
	InputSetup.style_override = "nonsense"
	eq(InputSetup.pad_style(), "xbox", "a bad setting is ignored")


func test_prompt_follows_the_device_in_use() -> void:
	InputSetup.style_override = "playstation"
	InputSetup.pad_active = false
	eq(InputSetup.prompt_label("jump"), "Space", "keyboard player sees the key")
	InputSetup.pad_active = true
	eq(InputSetup.prompt_label("jump"), "Cross", "pad player sees the button")
	eq(InputSetup.prompt_label("reroll"), "Triangle", "pad player sees the reroll button")


func test_input_provider_swallows_presses_briefly() -> void:
	InputProvider.suppress(0.05)
	check(InputProvider._quiet(), "quiet right after a panel closes")
	OS.delay_msec(80)
	check(not InputProvider._quiet(), "and listening again shortly after")


func test_controller_settings_roundtrip() -> void:
	var s: GameSettings = GameSettings.new()
	s.pad_sensitivity = 4.5
	s.pad_deadzone = 0.3
	s.pad_layout = "bumper jumper"
	s.pad_swap_sticks = true
	s.pad_style = "playstation"
	s.aim_assist = AimAssist.STRONG
	s.vibration = false
	s.save()
	var l: GameSettings = GameSettings.load_settings()
	near(l.pad_sensitivity, 4.5, "stick speed")
	near(l.pad_deadzone, 0.3, "dead zone")
	eq(l.pad_layout, "bumper jumper", "layout")
	eq(l.pad_swap_sticks, true, "swap sticks")
	eq(l.pad_style, "playstation", "button names")
	eq(l.aim_assist, AimAssist.STRONG, "aim assist")
	eq(l.vibration, false, "vibration")
	l.apply()
	eq(InputSetup.pad_layout, "bumper jumper", "applying settings changes the layout")
	eq(InputSetup.style_override, "playstation", "and the button names")
	eq(InputSetup.vibration, false, "and vibration")
	InputSetup.vibration = true

	# a hand-edited file with nonsense in it still loads
	var config: ConfigFile = ConfigFile.new()
	config.set_value("pad", "sensitivity", 900.0)
	config.set_value("pad", "deadzone", "wide")
	config.set_value("pad", "layout", "upside down")
	config.set_value("pad", "style", 7)
	config.set_value("pad", "aim_assist", 12)
	config.save(GameSettings.save_path)
	var bad: GameSettings = GameSettings.load_settings()
	near(bad.pad_sensitivity, 7.0, "speed is clamped")
	near(bad.pad_deadzone, 0.2, "a bad dead zone falls back")
	eq(bad.pad_layout, InputSetup.DEFAULT_LAYOUT, "a bad layout falls back")
	eq(bad.pad_style, "", "a bad style falls back to auto")
	eq(bad.aim_assist, AimAssist.STRONG, "aim assist is clamped")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.save_path))


func test_controls_card_has_text_for_every_row() -> void:
	for style: String in InputSetup.PAD_STYLES:
		for row: Array in ControlsPanel.ROWS:
			var keys: PackedStringArray = ControlsPanel.keyboard_text(row)
			var pad: PackedStringArray = ControlsPanel.pad_text(row, style)
			check(not keys.is_empty() and not keys[0].is_empty(), "%s has a key" % row[0])
			check(not pad.is_empty() and not pad[0].is_empty(), "%s has a pad input (%s)" % [row[0], style])
			check(not pad.has("?"), "%s: no unnamed pad input (%s)" % [row[0], style])
	var jump: Array = ControlsPanel.ROWS[3]
	eq(ControlsPanel.keyboard_text(jump), PackedStringArray(["Space"]), "jump key")
	eq(ControlsPanel.pad_text(jump, "playstation"), PackedStringArray(["Cross"]), "jump on a playstation pad")
	var slide: Array = ControlsPanel.ROWS[5]
	eq(ControlsPanel.keyboard_text(slide).size(), 2, "slide shows both of its keys")
	eq(ControlsPanel.pad_text(slide, "xbox"), PackedStringArray(["RS", "LB"]), "slide on an xbox pad")
	var special: Array = ControlsPanel.ROWS[6]
	eq(ControlsPanel.keyboard_text(special), PackedStringArray(["Q", "RMB"]), "the special shows its key and the right mouse button")
	eq(ControlsPanel.pad_text(special, "playstation"), PackedStringArray(["L2"]), "the special on a playstation pad")
	# a rebound key shows as it really is
	var s: GameSettings = GameSettings.new()
	s.set_key_for_action("jump", KEY_F)
	eq(ControlsPanel.keyboard_text(jump), PackedStringArray(["F"]), "the card shows a rebound key")
	s.reset_key_for_action("jump")
	eq(ControlsPanel.keyboard_text(jump), PackedStringArray(["Space"]), "and the default again after a reset")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameSettings.save_path))


# --- aim assist -------------------------------------------------------------------

const EYE: Vector3 = Vector3(0, 1.6, 0)


func _target(at: Vector3, radius: float = 0.5) -> Dictionary:
	return {"point": at, "radius": radius}


func test_aim_angles() -> void:
	var f: Vector3 = AimAssist.forward(0.0, 0.0)
	near(f.z, -1.0, "no yaw, no pitch looks down -z")
	near(AimAssist.forward(PI * 0.5, 0.0).x, -1.0, "a quarter turn of yaw looks down -x", 0.001)
	check(AimAssist.forward(0.0, 0.5).y > 0.0, "positive pitch looks up")
	for point: Vector3 in [Vector3(3, 2, -8), Vector3(-5, 0.5, -2), Vector3(4, 6, 7), Vector3(0, 1.6, -20)]:
		var a: Vector2 = AimAssist.angles_to(EYE, point)
		var dir: Vector3 = (point - EYE).normalized()
		check(AimAssist.forward(a.x, a.y).distance_to(dir) < 0.001, "angles_to aims at %s" % str(point))


func test_aim_picks_the_enemy_nearest_the_crosshair() -> void:
	var targets: Array = [
		_target(Vector3(2.0, 1.6, -20.0)),
		_target(Vector3(-0.5, 1.6, -20.0)),
		_target(Vector3(30.0, 1.6, -10.0)),
	]
	eq(AimAssist.pick(EYE, 0.0, 0.0, targets, AimAssist.LIGHT), 1, "the one almost under the crosshair")
	eq(AimAssist.pick(EYE, 0.0, 0.0, targets, AimAssist.LIGHT, [1]), 0, "skipping it, the next nearest")
	eq(AimAssist.pick(EYE, 0.0, 0.0, targets, AimAssist.OFF), -1, "off picks nobody")
	eq(AimAssist.pick(EYE, PI, 0.0, targets, AimAssist.STRONG), -1, "facing away picks nobody")
	eq(AimAssist.pick(EYE, 0.0, 0.0, [], AimAssist.STRONG), -1, "nobody there")
	var far: Array = [_target(Vector3(0.0, 1.6, -200.0))]
	eq(AimAssist.pick(EYE, 0.0, 0.0, far, AimAssist.STRONG), -1, "too far away to help")
	# off to the side: outside the light cone, inside the strong one
	var wide: Array = [_target(Vector3(4.5, 1.6, -20.0))]
	eq(AimAssist.pick(EYE, 0.0, 0.0, wide, AimAssist.LIGHT), -1, "light leaves a wide miss alone")
	eq(AimAssist.pick(EYE, 0.0, 0.0, wide, AimAssist.STRONG), 0, "strong reaches for it")


func test_aim_pull_goes_toward_the_target_and_never_past_it() -> void:
	for level: int in [AimAssist.LIGHT, AimAssist.STRONG]:
		for point: Vector3 in [Vector3(1.5, 1.6, -15.0), Vector3(-1.5, 3.0, -15.0), Vector3(0.8, 0.4, -9.0)]:
			var want: Vector2 = AimAssist.angles_to(EYE, point)
			var out: Dictionary = AimAssist.steer(EYE, 0.0, 0.0, _target(point), level, 1.0 / 60.0, true)
			check(signf(out.yaw) == signf(want.x), "yaw turns toward the target (level %d)" % level)
			check(signf(out.pitch) == signf(want.y), "pitch turns toward the target (level %d)" % level)
			check(absf(out.yaw) <= absf(want.x) + 0.000001, "yaw does not overshoot")
			check(absf(out.pitch) <= absf(want.y) + 0.000001, "pitch does not overshoot")
			# even one enormous frame cannot swing past it
			var big: Dictionary = AimAssist.steer(EYE, 0.0, 0.0, _target(point), level, 5.0, true)
			check(absf(big.yaw) <= absf(want.x) + 0.000001, "a long frame does not overshoot")


func test_aim_light_waits_for_the_player_and_strong_does_not() -> void:
	var t: Dictionary = _target(Vector3(1.0, 1.6, -15.0))
	var idle_light: Dictionary = AimAssist.steer(EYE, 0.0, 0.0, t, AimAssist.LIGHT, 0.016, false)
	near(idle_light.yaw, 0.0, "light does not move a view the player has let go of")
	var busy_light: Dictionary = AimAssist.steer(EYE, 0.0, 0.0, t, AimAssist.LIGHT, 0.016, true)
	check(absf(busy_light.yaw) > 0.0, "light pulls while the player is engaged")
	var idle_strong: Dictionary = AimAssist.steer(EYE, 0.0, 0.0, t, AimAssist.STRONG, 0.016, false)
	check(absf(idle_strong.yaw) > absf(busy_light.yaw), "strong pulls on its own, and harder")
	var off: Dictionary = AimAssist.steer(EYE, 0.0, 0.0, t, AimAssist.OFF, 0.016, true)
	near(off.yaw, 0.0, "off does nothing")
	near(off.slow, 1.0, "off does not slow the stick")


func test_aim_friction_only_on_target() -> void:
	var on: Dictionary = AimAssist.steer(EYE, 0.0, 0.0, _target(Vector3(0.0, 1.6, -10.0)), AimAssist.LIGHT, 0.016, true)
	near(on.slow, float(AimAssist.LEVELS[AimAssist.LIGHT].slow), "full friction with the crosshair on the body")
	var off: Dictionary = AimAssist.steer(EYE, 0.0, 0.0, _target(Vector3(3.0, 1.6, -10.0)), AimAssist.LIGHT, 0.016, true)
	near(off.slow, 1.0, "no friction well off the body")


func test_aim_strong_keeps_up_with_a_moving_target() -> void:
	# an enemy 12 m out running sideways at 7 m/s: about 0.6 rad a second
	var start: Vector3 = Vector3(-2.0, 1.6, -12.0)
	var velocity: Vector3 = Vector3(7.0, 0.0, 0.0)
	var a: Vector2 = AimAssist.angles_to(EYE, start)
	var yaw: float = a.x
	var pitch: float = a.y
	var dt: float = 1.0 / 60.0
	var worst: float = 0.0
	for i: int in 90:
		var point: Vector3 = start + velocity * dt * float(i)
		var out: Dictionary = AimAssist.steer(EYE, yaw, pitch, {"point": point, "radius": 0.5, "velocity": velocity}, AimAssist.STRONG, dt, false)
		yaw += out.yaw
		pitch += out.pitch
		var next: Vector3 = start + velocity * dt * float(i + 1)
		worst = maxf(worst, AimAssist.forward(yaw, pitch).angle_to(next - EYE))
	var body: float = atan(0.5 / 12.0)
	check(worst < body * 0.5, "strong stays on a running enemy's body (worst %.4f rad, body %.4f)" % [worst, body])
	# without the velocity it trails behind: that is what the tracking is for
	yaw = a.x
	pitch = a.y
	var lag: float = 0.0
	for i: int in 90:
		var point: Vector3 = start + velocity * dt * float(i)
		var out: Dictionary = AimAssist.steer(EYE, yaw, pitch, {"point": point, "radius": 0.5}, AimAssist.STRONG, dt, false)
		yaw += out.yaw
		pitch += out.pitch
		lag = AimAssist.forward(yaw, pitch).angle_to(start + velocity * dt * float(i + 1) - EYE)
	check(lag > worst, "and the tracking is what keeps it there (%.4f without, %.4f with)" % [lag, worst])


func test_aim_light_follows_half_and_only_when_engaged() -> void:
	var t: Dictionary = {"point": Vector3(0.0, 1.6, -12.0), "radius": 0.5, "velocity": Vector3(7.0, 0.0, 0.0)}
	var idle: Dictionary = AimAssist.steer(EYE, 0.0, 0.0, t, AimAssist.LIGHT, 0.016, false)
	near(idle.yaw, 0.0, "light does not track a view the player has let go of")
	var busy: Dictionary = AimAssist.steer(EYE, 0.0, 0.0, t, AimAssist.LIGHT, 0.016, true)
	var strong: Dictionary = AimAssist.steer(EYE, 0.0, 0.0, t, AimAssist.STRONG, 0.016, true)
	check(busy.yaw < 0.0, "light turns with the enemy (it runs to the right)")
	check(absf(busy.yaw) < absf(strong.yaw), "less than strong does")


func test_aim_strong_settles_on_the_target() -> void:
	var point: Vector3 = Vector3(3.0, 2.5, -14.0)
	var yaw: float = 0.0
	var pitch: float = 0.0
	for i: int in 60:
		var out: Dictionary = AimAssist.steer(EYE, yaw, pitch, _target(point), AimAssist.STRONG, 1.0 / 60.0, false)
		yaw += out.yaw
		pitch += out.pitch
	var miss: float = AimAssist.forward(yaw, pitch).angle_to(point - EYE)
	check(miss < 0.01, "after a second the view is on the target (off by %.4f rad)" % miss)


func test_display_and_convenience_settings_round_trip() -> void:
	var s: GameSettings = GameSettings.new()
	s.window_mode = 1
	s.fps_cap = 144
	s.render_scale = 0.75
	s.show_fps = true
	s.crosshair_style = 2
	s.crosshair_size = 1.5
	s.crosshair_color = 3
	s.toggle_slide = true
	s.auto_continue = true
	s.pause_unfocused = false
	s.mute_unfocused = true
	s.save()
	var b: GameSettings = GameSettings.load_settings()
	eq(b.window_mode, 1, "borderless")
	check(b.fullscreen, "borderless counts as fullscreen for older code")
	eq(b.fps_cap, 144, "frame cap")
	near(b.render_scale, 0.75, "render scale")
	check(b.show_fps and b.toggle_slide and b.auto_continue and b.mute_unfocused, "the switches")
	check(not b.pause_unfocused, "pause on focus loss off")
	eq(b.crosshair_style, 2, "crosshair style")
	near(b.crosshair_size, 1.5, "crosshair size")
	eq(b.crosshair_color, 3, "crosshair colour")
	# a hand-edited file with nonsense in it
	var cfg: ConfigFile = ConfigFile.new()
	cfg.load(GameSettings.save_path)
	cfg.set_value("display", "fps_cap", 77)
	cfg.set_value("display", "render_scale", 9.0)
	cfg.set_value("feel", "crosshair_style", 99)
	cfg.set_value("display", "window_mode", -4)
	cfg.save(GameSettings.save_path)
	var odd: GameSettings = GameSettings.load_settings()
	eq(odd.fps_cap, 0, "a cap that is not on the list means no cap")
	near(odd.render_scale, 1.0, "render scale is clamped")
	eq(odd.crosshair_style, GameSettings.CROSSHAIR_STYLES.size() - 1, "style is clamped")
	eq(odd.window_mode, 0, "window mode is clamped")
	GameSettings.new().save()
