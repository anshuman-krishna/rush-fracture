class_name UiKit
extends RefCounted

# the shared look of every menu and panel: fonts, colours, and factories for
# the handful of pieces (panels, cards, buttons, labels) they are all built from.
#
# the palette is the brood's own materials: dark chitin for plates, bone for
# lines and text, the hive's glow as the one accent. nothing is rounded;
# plates have two corners cut off, like something broken from a larger shell.

const BG: Color = Color(0.045, 0.034, 0.05, 0.95)
const PANEL: Color = Color(0.078, 0.06, 0.082, 0.97)
const CARD: Color = Color(0.112, 0.088, 0.115, 0.98)
const CARD_HOVER: Color = Color(0.17, 0.135, 0.17, 1.0)
const LINE: Color = Color(0.5, 0.45, 0.38, 0.8)
const TEXT: Color = Color(0.94, 0.91, 0.84)
const TEXT_DIM: Color = Color(0.64, 0.6, 0.55)
const BONE: Color = Color(0.86, 0.8, 0.68)
const ACCENT: Color = Color(0.62, 1.0, 0.36)
const DANGER: Color = Color(1.0, 0.33, 0.26)
const WARN: Color = Color(1.0, 0.72, 0.2)
const GOOD: Color = Color(0.45, 1.0, 0.5)
const GOLD: Color = Color(1.0, 0.82, 0.42)

const CUT: int = 12

static var _font_title: Font
static var _font_tag: Font
static var _theme: Theme


## the game's own face is Barlow, under the open font license next to it. a letter
## it does not have, in somebody's name, comes from a font of the system.
static func font() -> Font:
	return preload("res://assets/fonts/Barlow-Medium.ttf")


static func font_bold() -> Font:
	return preload("res://assets/fonts/Barlow-Bold.ttf")


## names and headings: the bold face, narrower, with a little air between letters.
static func font_title() -> Font:
	if not _font_title:
		var spaced: FontVariation = FontVariation.new()
		spaced.base_font = preload("res://assets/fonts/BarlowSemiCondensed-Bold.ttf")
		spaced.spacing_glyph = 1
		_font_title = spaced
	return _font_title


## small labels (a rarity, a key hint): widely spaced so they read as tags, not sentences.
static func font_tag() -> Font:
	if not _font_tag:
		var spaced: FontVariation = FontVariation.new()
		spaced.base_font = font_bold()
		spaced.spacing_glyph = 3
		_font_tag = spaced
	return _font_tag


## theme applied at the root of each ui tree so plain controls pick up the look.
static func theme() -> Theme:
	if _theme:
		return _theme
	var t: Theme = Theme.new()
	t.default_font = font()
	t.default_font_size = 18

	t.set_stylebox("normal", "Button", box(CARD, LINE, 1))
	t.set_stylebox("hover", "Button", box(CARD_HOVER, BONE, 2))
	t.set_stylebox("pressed", "Button", box(Color(0.24, 0.2, 0.22), BONE, 2))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), ACCENT, 2))
	t.set_stylebox("disabled", "Button", box(Color(0.07, 0.06, 0.075, 0.8), Color(0.24, 0.22, 0.22, 0.6), 1))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color(0.42, 0.4, 0.4))
	t.set_color("font_color", "Label", TEXT)
	t.set_stylebox("panel", "PanelContainer", box(PANEL, LINE, 1, 22, 26))
	t.set_stylebox("normal", "LineEdit", box(Color(0.045, 0.035, 0.05), LINE, 1, 6, 8))
	t.set_stylebox("focus", "LineEdit", box(Color(0.045, 0.035, 0.05), ACCENT, 2, 6, 8))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_constant("separation", "VBoxContainer", 10)
	t.set_constant("separation", "HBoxContainer", 12)
	_theme = t
	return t


## a plate: flat fill, thin border, the top-left and bottom-right corners cut.
static func box(bg: Color, border: Color = Color(0, 0, 0, 0), border_width: int = 0, cut: int = CUT, margin: int = 12) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(border_width)
	# one segment per corner turns a rounded corner into a straight cut
	s.corner_detail = 1
	s.corner_radius_top_left = cut
	s.corner_radius_bottom_right = cut
	s.corner_radius_top_right = 0
	s.corner_radius_bottom_left = 0
	s.anti_aliasing = true
	s.set_content_margin_all(margin)
	return s


static func label(text: String, size: int = 18, color: Color = TEXT, bold: bool = false) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if bold:
		l.add_theme_font_override("font", font_bold())
	return l


static func button(text: String, size: int = 18, min_size: Vector2 = Vector2(200, 46)) -> Button:
	var b: Button = Button.new()
	b.text = text
	b.custom_minimum_size = min_size
	b.add_theme_font_size_override("font_size", size)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			Game.sfx(&"ui_hover", -18.0))
	return b


## for a button that cannot be undone: the first press asks, the second does
## it. the question is withdrawn after a few seconds.
static func ask_twice(b: Button, act: Callable) -> void:
	var text: String = b.text
	var withdraw: Callable = func() -> void:
		b.remove_meta(&"asked")
		b.text = text
	b.pressed.connect(func() -> void:
		if b.has_meta(&"asked"):
			withdraw.call()
			act.call()
			return
		b.set_meta(&"asked", true)
		b.text = b.tr("%s: sure? press again") % b.tr(text)
		b.get_tree().create_timer(3.0, true, false, true).timeout.connect(func() -> void:
			if is_instance_valid(b):
				withdraw.call()))


