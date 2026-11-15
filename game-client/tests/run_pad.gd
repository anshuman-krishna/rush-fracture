extends SceneTree

# plays the first room of a run with a simulated controller.
#
#   godot --headless --fixed-fps 60 --path game-client -s res://tests/run_pad.gd [-- --style=playstation]
#
# no real pad is needed: the script feeds the engine the same joypad events a
# controller would, then checks that the game did what a player would expect
# (moved, turned, jumped, dashed, paused, picked a card, went on to the next
# room), and that aim assist turns the view toward an enemy.
#
# exits 0 when every check passes, 1 otherwise. point APPDATA at a scratch
# directory when running this so it never touches a real save file.

var _driver: Node


func _initialize() -> void:
	var style: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--style="):
			style = arg.substr(8)

	var modes: GameModeManager = GameModeManager.new()
	modes.name = "GameModeManager"
	modes.run_mode = RunData.MODE_SPRINT
	modes.custom_seed = 4242
	root.add_child(modes)

	var settings: GameSettings = GameSettings.load_settings()
	settings.pad_style = style if InputSetup.PAD_STYLES.has(style) else ""
	settings.pad_layout = InputSetup.DEFAULT_LAYOUT
	settings.pad_swap_sticks = false
	settings.aim_assist = AimAssist.OFF
	settings.save()

	_driver = PadDriver.new()
	_driver.name = "PadDriver"
	_driver.finished.connect(func(passed: bool) -> void:
		Engine.time_scale = 1.0
		paused = false
		quit(0 if passed else 1))
	root.add_child(_driver)
	print("[pad] start style=%s" % (style if not style.is_empty() else "auto"))
	var err: Error = change_scene_to_file("res://scenes/main.tscn")
	if err != OK:
		print("[pad] FAIL: could not load main scene: %s" % error_string(err))
		quit(1)


