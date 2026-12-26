class_name InputSetup
extends RefCounted

# registers the input actions the game needs on top of the ones stored in
# project.godot, and owns everything about controllers: which button does
# what (the layouts), what each button is called on an xbox, playstation or
# nintendo pad, and whether the player is on a pad right now.
#
# done in code so the action list lives next to the systems that read it,
# and so adding one never means hand-editing serialized InputEvent resources.

const EXTRA_ACTIONS: Dictionary = {
	"slide": [KEY_CTRL, KEY_C],
	"ability": [KEY_Q],
	"interact": [KEY_E],
	"scoreboard": [KEY_TAB],
	"pause": [KEY_ESCAPE],
	"reroll": [KEY_R],
	"screenshot": [KEY_F12],
	"look_left": [],
	"look_right": [],
	"look_up": [],
	"look_down": [],
}

# a pad input is one int: a JoyButton as it is, or AXIS + axis * 2 for the
# positive half of an axis and AXIS + axis * 2 + 1 for the negative half.
const AXIS: int = 100
const LS_RIGHT: int = 100
const LS_LEFT: int = 101
const LS_DOWN: int = 102
const LS_UP: int = 103
const RS_RIGHT: int = 104
const RS_LEFT: int = 105
const RS_DOWN: int = 106
const RS_UP: int = 107
const LT: int = 108
const RT: int = 110

const DEFAULT_LAYOUT: String = "standard"
const LAYOUT_ORDER: Array[String] = ["standard", "bumper jumper"]

## what each button does. the sticks are not part of a layout (see STICKS).
const PAD_LAYOUTS: Dictionary = {
	"standard": {
		"shoot": [RT],
		"ability": [LT],
		"jump": [JOY_BUTTON_A],
		"dash": [JOY_BUTTON_B],
		"slide": [JOY_BUTTON_RIGHT_STICK, JOY_BUTTON_LEFT_SHOULDER],
		"interact": [JOY_BUTTON_X],
		"reroll": [JOY_BUTTON_Y],
		"weapon_1": [JOY_BUTTON_DPAD_LEFT],
		"weapon_2": [JOY_BUTTON_DPAD_UP],
		"weapon_3": [JOY_BUTTON_DPAD_RIGHT],
		"weapon_next": [JOY_BUTTON_RIGHT_SHOULDER],
		"weapon_prev": [JOY_BUTTON_DPAD_DOWN],
		"pause": [JOY_BUTTON_START],
		"scoreboard": [JOY_BUTTON_BACK],
	},
	# jump and dash on the bumpers, so neither thumb leaves a stick
	"bumper jumper": {
		"shoot": [RT],
		"ability": [LT],
		"jump": [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_A],
		"dash": [JOY_BUTTON_RIGHT_SHOULDER],
		"slide": [JOY_BUTTON_RIGHT_STICK, JOY_BUTTON_X],
		"interact": [JOY_BUTTON_LEFT_STICK],
		"reroll": [JOY_BUTTON_Y],
		"weapon_1": [JOY_BUTTON_DPAD_LEFT],
		"weapon_2": [JOY_BUTTON_DPAD_UP],
		"weapon_3": [JOY_BUTTON_DPAD_RIGHT],
		"weapon_next": [JOY_BUTTON_B],
		"weapon_prev": [JOY_BUTTON_DPAD_DOWN],
		"pause": [JOY_BUTTON_START],
		"scoreboard": [JOY_BUTTON_BACK],
	},
}

## left stick moves, right stick looks. "swap sticks" trades them.
const STICKS: Dictionary = {
	"move_left": LS_LEFT, "move_right": LS_RIGHT, "move_forward": LS_UP, "move_backward": LS_DOWN,
	"look_left": RS_LEFT, "look_right": RS_RIGHT, "look_up": RS_UP, "look_down": RS_DOWN,
}

