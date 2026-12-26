class_name MenuPanel
extends Control

# a panel that stands in for the menu while it is open: the frame, a heading and
# the way out. it also sees to it that nobody needs a mouse here: something has
# the focus as long as it is open, and a long list moves with the focus, the
# page keys and the right stick.

signal closed

## pixels a second with the stick all the way over
const STICK_SPEED: float = 1600.0

var _plate: PanelContainer
var _column: VBoxContainer
var _head: HBoxContainer
var _scroll: ScrollContainer
## the middle of whatever had the focus last
var _spot: Vector2 = Vector2.INF
var _by_mouse: bool = false
var _turned: bool = false


func _build_frame(title: String, width: float) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	visible = false
	# the pause menu opens the settings too
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputSetup.ensure()
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 70)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 60)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)
	_plate = PanelContainer.new()
	_plate.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_plate.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_plate.custom_minimum_size = Vector2(width, 0)
	margin.add_child(_plate)
	_column = VBoxContainer.new()
	_column.add_theme_constant_override("separation", 12)
	_plate.add_child(_column)
	_head = HBoxContainer.new()
	_column.add_child(_head)
	var heading: Label = UiKit.label(title, 34, UiKit.ACCENT)
	heading.add_theme_font_override("font", UiKit.font_title())
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_head.add_child(heading)


## the part that scrolls. the panel takes the whole height then.
func _add_list() -> VBoxContainer:
	_plate.size_flags_vertical = Control.SIZE_FILL
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_column.add_child(_scroll)
	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	_scroll.add_child(list)
	return list


func _add_way_out(text: String = "back") -> void:
	var back: Button = UiKit.button(text, 18, Vector2(180, 44))
	back.pressed.connect(close)
	_column.add_child(back)


func _appear() -> void:
	_spot = Vector2.INF
	_by_mouse = false
	visible = true


func close() -> void:
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
	elif event.is_action_pressed("ui_page_down", true):
		get_viewport().set_input_as_handled()
		_turn(1.0)
	elif event.is_action_pressed("ui_page_up", true):
		get_viewport().set_input_as_handled()
		_turn(-1.0)


## by so many pages.
func _turn(pages: float) -> void:
	if _scroll:
		_scroll.scroll_vertical += roundi(pages * _scroll.size.y * 0.9)
		_turned = true


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var focused: Control = get_viewport().gui_get_focus_owner()
	if not focused or not focused.is_visible_in_tree():
		# just opened, or the list was built again and took it along
		_focus_near(_spot)
	elif is_ancestor_of(focused):
		_spot = focused.get_global_rect().get_center()
		_by_mouse = not focused.has_focus(true)
		if _turned and _scroll.is_ancestor_of(focused):
			var view: Rect2 = _scroll.get_global_rect()
			if not view.intersects(focused.get_global_rect()):
				_focus_near(_spot.clamp(view.position, view.end), view)
	_turned = false
	var push: float = Input.get_axis("look_up", "look_down")
	if push != 0.0 and _scroll:
		_turn(push * STICK_SPEED * delta / _scroll.size.y)


## without a spot, the first thing there is. with a view, only what is all in it.
func _focus_near(spot: Vector2, view: Rect2 = Rect2()) -> void:
	var nearest: Control = null
	var least: float = INF
	for stop: Control in UiKit.stops(self):
		var rect: Rect2 = stop.get_global_rect()
		var away: float = spot.distance_to(spot.clamp(rect.position, rect.end)) if spot.is_finite() else 0.0
		if away < least and (not view.has_area() or view.encloses(rect)):
			nearest = stop
			least = away
	if nearest:
		nearest.grab_focus(_by_mouse)