class PadDriver extends Node:
	signal finished(passed: bool)

	const TIMEOUT_FRAMES: int = 60 * 90

	var _frame: int = 0
	var _step: int = 0
	var _step_frame: int = 0
	var _failures: int = 0
	var _checks: int = 0
	var _done: bool = false
	var _memo: Dictionary = {}
	var _jumped: bool = false
	var _dashed: bool = false
	var _wired: bool = false

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS

	# --- pretend controller ---------------------------------------------------

	func _button(index: JoyButton, pressed: bool) -> void:
		var ev: InputEventJoypadButton = InputEventJoypadButton.new()
		ev.device = 0
		ev.button_index = index
		ev.pressed = pressed
		ev.pressure = 1.0 if pressed else 0.0
		Input.parse_input_event(ev)

	func _axis(axis: JoyAxis, value: float) -> void:
		var ev: InputEventJoypadMotion = InputEventJoypadMotion.new()
		ev.device = 0
		ev.axis = axis
		ev.axis_value = value
		Input.parse_input_event(ev)

	func _release_everything() -> void:
		for axis: JoyAxis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
			_axis(axis, 0.0)
		for b: JoyButton in [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_START]:
			_button(b, false)

	# --- bookkeeping ----------------------------------------------------------

	func _check(ok: bool, what: String) -> void:
		_checks += 1
		if ok:
			print("[pad] ok    %s" % what)
		else:
			_failures += 1
			print("[pad] FAIL  %s" % what)

	func _next() -> void:
		_step += 1
		_step_frame = 0

	func _finish() -> void:
		if _done:
			return
		_done = true
		_release_everything()
		print("[pad] %d checks, %d failed" % [_checks, _failures])
		print("[pad] %s" % ("PASS" if _failures == 0 and _checks > 0 else "FAIL"))
		finished.emit(_failures == 0 and _checks > 0)

	func _nearest_enemy(player: Node3D) -> EnemyBase:
		var best: EnemyBase = null
		var best_d: float = INF
		for node: Node in get_tree().get_nodes_in_group("enemies"):
			var e: EnemyBase = node as EnemyBase
			if not e or e.is_dying or not e.health or not e.health.is_alive():
				continue
			var d: float = player.global_position.distance_to(e.global_position)
			if d < best_d:
				best_d = d
				best = e
		return best

	func _aim_error(player: CharacterBody3D, enemy: EnemyBase) -> float:
		var head: Node3D = player.get_node("Head") as Node3D
		return AimAssist.forward(player.global_rotation.y, head.rotation.x).angle_to(enemy.aim_point() - head.global_position)

	## turns the player to look `offset` radians to the side of an enemy.
	func _face(player: CharacterBody3D, enemy: EnemyBase, offset: float) -> void:
		var head: Node3D = player.get_node("Head") as Node3D
		var want: Vector2 = AimAssist.angles_to(head.global_position, enemy.aim_point())
		player.global_rotation.y = want.x + offset
		head.rotation.x = want.y

	# --- the script -----------------------------------------------------------

	func _physics_process(_delta: float) -> void:
		if _done:
			return
		_frame += 1
		_step_frame += 1
		if _frame > TIMEOUT_FRAMES:
			_check(false, "finished in time (stuck at step %d)" % _step)
			_finish()
			return

		var main: Node = get_tree().root.get_node_or_null("Main")
		var gm: Node = main.get_node_or_null("GameManager") if main else null
		if not gm or not gm.get("player"):
			return
		var player: CharacterBody3D = gm.player
		var head: Node3D = player.get_node("Head") as Node3D
		if not _wired:
			_wired = true
			player.jumped.connect(func() -> void: _jumped = true)
			player.dashed.connect(func() -> void: _dashed = true)
		# this is a test of the controls, not of survival
		if not player.is_dead:
			player.health = player.max_health

		match _step:
			0:  # the first-run card goes away on any pad button
				var overlay: Variant = gm.get("_onboarding")
				if overlay != null and is_instance_valid(overlay) and overlay.get("_active"):
					if _step_frame % 20 == 5:
						_button(JOY_BUTTON_A, true)
					elif _step_frame % 20 == 8:
						_button(JOY_BUTTON_A, false)
					return
				if gm.run_manager.is_active:
					_button(JOY_BUTTON_A, false)
					_check(true, "the run started")
					_next()
			1:  # let the world settle, then note that the game sees a pad
				if _step_frame < 30:
					return
				_axis(JOY_AXIS_LEFT_Y, -1.0)
				_memo["pos"] = player.global_position
				_next()
			2:  # left stick forward walks forward
				if _step_frame < 40:
					return
				var moved: Vector3 = player.global_position - _memo.pos
				var fwd: Vector3 = -player.global_transform.basis.z
				_check(InputSetup.pad_active, "the game noticed a controller is in use")
				_check(moved.dot(fwd) > 1.5, "left stick forward moved the player forward (%.1f m)" % moved.dot(fwd))
				_axis(JOY_AXIS_LEFT_Y, 0.0)
				_memo["yaw"] = player.global_rotation.y
				_memo["pitch"] = head.rotation.x
				_axis(JOY_AXIS_RIGHT_X, 1.0)
				_next()
			3:  # right stick right turns right
				if _step_frame < 20:
					return
				var turned: float = wrapf(player.global_rotation.y - float(_memo.yaw), -PI, PI)
				_check(turned < -0.5, "right stick right turned the view right (%.2f rad)" % turned)
				_axis(JOY_AXIS_RIGHT_X, 0.0)
				_axis(JOY_AXIS_RIGHT_Y, -1.0)
				_next()
			4:  # right stick up looks up
				if _step_frame < 15:
					return
				_check(head.rotation.x > float(_memo.pitch) + 0.2, "right stick up looked up")
				_axis(JOY_AXIS_RIGHT_Y, 0.0)
				head.rotation.x = 0.0
				_next()
			5:  # A jumps
				if _step_frame == 10:
					_jumped = false
					_button(JOY_BUTTON_A, true)
				elif _step_frame == 13:
					_button(JOY_BUTTON_A, false)
				elif _step_frame == 30:
					_check(_jumped, "A jumped")
					_next()
			6:  # B dashes, and does not open the pause menu
				if _step_frame == 40:
					_dashed = false
					_axis(JOY_AXIS_LEFT_Y, -1.0)
					_button(JOY_BUTTON_B, true)
				elif _step_frame == 43:
					_button(JOY_BUTTON_B, false)
				elif _step_frame == 60:
					_axis(JOY_AXIS_LEFT_Y, 0.0)
					_check(_dashed, "B dashed")
					_check(not gm.pause_menu.is_paused(), "B did not open the pause menu")
					_check(not get_tree().paused, "the game is still running")
					_next()
			7:  # the right trigger is the fire button
				if _step_frame == 5:
					_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
				elif _step_frame == 12:
					_check(player.input.is_shoot_held(), "right trigger held fires")
					_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
				elif _step_frame == 18:
					_check(not player.input.is_shoot_held(), "and stops when let go")
					_next()
			8:  # start pauses, the menu has a controls entry, B backs out
				if _step_frame == 5:
					_button(JOY_BUTTON_START, true)
				elif _step_frame == 8:
					_button(JOY_BUTTON_START, false)
				elif _step_frame == 20:
					_check(gm.pause_menu.is_paused(), "start opened the pause menu")
					_check(get_tree().paused, "and paused the game")
					var labels: Array = []
					for b: Node in gm.pause_menu.get("_buttons").get_children():
						labels.append((b as Button).text)
					_check(labels.has("controls"), "the pause menu offers controls (%s)" % ", ".join(labels))
					gm.pause_menu.call("_open_controls")
				elif _step_frame == 30:
					var card: ControlsPanel = gm.pause_menu.get("_controls_panel")
					_check(card != null and card.visible, "the controls card opened over the pause menu")
					_button(JOY_BUTTON_B, true)
				elif _step_frame == 33:
					_button(JOY_BUTTON_B, false)
				elif _step_frame == 40:
					var card2: ControlsPanel = gm.pause_menu.get("_controls_panel")
					_check(card2 != null and not card2.visible, "B closed the controls card")
					_check(gm.pause_menu.is_paused(), "and left the pause menu open")
					_button(JOY_BUTTON_B, true)
				elif _step_frame == 43:
					_button(JOY_BUTTON_B, false)
				elif _step_frame == 55:
					_check(not gm.pause_menu.is_paused(), "B closed the pause menu")
					_check(not get_tree().paused, "and the game went on")
					_dashed = false
				elif _step_frame == 70:
					_check(not _dashed, "the B that closed the menu was not also a dash")
					_next()
			9:  # aim assist off: the view stays where the player left it
				var enemy: EnemyBase = _nearest_enemy(player)
				if not enemy:
					if _step_frame > 60 * 20:
						_check(false, "an enemy turned up to aim at")
						_finish()
					return
				player.aim_assist = AimAssist.OFF
				_face(player, enemy, 0.12)
				_memo["yaw"] = player.global_rotation.y
				_memo["wait"] = 0
				_next()
			10:
				_memo.wait += 1
				if int(_memo.wait) < 30:
					return
				_check(is_equal_approx(player.global_rotation.y, float(_memo.yaw)), "with aim assist off the view is left alone")
				_next()
			11:  # aim assist strong: the view finds the enemy on its own
				var enemy: EnemyBase = _nearest_enemy(player)
				if not enemy:
					return
				player.aim_assist = AimAssist.STRONG
				InputSetup.pad_active = true
				_face(player, enemy, 0.2)
				_memo["enemy"] = enemy
				_memo["before"] = _aim_error(player, enemy)
				_memo["wait"] = 0
				_next()
			12:
				var enemy: EnemyBase = _memo.enemy as EnemyBase
				if not is_instance_valid(enemy) or enemy.is_dying:
					_step = 11
					return
				_memo.wait += 1
				if int(_memo.wait) < 45:
					return
				# the assist may pick another enemy than the one we turned toward (one
				# nearer the crosshair, or this one stepped behind cover): judge it
				# against whichever it is actually helping with
				var held: EnemyBase = player.aim_assist_target
				var same: bool = held == enemy
				if held != null and is_instance_valid(held) and not held.is_dying:
					var after: float = _aim_error(player, held)
					# on the body: within the angle the enemy's width covers from here
					var dist: float = (player.get_node("Head") as Node3D).global_position.distance_to(held.aim_point())
					var body: float = atan(maxf(0.35, held.body_radius) / maxf(dist, 0.1))
					print("[pad] note  aim assist held %s enemy (%s, %.1f m, moving %.1f m/s)" % [
						"the turned-to" if same else "another", held.name, dist, Vector2(held.velocity.x, held.velocity.z).length()])
					_check(after <= body,
						"strong aim assist put the crosshair on the enemy it chose (%.3f -> %.3f rad, body %.3f)" % [_memo.before, after, body])
				else:
					_check(false, "strong aim assist was holding an enemy at the end (target lost)")
				player.aim_assist = AimAssist.OFF
				_next()
			13:  # a keyboard player gets no help, whatever the setting says
				var enemy: EnemyBase = _nearest_enemy(player)
				if not enemy:
					return
				player.aim_assist = AimAssist.STRONG
				InputSetup.pad_active = false
				_face(player, enemy, 0.2)
				_memo["yaw"] = player.global_rotation.y
				_memo["wait"] = 0
				_next()
			14:
				_memo.wait += 1
				if int(_memo.wait) < 30:
					return
				_check(is_equal_approx(player.global_rotation.y, float(_memo.yaw)), "aim assist never acts for keyboard and mouse")
				player.aim_assist = AimAssist.OFF
				InputSetup.pad_active = true
				_next()
			15:  # clear the room, so the reward cards come up
				for node: Node in get_tree().get_nodes_in_group("enemies"):
					var e: EnemyBase = node as EnemyBase
					if e and not e.is_dying and e.health and e.health.is_alive():
						e.health.kill()
				if gm.get("awaiting_upgrade"):
					_memo["wait"] = 0
					_next()
				elif gm.get("awaiting_transition") or gm.get("awaiting_path"):
					# this room paid no upgrade
					_step = 18
					_step_frame = 0
			16:  # the cards: the first is focused, A takes it
				_memo.wait += 1
				var ui: Control = main.get_node_or_null("UI/UpgradeSelection") as Control
				if int(_memo.wait) == 50:
					var focused: Control = ui.get_viewport().gui_get_focus_owner()
					_check(focused is ChoiceCard, "a card has the focus for the pad")
					_memo["upgrades"] = gm.run_manager.data.chosen_upgrades.size()
					_jumped = false
					_button(JOY_BUTTON_A, true)
				elif int(_memo.wait) == 53:
					_button(JOY_BUTTON_A, false)
				elif int(_memo.wait) == 70:
					_check(gm.run_manager.data.chosen_upgrades.size() == int(_memo.upgrades) + 1, "A took the focused card")
					_check(not _jumped, "the A that took the card was not also a jump")
					_next()
			17:  # any further cards (a second reward, a mutation) the same way
				if gm.get("awaiting_upgrade") or gm.get("awaiting_mutation"):
					if _step_frame % 40 == 30:
						_button(JOY_BUTTON_A, true)
					elif _step_frame % 40 == 33:
						_button(JOY_BUTTON_A, false)
					return
				if gm.get("awaiting_transition") or gm.get("awaiting_path"):
					_next()
			18:  # on to the next room with the pad
				if _step_frame == 20:
					_memo["room"] = gm.run_manager.data.current_room_index
					if gm.get("awaiting_transition"):
						var prompt: String = String(gm.hud.get("_prompt"))
						var want: String = InputSetup.pad_label("jump").to_lower()
						_check(prompt.contains(want), "the prompt names the pad button ('%s')" % prompt)
					_button(JOY_BUTTON_A, true)
				elif _step_frame == 23:
					_button(JOY_BUTTON_A, false)
				elif _step_frame > 23 and _step_frame % 40 == 0 and gm.get("awaiting_path"):
					# a path choice: the first card is focused, A takes it
					_button(JOY_BUTTON_A, true)
				elif _step_frame > 23 and _step_frame % 40 == 3:
					_button(JOY_BUTTON_A, false)
				elif gm.run_manager.data.current_room_index > int(_memo.get("room", 999)):
					_check(true, "A went on to the next room")
					_finish()
				elif _step_frame > 60 * 15:
					_check(false, "A went on to the next room")
					_finish()
