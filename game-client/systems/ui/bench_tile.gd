class_name BenchTile
extends BaseButton

# one line of the training room's bench: a glyph, a name and how many of it
# there are. a press adds one and starts over after the last; the right mouse
# button (or the reroll button) takes one away.

signal picked
signal count_changed(count: int)

const PLATE: Vector2 = Vector2(286, 46)
const NAME_SIZE: int = 16

var title: String = ""
var about: String = ""
var glyph: StringName = &"claw"
var tint: Color = UiKit.BONE
## 0: a tile without a number, that is on or off
var most: int = 0
var count: int = 0
var lit: bool = false


func _init(p_title: String, p_about: String, p_glyph: StringName, p_tint: Color) -> void:
	title = p_title
	about = p_about
	glyph = p_glyph
	tint = p_tint
	custom_minimum_size = PLATE
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


## makes it a tile that counts.
func counts(from: int, up_to: int) -> void:
	count = from
	most = up_to
	lit = count > 0


func _ready() -> void:
	mouse_entered.connect(func() -> void:
		Game.sfx(&"ui_hover", -18.0)
		queue_redraw())
	mouse_exited.connect(queue_redraw)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)


func _pressed() -> void:
	if most > 0:
		_set_count((count + 1) % (most + 1))
	else:
		Game.sfx(&"ui_select", -8.0)
		picked.emit()


func _gui_input(event: InputEvent) -> void:
	var less: bool = event.is_action_pressed("reroll")
	if event is InputEventMouseButton:
		less = event.pressed and event.button_index == MOUSE_BUTTON_RIGHT
	if less and count > 0 and not disabled:
		accept_event()
		_set_count(count - 1)


func _set_count(value: int) -> void:
	count = value
	lit = count > 0
	Game.sfx(&"ui_select", -8.0)
	queue_redraw()
	count_changed.emit(count)


func _draw() -> void:
	var over: bool = (is_hovered() or has_focus()) and not disabled
	var ink: Color = tint if lit or over else tint.lerp(UiKit.TEXT_DIM, 0.55)
	ink.a = 0.35 if disabled else 1.0
	draw_style_box(UiKit.box(UiKit.CARD_HOVER if over else UiKit.CARD, Color(ink, ink.a * (1.0 if lit or over else 0.4)), 2 if lit else 1, 8, 0),
			Rect2(Vector2.ZERO, size))
	UiGlyphs.draw(self, glyph, Vector2(24.0, size.y * 0.5), 12.0, ink)
	var font: Font = UiKit.font_bold() if lit else UiKit.font()
	var number: String = "%d / %d" % [count, most] if most > 1 and count > 0 else ""
	var number_width: float = UiKit.font_bold().get_string_size(number, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE).x
	var base: float = size.y * 0.5 + 6.0
	draw_string(font, Vector2(46.0, base), tr(title), HORIZONTAL_ALIGNMENT_LEFT, size.x - 62.0 - number_width, NAME_SIZE,
			Color(UiKit.TEXT, ink.a) if lit or over else Color(UiKit.TEXT_DIM, ink.a), TextServer.JUSTIFICATION_NONE)
	draw_string(UiKit.font_bold(), Vector2(size.x - 12.0 - number_width, base), number, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_SIZE, ink)