const PAD_STYLES: Array[String] = ["xbox", "playstation", "nintendo"]

## what the same physical button is called on each family of pad. buttons are
## numbered by position (JOY_BUTTON_A is the bottom face button on all three).
const BUTTON_LABELS: Dictionary = {
	"xbox": {
		JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
		JOY_BUTTON_BACK: "View", JOY_BUTTON_START: "Menu",
		JOY_BUTTON_LEFT_STICK: "LS", JOY_BUTTON_RIGHT_STICK: "RS",
		JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
		LT: "LT", RT: "RT",
	},
	"playstation": {
		JOY_BUTTON_A: "Cross", JOY_BUTTON_B: "Circle", JOY_BUTTON_X: "Square", JOY_BUTTON_Y: "Triangle",
		JOY_BUTTON_BACK: "Create", JOY_BUTTON_START: "Options",
		JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
		JOY_BUTTON_LEFT_SHOULDER: "L1", JOY_BUTTON_RIGHT_SHOULDER: "R1",
		LT: "L2", RT: "R2",
	},
	"nintendo": {
		JOY_BUTTON_A: "B", JOY_BUTTON_B: "A", JOY_BUTTON_X: "Y", JOY_BUTTON_Y: "X",
		JOY_BUTTON_BACK: "Minus", JOY_BUTTON_START: "Plus",
		JOY_BUTTON_LEFT_STICK: "LS", JOY_BUTTON_RIGHT_STICK: "RS",
		JOY_BUTTON_LEFT_SHOULDER: "L", JOY_BUTTON_RIGHT_SHOULDER: "R",
		LT: "ZL", RT: "ZR",
	},
}

## the same on every pad
const SHARED_LABELS: Dictionary = {
	JOY_BUTTON_DPAD_UP: "D-pad up", JOY_BUTTON_DPAD_DOWN: "D-pad down",
	JOY_BUTTON_DPAD_LEFT: "D-pad left", JOY_BUTTON_DPAD_RIGHT: "D-pad right",
	LS_LEFT: "left stick", LS_RIGHT: "left stick", LS_UP: "left stick", LS_DOWN: "left stick",
	RS_LEFT: "right stick", RS_RIGHT: "right stick", RS_UP: "right stick", RS_DOWN: "right stick",
}

## the player's last input came from a controller: prompts name pad buttons,
## and aim assist and vibration are allowed to act
static var pad_active: bool = false
## the controller that input came from
static var pad_device: int = 0
static var pad_layout: String = DEFAULT_LAYOUT
static var swap_sticks: bool = false
## "" follows the connected pad; otherwise one of PAD_STYLES
static var style_override: String = ""
static var vibration: bool = true

static var _done: bool = false


static func ensure() -> void:
	if _done:
		return
	_done = true

	for action: String in EXTRA_ACTIONS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action, 0.5)
		for code: int in EXTRA_ACTIONS[action]:
			var ev: InputEventKey = InputEventKey.new()
			ev.physical_keycode = code as Key
			InputMap.action_add_event(action, ev)

	# the weapon special: Q (rebindable) and the right mouse button
	_add_mouse_event("ability", MOUSE_BUTTON_RIGHT)
	_add_mouse_action("weapon_next", MOUSE_BUTTON_WHEEL_DOWN)
	_add_mouse_action("weapon_prev", MOUSE_BUTTON_WHEEL_UP)

	# the engine's menu actions know the d-pad and the left stick, but come
	# with no "yes" and no "back" button on a pad. without these a controller
	# can move around a menu and never press anything in it.
	_add_menu_button("ui_accept", JOY_BUTTON_A)
	_add_menu_button("ui_cancel", JOY_BUTTON_B)

	apply_pad(DEFAULT_LAYOUT, false, 0.2)
	_install_watch()


static func _add_mouse_action(action: String, button: MouseButton) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action, 0.5)
	var ev: InputEventMouseButton = InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