## what stands side by side. left to itself the engine moves the focus to whatever is nearest,
## which is as often the row above as the next button, so left and right are told where to go.
static func row(separation: int = 10) -> HBoxContainer:
	var side_by_side: HBoxContainer = HBoxContainer.new()
	side_by_side.add_theme_constant_override("separation", separation)
	side_by_side.sort_children.connect(func() -> void:
		var found: Array[Control] = stops(side_by_side)
		for i: int in found.size():
			found[i].focus_neighbor_left = found[i].get_path_to(found[maxi(0, i - 1)])
			found[i].focus_neighbor_right = found[i].get_path_to(found[mini(i + 1, found.size() - 1)]))
	return side_by_side


## a line of the settings: what it is on the left, room for the control after it.
static func setting_row(list: Container, text: String) -> HBoxContainer:
	var line: HBoxContainer = row(14)
	var l: Label = label(text, 17, TEXT)
	l.custom_minimum_size = Vector2(260, 0)
	line.add_child(l)
	list.add_child(line)
	return line


## somewhere to type. enter begins that if the arrow keys led here, and a controller has no enter.
static func field(hint: String, min_size: Vector2) -> LineEdit:
	var edit: LineEdit = LineEdit.new()
	edit.placeholder_text = hint
	edit.custom_minimum_size = min_size
	edit.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventJoypadButton and event.is_action_pressed("ui_accept"):
			edit.accept_event()
			edit.edit())
	return edit


## a key drawn as a small plate, for "press this" hints.
static func keycap(text: String) -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	p.add_theme_stylebox_override("panel", box(Color(0, 0, 0, 0.45), BONE, 1, 5, 5))
	p.custom_minimum_size = Vector2(30, 30)
	var l: Label = label(text, 15, BONE, true)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	p.add_child(l)
	return p


## what can have the focus under a node, in the order it is read.
static func stops(under: Node) -> Array[Control]:
	var found: Array[Control] = []
	for child: Node in under.get_children():
		if child is Control and not (child as Control).visible:
			continue
		if child is Control and (child as Control).focus_mode == Control.FOCUS_ALL:
			found.append(child as Control)
		found.append_array(stops(child))
	return found


## out of the tree at once, so that nothing finds the old ones among the new.
static func empty(list: Node) -> void:
	for child: Node in list.get_children():
		list.remove_child(child)
		child.queue_free()


## a dim full-screen backdrop behind a modal panel.
static func backdrop(alpha: float = 0.62) -> ColorRect:
	var r: ColorRect = ColorRect.new()
	r.color = Color(0.01, 0.0, 0.015, alpha)
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	return r


## a panel centred on screen with a fixed width; height follows its content.
static func centered_panel(width: float) -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	p.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	p.custom_minimum_size = Vector2(width, 0)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	return p


## a list row you can select: a cut plate with a title, body text and an
## optional footer. for long lists (the shop of permanent upgrades, the
## codex); choices made mid-run use ChoiceCard instead.
static func card(title: String, body: String, edge: Color, footer: String = "", hotkey: String = "") -> Button:
	var b: Button = Button.new()
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_stylebox_override("normal", _card_box(CARD, edge, false))
	b.add_theme_stylebox_override("hover", _card_box(CARD_HOVER, edge, true))
	b.add_theme_stylebox_override("focus", _card_box(Color(0, 0, 0, 0), edge, true))
	b.add_theme_stylebox_override("pressed", _card_box(CARD_HOVER.lightened(0.05), edge, true))
	b.add_theme_stylebox_override("disabled", _card_box(Color(0.07, 0.058, 0.075, 0.9), Color(0.3, 0.28, 0.27), false))

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	b.add_child(margin)
	# a button does not grow with what is inside it
	margin.minimum_size_changed.connect(func() -> void: b.custom_minimum_size.y = margin.get_combined_minimum_size().y)

	var col: VBoxContainer = VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 3)
	margin.add_child(col)

	var head: HBoxContainer = HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(head)
	var t: Label = label(title, 21, Color.WHITE.lerp(edge, 0.45))
	t.add_theme_font_override("font", font_title())
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	if not hotkey.is_empty():
		var k: Label = label(hotkey, 15, TEXT_DIM)
		k.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head.add_child(k)

	var d: Label = label(body, 16, TEXT)
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(d)
	if not footer.is_empty():
		var f: Label = label(footer, 14, TEXT_DIM)
		f.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(f)

	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			Game.sfx(&"ui_hover", -18.0))
	return b


static func _card_box(bg: Color, edge: Color, lit: bool) -> StyleBoxFlat:
	var s: StyleBoxFlat = box(bg, edge if lit else Color(edge.r, edge.g, edge.b, 0.45), 2 if lit else 1, 14, 0)
	return s


## 12345 as "12 345", which reads the same in every language here.
static func format_number(value: int) -> String:
	var digits: String = str(absi(value))
	for at: int in range(digits.length() - 3, 0, -3):
		digits = digits.insert(at, "\u00a0")
	return digits if value >= 0 else "-" + digits


static func format_time(seconds: float) -> String:
	var total: int = int(seconds)
	return "%d:%02d" % [total / 60, total % 60]
