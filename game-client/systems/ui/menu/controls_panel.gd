class_name ControlsPanel
extends Control

# the controls card: every action, with the key that does it and the
# controller button that does it, side by side. read from the live input map,
# so a rebound key or a changed pad layout shows here as it really is.
#
# opened from the title screen and from the pause menu.

signal closed

## each row: what it does, the action it reads (or ""), fixed keyboard text
## (used when there is no action), fixed controller text
const ROWS: Array = [
	["move", "", "", "stick:move"],
	["look", "", "mouse", "stick:look"],
	["fire", "shoot", "", ""],
	["jump", "jump", "", ""],
	["dash: a burst of speed that passes through enemies and cannot be hit", "dash", "", ""],
	["slide while running, slam while in the air", "slide", "", ""],
	["weapon special: each weapon has its own move, on a cooldown", "ability", "", ""],
	["weapon 1, 2, 3", "", "", ""],
	["next / previous weapon", "", "", ""],
	["pick a card", "", "1  2  3  or click", "pick"],
	["deal the upgrade cards again", "reroll", "", ""],
	["continue to the next room", "jump", "", ""],
	["leave the altar, go back", "", "Escape", "back"],
	["online: who is here, and how they are doing", "scoreboard", "", ""],
	["hide the hud", "", "F2", "none"],
	["pause", "pause", "", ""],
]
const TIPS: Array[String] = [
	"red circles and lanes on the floor are attacks about to land. get out of them.",
	"rings that travel along the floor can be jumped.",
	"hits to the head or a boss's glowing core do extra damage.",
	"dash has charges. kills in quick succession build a combo that makes you faster.",
]
const STYLE_NAMES: Dictionary = {"": "auto", "xbox": "xbox", "playstation": "playstation", "nintendo": "nintendo"}

## how dark to make the screen behind the card (the pause menu already dims it)
var dim: float = 0.5

var _settings: GameSettings
var _grid: GridContainer
var _pad_heading: Label
var _style_button: Button
var _layout_button: Button
var _note: Label
var _back: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputSetup.ensure()

	if dim > 0.0:
		add_child(UiKit.backdrop(dim))
	var centre: CenterContainer = CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centre)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(1080, 0)
	centre.add_child(panel)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)

	var title: Label = UiKit.label("controls", 34, UiKit.ACCENT, true)
	title.add_theme_font_override("font", UiKit.font_title())
	col.add_child(title)

	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.add_theme_constant_override("h_separation", 26)
	_grid.add_theme_constant_override("v_separation", 7)
	col.add_child(_grid)

	col.add_child(HSeparator.new())
	for tip: String in TIPS:
		var t: Label = UiKit.label(tip, 15, UiKit.TEXT_DIM)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(t)
	col.add_child(HSeparator.new())

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	col.add_child(row)
	_back = UiKit.button("back", 18, Vector2(160, 44))
	_back.pressed.connect(_close)
	row.add_child(_back)
	_style_button = UiKit.button("", 16, Vector2(300, 44))
	_style_button.pressed.connect(_cycle_style)
	row.add_child(_style_button)
	_layout_button = UiKit.button("", 16, Vector2(300, 44))
	_layout_button.pressed.connect(_cycle_layout)
	row.add_child(_layout_button)

	_note = UiKit.label("", 14, UiKit.TEXT_DIM)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_note)


func open() -> void:
	_settings = GameSettings.load_settings()
	visible = true
	_rebuild()
	_back.grab_focus.call_deferred()


func _close() -> void:
	visible = false
	closed.emit()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		_close()


func _cycle_style() -> void:
	var order: Array = STYLE_NAMES.keys()
	_settings.pad_style = order[(order.find(_settings.pad_style) + 1) % order.size()]
	_commit()


func _cycle_layout() -> void:
	var order: Array[String] = InputSetup.LAYOUT_ORDER
	_settings.pad_layout = order[(order.find(_settings.pad_layout) + 1) % order.size()]
	_commit()


func _commit() -> void:
	_settings.save()
	_settings.apply()
	Game.sfx(&"ui_select", -8.0)
	_rebuild()


func _rebuild() -> void:
	for child: Node in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()

	var style: String = InputSetup.pad_style()
	_head_cell("")
	_head_cell("keyboard and mouse")
	_pad_heading = _head_cell(tr("%s controller") % style)

	for row: Array in ROWS:
		var what: Label = UiKit.label(String(row[0]), 16, UiKit.TEXT_DIM)
		what.custom_minimum_size = Vector2(440, 0)
		what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_grid.add_child(what)
		_grid.add_child(_caps(keyboard_text(row)))
		_grid.add_child(_caps(pad_text(row, style)))

	_style_button.text = tr("button names:  %s") % tr(STYLE_NAMES.get(_settings.pad_style, "auto"))
	_layout_button.text = tr("pad layout:  %s") % tr(InputSetup.pad_layout)
	var pads: Array[int] = Input.get_connected_joypads()
	var seen: String = tr("no controller is connected; showing %s names.") % style
	if not pads.is_empty():
		seen = tr("connected: %s.") % Input.get_joy_name(pads[0])
	_note.text = "%s %s" % [seen, tr("keys can be changed under settings, along with stick speed, aim assist and vibration.")]


## the keys for one row, as a list of caps.
static func keyboard_text(row: Array) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var action: String = row[1]
	match String(row[0]):
		"move":
			for a: String in ["move_forward", "move_left", "move_backward", "move_right"]:
				out.append(InputSetup.key_label(a))
			return out
		"weapon 1, 2, 3":
			for a: String in ["weapon_1", "weapon_2", "weapon_3"]:
				out.append(InputSetup.key_label(a))
			return out
		"next / previous weapon":
			out.append("wheel down")
			out.append("wheel up")
			return out
	if action.is_empty():
		out.append(String(row[2]))
		return out
	# every key on the action, not only the first (slide has two)
	for ev: InputEvent in InputMap.action_get_events(action):
		var label: String = InputSetup.event_name(ev)
		if not label.is_empty():
			out.append(label)
	if out.is_empty():
		out.append("unbound")
	return out


## the controller inputs for one row, as a list of caps.
static func pad_text(row: Array, style: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	match String(row[0]):
		"weapon 1, 2, 3":
			for a: String in ["weapon_1", "weapon_2", "weapon_3"]:
				out.append(InputSetup.pad_label(a, style))
			return out
		"next / previous weapon":
			out.append(InputSetup.pad_label("weapon_next", style))
			out.append(InputSetup.pad_label("weapon_prev", style))
			return out
	match String(row[3]):
		"stick:move":
			out.append(InputSetup.pad_label("move_left", style))
		"stick:look":
			out.append(InputSetup.pad_label("look_left", style))
		"pick":
			out.append("D-pad")
			out.append(InputSetup.code_label(JOY_BUTTON_A, style))
		"back":
			out.append(InputSetup.code_label(JOY_BUTTON_B, style))
		"none":
			out.append("-")
		_:
			out = InputSetup.pad_labels(String(row[1]), style)
			if out.is_empty():
				out.append("-")
	return out


func _head_cell(text: String) -> Label:
	var l: Label = UiKit.label(text, 13, UiKit.BONE)
	l.add_theme_font_override("font", UiKit.font_tag())
	_grid.add_child(l)
	return l


func _caps(texts: PackedStringArray) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.custom_minimum_size = Vector2(250, 0)
	for t: String in texts:
		if t == "-":
			row.add_child(UiKit.label("-", 16, UiKit.TEXT_DIM))
		else:
			row.add_child(UiKit.keycap(t))
	return row
