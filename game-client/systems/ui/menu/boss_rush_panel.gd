class_name BossRushPanel
extends Control

# sets up a boss rush: which bosses to fight, and how many times round.
# the choice is kept in the profile, so it is there next time.

signal closed
signal preview_requested(model_path: String)

var _profile: PlayerProfile
## the bosses switched on, by id
var _chosen: Dictionary = {}
var _level: int = 1

var _tiles: Dictionary = {}
var _level_buttons: Array[Button] = []
var _level_text: Label
var _summary: Label
var _back: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	visible = false

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 70)
	margin.add_theme_constant_override("margin_top", 60)
	margin.add_theme_constant_override("margin_bottom", 60)
	margin.add_theme_constant_override("margin_right", 70)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)

	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	panel.custom_minimum_size = Vector2(820, 0)
	margin.add_child(panel)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.add_child(col)

	var title: Label = UiKit.label("boss rush", 34, UiKit.ACCENT, true)
	title.add_theme_font_override("font", UiKit.font_title())
	col.add_child(title)
	col.add_child(UiKit.label("choose who you fight. they come in this order, each one harder than the last.", 15, UiKit.TEXT_DIM))

	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	col.add_child(grid)
	for id: StringName in RoomGenerator.RUSH_BOSSES:
		var tile: BossTile = BossTile.new()
		tile.boss_id = id
		tile.pressed.connect(_toggle.bind(id))
		tile.focus_entered.connect(_preview.bind(id))
		tile.mouse_entered.connect(_preview.bind(id))
		grid.add_child(tile)
		_tiles[id] = tile
	var everyone: Button = UiKit.button("everyone", 16, Vector2(398, 74))
	everyone.pressed.connect(func() -> void:
		for id: StringName in RoomGenerator.RUSH_BOSSES:
			_chosen[id] = true
		Game.sfx(&"ui_select", -8.0)
		_changed())
	grid.add_child(everyone)

	col.add_child(HSeparator.new())
	col.add_child(UiKit.label("how many times round", 15, UiKit.TEXT_DIM))
	var levels: HBoxContainer = HBoxContainer.new()
	levels.add_theme_constant_override("separation", 10)
	col.add_child(levels)
	for i: int in RoomGenerator.RUSH_LEVELS:
		var b: Button = UiKit.button("", 17, Vector2(0, 44))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var level: int = i + 1
		b.pressed.connect(func() -> void:
			_level = level
			Game.sfx(&"ui_select", -8.0)
			_changed())
		levels.add_child(b)
		_level_buttons.append(b)
	_level_text = UiKit.label("", 15, UiKit.TEXT)
	_level_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_level_text.custom_minimum_size = Vector2(0, 66)
	col.add_child(_level_text)

	col.add_child(HSeparator.new())
	_summary = UiKit.label("", 17, UiKit.GOLD, true)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_summary)

	_back = UiKit.button("done", 18, Vector2(180, 44))
	_back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_back.pressed.connect(_close)
	col.add_child(_back)


func open(profile: PlayerProfile) -> void:
	_profile = profile
	_chosen.clear()
	for id: StringName in RoomGenerator.rush_lineup(profile.rush_lineup):
		_chosen[id] = true
	_level = RoomGenerator.rush_level(profile.rush_level)
	visible = true
	_refresh()
	_back.grab_focus.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	visible = false
	closed.emit()


## the chosen bosses in the order they will be fought.
func lineup() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in RoomGenerator.RUSH_BOSSES:
		if _chosen.has(id):
			out.append(id)
	return out


func _toggle(id: StringName) -> void:
	if _chosen.has(id):
		# someone has to be there
		if _chosen.size() <= 1:
			Game.sfx(&"ui_deny", -8.0)
			return
		_chosen.erase(id)
	else:
		_chosen[id] = true
	Game.sfx(&"ui_select", -8.0)
	_changed()


func _changed() -> void:
	var picked: Array[StringName] = lineup()
	_profile.rush_lineup = PackedStringArray()
	# everyone is stored as nothing, so a boss added later joins by default
	if picked.size() < RoomGenerator.RUSH_BOSSES.size():
		for id: StringName in picked:
			_profile.rush_lineup.append(String(id))
	_profile.rush_level = _level
	_profile.save()
	_refresh()