## adds a mouse button to an action that may already have keys.
static func _add_mouse_event(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.5)
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == button:
			return
	var ev: InputEventMouseButton = InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


## what a mouse button is called on screen.
static func mouse_label(button: MouseButton) -> String:
	match button:
		MOUSE_BUTTON_LEFT: return Words.of("LMB")
		MOUSE_BUTTON_RIGHT: return Words.of("RMB")
		MOUSE_BUTTON_MIDDLE: return Words.of("MMB")
		MOUSE_BUTTON_WHEEL_UP: return Words.of("wheel up")
		MOUSE_BUTTON_WHEEL_DOWN: return Words.of("wheel down")
	return Words.of("mouse %d") % button


## what is printed on a key. bindings are places on the keyboard, and the key
## left of S reads Q in france.
static func key_name(physical: Key) -> String:
	var key: Key = physical
	if DisplayServer.get_name() != "headless":
		key = DisplayServer.keyboard_get_label_from_physical(physical)
	return Words.of(OS.get_keycode_string(key if key != KEY_NONE else physical))


## what a key or a mouse button is called on screen. "" for anything else.
static func event_name(event: InputEvent) -> String:
	if event is InputEventKey:
		var key: InputEventKey = event as InputEventKey
		return key_name(key.physical_keycode) if key.physical_keycode != KEY_NONE else Words.of(OS.get_keycode_string(key.keycode))
	if event is InputEventMouseButton:
		return mouse_label((event as InputEventMouseButton).button_index)
	return ""


static func _add_menu_button(action: String, button: JoyButton) -> void:
	if not InputMap.has_action(action):
		return
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventJoypadButton and (ev as InputEventJoypadButton).button_index == button:
			return
	InputMap.action_add_event(action, pad_event(button))


# --- controllers ----------------------------------------------------------------

static func valid_layout(layout: String) -> String:
	return layout if PAD_LAYOUTS.has(layout) else DEFAULT_LAYOUT


## rebinds every controller input. keyboard and mouse bindings are untouched.
static func apply_pad(layout: String, swap: bool, deadzone: float) -> void:
	ensure()
	pad_layout = valid_layout(layout)
	swap_sticks = swap

	var touched: Dictionary = {}
	for name: String in PAD_LAYOUTS:
		for action: String in PAD_LAYOUTS[name]:
			touched[action] = true
	for action: String in STICKS:
		touched[action] = true
	for action: String in touched:
		if not InputMap.has_action(action):
			continue
		for ev: InputEvent in InputMap.action_get_events(action):
			if ev is InputEventJoypadButton or ev is InputEventJoypadMotion:
				InputMap.action_erase_event(action, ev)

	var layout_map: Dictionary = PAD_LAYOUTS[pad_layout]
	for action: String in layout_map:
		if not InputMap.has_action(action):
			continue
		for code: int in layout_map[action]:
			InputMap.action_add_event(action, pad_event(code))
	var dz: float = clampf(deadzone, 0.05, 0.5)
	for action: String in STICKS:
		if not InputMap.has_action(action):
			continue
		InputMap.action_add_event(action, pad_event(stick_code(action)))
		InputMap.action_set_deadzone(action, dz)
	# a trigger counts as pulled a little before half way
	if InputMap.has_action("shoot"):
		InputMap.action_set_deadzone("shoot", 0.35)


## the stick half bound to a move or look action, after "swap sticks".
static func stick_code(action: String) -> int:
	var code: int = STICKS.get(action, -1)
	if code < 0 or not swap_sticks:
		return code
	# the left and right sticks sit four codes apart
	return code + 4 if code < RS_RIGHT else code - 4


