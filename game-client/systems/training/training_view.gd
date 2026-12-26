class_name TrainingView
extends Control

# what the training room shows over the game: the step of the lesson the player
# is at, or how much damage they do and where to find the bench.

const TICK_DONE: Color = Color(0.62, 1.0, 0.36)
const PIP: float = 5.0
const PIP_GAP: float = 18.0

var _training: Training
var _on_pad: bool = false
var _step: VBoxContainer
var _keys: HBoxContainer
var _say: Label
var _why: Label
var _progress: ProgressBar
var _pips: Control
var _hint: HBoxContainer
var _numbers: GridContainer
var _per_second: Label
var _last_second: Label
var _best_second: Label
var _total: Label


func _init(training: Training) -> void:
	_training = training


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_step()
	_build_numbers()
	_hint = _row_at(0.93)
	_training.lesson.step_changed.connect(_show_step)
	_show_step()


func _process(_delta: float) -> void:
	if _on_pad != InputSetup.pad_active:
		_show_step()
	if _training.lesson.is_on():
		_progress.value = _training.lesson.done
		return
	var meter: DamageMeter = _training.meter
	_per_second.text = UiKit.format_number(int(round(meter.per_second())))
	_last_second.text = UiKit.format_number(meter.last_second(Game.clock))
	_best_second.text = UiKit.format_number(meter.best_second)
	_total.text = UiKit.format_number(meter.total)


func _row_at(height: float) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.anchor_right = 1.0
	row.anchor_top = height
	row.anchor_bottom = height
	row.add_theme_constant_override("separation", 10)
	add_child(row)
	return row


# --- the lesson -------------------------------------------------------------------

func _build_step() -> void:
	_step = VBoxContainer.new()
	_step.anchor_right = 1.0
	_step.anchor_top = 0.62
	_step.anchor_bottom = 0.62
	_step.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_step.add_theme_constant_override("separation", 12)
	add_child(_step)
	_keys = HBoxContainer.new()
	_keys.alignment = BoxContainer.ALIGNMENT_CENTER
	_step.add_child(_keys)
	_say = _line(40, UiKit.TEXT)
	_say.add_theme_font_override("font", UiKit.font_title())
	_why = _line(20, UiKit.BONE)
	_progress = ProgressBar.new()
	_progress.max_value = 1.0
	_progress.show_percentage = false
	_progress.custom_minimum_size = Vector2(320, 6)
	_progress.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_progress.add_theme_stylebox_override("background", UiKit.box(Color(0, 0, 0, 0.55), Color.TRANSPARENT, 0, 0, 0))
	_progress.add_theme_stylebox_override("fill", UiKit.box(TICK_DONE, Color.TRANSPARENT, 0, 0, 0))
	_step.add_child(_progress)
	_pips = Control.new()
	_pips.custom_minimum_size = Vector2(0, PIP * 4.0)
	_pips.draw.connect(_draw_pips)
	_step.add_child(_pips)


func _line(px: int, color: Color) -> Label:
	var out: Label = UiKit.label("", px, color)
	out.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	out.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	out.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	out.add_theme_constant_override("outline_size", 8)
	_step.add_child(out)
	return out


func _show_step() -> void:
	_on_pad = InputSetup.pad_active
	var lesson: MovementLesson = _training.lesson
	_step.visible = lesson.is_on()
	_numbers.visible = not lesson.is_on()
	_clear(_hint)
	if not lesson.is_on():
		_say_key(_hint, InputSetup.prompt_label("interact"), "the bench")
		return
	_say_key(_hint, InputSetup.prompt_label("interact"), "hold to skip the lesson")
	_say.text = lesson.step().say
	_why.text = lesson.step().why
	_clear(_keys)
	for action: StringName in lesson.step().keys:
		for text: String in _names_of(action):
			_keys.add_child(UiKit.keycap(text))
	_pips.queue_redraw()
	if lesson.index > 0:
		Game.sfx(&"upgrade_pick", -8.0)


## the keys as they are bound now, or what they are called on the pad in use.
func _names_of(action: StringName) -> PackedStringArray:
	match action:
		&"look":
			return [InputSetup.pad_label("look_left") if _on_pad else "mouse"]
		&"move":
			if _on_pad:
				return [InputSetup.pad_label("move_left")]
			var out: PackedStringArray = []
			for direction: String in ["move_forward", "move_left", "move_backward", "move_right"]:
				out.append(InputSetup.key_label(direction))
			return out
	return [InputSetup.prompt_label(action)]


func _draw_pips() -> void:
	var count: int = MovementLesson.STEPS.size()
	var from: float = (_pips.size.x - (count - 1) * PIP_GAP) * 0.5
	for i: int in count:
		var at: Vector2 = Vector2(from + i * PIP_GAP, PIP * 2.0)
		if i < _training.lesson.index:
			_pips.draw_circle(at, PIP, TICK_DONE)
		else:
			_pips.draw_arc(at, PIP, 0.0, TAU, 20, UiKit.TEXT if i == _training.lesson.index else Color(UiKit.TEXT, 0.35), 1.5, true)


static func _clear(row: Container) -> void:
	for child: Node in row.get_children():
		row.remove_child(child)
		child.queue_free()


static func _say_key(row: HBoxContainer, key: String, what: String) -> void:
	row.add_child(UiKit.keycap(key))
	row.add_child(UiKit.label(what, 17, UiKit.TEXT))


# --- the numbers ------------------------------------------------------------------

func _build_numbers() -> void:
	_numbers = GridContainer.new()
	_numbers.columns = 2
	_numbers.position = Vector2(56, 250)
	_numbers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_numbers.add_theme_constant_override("h_separation", 14)
	_numbers.add_theme_constant_override("v_separation", 2)
	add_child(_numbers)
	_per_second = _number("damage a second", 44, UiKit.TEXT)
	_last_second = _number("in the last second", 20, UiKit.BONE)
	_best_second = _number("best second", 20, UiKit.BONE)
	_total = _number("in all", 20, UiKit.BONE)


func _number(what: String, px: int, color: Color) -> Label:
	var value: Label = UiKit.label("0", px, color, true)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.custom_minimum_size = Vector2(120, 0)
	value.size_flags_vertical = Control.SIZE_SHRINK_END
	var name_label: Label = UiKit.label(what, 16, UiKit.TEXT_DIM)
	name_label.size_flags_vertical = Control.SIZE_SHRINK_END
	for l: Label in [value, name_label]:
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
		l.add_theme_constant_override("outline_size", 6)
		_numbers.add_child(l)
	return value