func _refresh() -> void:
	var order: int = 0
	for id: StringName in RoomGenerator.RUSH_BOSSES:
		var tile: BossTile = _tiles[id]
		tile.chosen = _chosen.has(id)
		tile.order = 0
		if tile.chosen:
			order += 1
			tile.order = order
		tile.queue_redraw()
	for i: int in _level_buttons.size():
		var b: Button = _level_buttons[i]
		b.text = "%d  ·  %s" % [i + 1, tr(RoomGenerator.RUSH_LEVEL_NAMES[i])]
		if i + 1 == _level:
			b.add_theme_stylebox_override("normal", UiKit.box(UiKit.CARD.lerp(UiKit.ACCENT, 0.18), UiKit.ACCENT, 2))
			b.add_theme_color_override("font_color", UiKit.ACCENT)
		else:
			b.remove_theme_stylebox_override("normal")
			b.remove_theme_color_override("font_color")
	var lines: PackedStringArray = PackedStringArray()
	for i: int in _level:
		lines.append(tr(RoomGenerator.RUSH_LEVEL_TEXT[i]))
	_level_text.text = "\n".join(lines)
	_summary.text = summary_text(_chosen.size(), _level)


## one line saying what a rush of this shape is.
static func summary_text(bosses: int, level: int) -> String:
	var parts: PackedStringArray = [Words.count("%d boss", "%d bosses", bosses),
		Words.of(RoomGenerator.RUSH_LEVEL_NAMES[clampi(level, 1, RoomGenerator.RUSH_LEVELS) - 1]),
		Words.count("%d fight", "%d fights", RoomGenerator.rush_fights(bosses, level))]
	if bosses < RoomGenerator.RUSH_BOSSES.size():
		parts.append(Words.of("a short lineup does not count as a boss rush win"))
	return "  ·  ".join(parts)


func _preview(id: StringName) -> void:
	preview_requested.emit("res://assets/models/grafted-brood-%s.glb" % BossDefs.DEFS[id].model)


## one boss: switched on or off. drawn here so it can show its place in the
## order and go dark when it is left out.
class BossTile extends BaseButton:
	var boss_id: StringName = &""
	var chosen: bool = true
	var order: int = 0

	func _init() -> void:
		custom_minimum_size = Vector2(398, 74)
		focus_mode = Control.FOCUS_ALL
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _process(_delta: float) -> void:
		if is_visible_in_tree():
			queue_redraw()

	func _draw() -> void:
		var lit: bool = is_hovered() or has_focus()
		var tint: Color = UiKit.ACCENT if chosen else UiKit.TEXT_DIM
		var cut: float = 14.0
		var w: float = size.x
		var h: float = size.y
		var shape: PackedVector2Array = PackedVector2Array([
			Vector2(cut, 0), Vector2(w, 0), Vector2(w, h - cut), Vector2(w - cut, h), Vector2(0, h), Vector2(0, cut), Vector2(cut, 0)])
		var fill: Color = UiKit.CARD.lerp(tint, 0.16 if chosen else 0.03)
		fill.a = 0.96
		draw_colored_polygon(shape.slice(0, 6), fill)
		draw_polyline(shape, Color(tint.r, tint.g, tint.b, 1.0 if lit else (0.75 if chosen else 0.35)), 2.4 if lit else 1.4, true)

		# its place in the order, or a dash when it is sitting this one out
		var mark: String = str(order) if chosen else "-"
		var font: Font = UiKit.font_title()
		var mw: float = font.get_string_size(mark, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
		draw_string(font, Vector2(34.0 - mw * 0.5, h * 0.5 + 11.0), mark, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, tint)
		draw_line(Vector2(66, 12), Vector2(66, h - 12), Color(tint.r, tint.g, tint.b, 0.35), 1.2)

		var name_color: Color = UiKit.TEXT if chosen else UiKit.TEXT_DIM
		draw_string(font, Vector2(82, 31), BossDefs.display_name(boss_id), HORIZONTAL_ALIGNMENT_LEFT, w - 96.0, 21, name_color)
		var dim: Color = Color(UiKit.TEXT_DIM.r, UiKit.TEXT_DIM.g, UiKit.TEXT_DIM.b, 1.0 if chosen else 0.6)
		draw_string(UiKit.font(), Vector2(82, 55), BossDefs.intro(boss_id), HORIZONTAL_ALIGNMENT_LEFT, w - 96.0, 14, dim)