static func pad_event(code: int) -> InputEvent:
	if code >= AXIS:
		var motion: InputEventJoypadMotion = InputEventJoypadMotion.new()
		motion.axis = ((code - AXIS) / 2) as JoyAxis
		motion.axis_value = -1.0 if (code - AXIS) % 2 == 1 else 1.0
		motion.device = -1
		return motion
	var button: InputEventJoypadButton = InputEventJoypadButton.new()
	button.button_index = code as JoyButton
	button.device = -1
	return button


## which family a controller belongs to, from the name it reports.
static func style_for_name(joy_name: String) -> String:
	var n: String = joy_name.to_lower()
	for word: String in ["xbox", "x-box", "xinput", "microsoft"]:
		if n.contains(word):
			return "xbox"
	for word: String in ["playstation", "dualsense", "dualshock", "ps5", "ps4", "ps3", "sony", "wireless controller"]:
		if n.contains(word):
			return "playstation"
	for word: String in ["nintendo", "switch", "joy-con", "joycon", "pro controller"]:
		if n.contains(word):
			return "nintendo"
	return "xbox"


## the family whose button names to show.
static func pad_style() -> String:
	if PAD_STYLES.has(style_override):
		return style_override
	var pads: Array[int] = Input.get_connected_joypads()
	if pads.is_empty():
		return "xbox"
	var device: int = pad_device if pads.has(pad_device) else pads[0]
	return style_for_name(Input.get_joy_name(device))


## what a pad input is called ("A", "Cross", "R2", "left stick").
static func code_label(code: int, style: String = "") -> String:
	if SHARED_LABELS.has(code):
		return Words.of(SHARED_LABELS[code])
	var names: Dictionary = BUTTON_LABELS.get(style if PAD_STYLES.has(style) else pad_style(), {})
	return Words.of(names.get(code, "?"))


## every pad input bound to an action in the current layout, as text.
static func pad_labels(action: String, style: String = "") -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if STICKS.has(action):
		out.append(code_label(stick_code(action), style))
		return out
	for code: int in PAD_LAYOUTS[pad_layout].get(action, []):
		out.append(code_label(code, style))
	return out


## the first pad input bound to an action ("?" when it has none).
static func pad_label(action: String, style: String = "") -> String:
	var labels: PackedStringArray = pad_labels(action, style)
	return labels[0] if not labels.is_empty() else "?"


## the first key or mouse button bound to an action.
static func key_label(action: String) -> String:
	if not InputMap.has_action(action):
		return "?"
	for ev: InputEvent in InputMap.action_get_events(action):
		var label: String = event_name(ev)
		if not label.is_empty():
			return label
	return "?"


## what to tell the player to press: the pad's name for it while they are on
## a pad, the key otherwise.
static func prompt_label(action: String) -> String:
	if pad_active:
		var label: String = pad_label(action)
		if label != "?":
			return label
	return key_label(action)


## shakes the controller in use. does nothing for keyboard players.
static func rumble(weak: float, strong: float, seconds: float) -> void:
	if not vibration or not pad_active:
		return
	Input.start_joy_vibration(pad_device, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), seconds)


static func _install_watch() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if not tree or not tree.root or tree.root.has_node("InputWatch"):
		return
	var watch: Watch = Watch.new()
	watch.name = "InputWatch"
	tree.root.add_child.call_deferred(watch)


## sits on the tree root for the life of the game and notes whether the last
## thing the player touched was a controller.
class Watch extends Node:
	func _init() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS

	func _input(event: InputEvent) -> void:
		if event is InputEventJoypadButton:
			if event.pressed:
				InputSetup.pad_active = true
				InputSetup.pad_device = event.device
		elif event is InputEventJoypadMotion:
			if absf((event as InputEventJoypadMotion).axis_value) > 0.5:
				InputSetup.pad_active = true
				InputSetup.pad_device = event.device
		elif event is InputEventKey or event is InputEventMouseButton:
			InputSetup.pad_active = false
		elif event is InputEventMouseMotion:
			if (event as InputEventMouseMotion).relative.length_squared() > 16.0:
				InputSetup.pad_active = false
