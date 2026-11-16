class_name AppWatch
extends Node

# whole-app conveniences that do not belong to any one screen: the
# screenshot key, and what happens when the window loses focus (pause a solo
# run, mute). lives on the tree root for the life of the app, installed by
# GameSettings.apply().

const NODE_NAME: String = "AppWatch"
const SHOT_DIR: String = "user://screenshots"

static var pause_unfocused: bool = true
static var mute_unfocused: bool = false

var _toast: Label
var _toast_layer: CanvasLayer
var _toast_time: float = 0.0
var _muted_by_focus: bool = false


static func ensure() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if not tree or tree.root.get_node_or_null(NODE_NAME):
		return
	var watch: AppWatch = AppWatch.new()
	watch.name = NODE_NAME
	watch.process_mode = Node.PROCESS_MODE_ALWAYS
	tree.root.add_child.call_deferred(watch)


func _ready() -> void:
	_toast_layer = CanvasLayer.new()
	_toast_layer.layer = 120
	add_child(_toast_layer)
	_toast = Label.new()
	_toast.add_theme_font_size_override("font_size", 16)
	_toast.add_theme_color_override("font_color", Color(1, 1, 1, 0.95))
	_toast.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_toast.add_theme_constant_override("shadow_offset_x", 2)
	_toast.add_theme_constant_override("shadow_offset_y", 2)
	_toast.position = Vector2(24, 24)
	_toast.visible = false
	_toast_layer.add_child(_toast)


## a short line in the corner for a couple of seconds, over every screen.
func toast(text: String, seconds: float = 2.5) -> void:
	_toast.text = text
	_toast.visible = true
	_toast_time = seconds


func _process(delta: float) -> void:
	if _toast_time > 0.0:
		_toast_time -= delta
		if _toast_time <= 0.0:
			_toast.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("screenshot"):
		take_screenshot()
		get_viewport().set_input_as_handled()


## saves what is on screen as a png under the user folder. returns the path.
func take_screenshot() -> String:
	var image: Image = get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		toast("could not take a screenshot")
		return ""
	DirAccess.make_dir_recursive_absolute(SHOT_DIR)
	var stamp: String = Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "-")
	var path: String = "%s/rush-fracture-%s-%03d.png" % [SHOT_DIR, stamp, Time.get_ticks_msec() % 1000]
	if image.save_png(path) != OK:
		toast("could not save the screenshot")
		return ""
	toast("screenshot saved: %s" % ProjectSettings.globalize_path(path))
	return path


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			if mute_unfocused and not AudioServer.is_bus_mute(0):
				AudioServer.set_bus_mute(0, true)
				_muted_by_focus = true
			if pause_unfocused:
				_pause_solo_run()
		NOTIFICATION_APPLICATION_FOCUS_IN:
			if _muted_by_focus:
				_muted_by_focus = false
				AudioServer.set_bus_mute(0, false)


## a solo run stops when you alt-tab away; online the others keep playing,
## so nothing is paused there.
func _pause_solo_run() -> void:
	if Game.is_online():
		return
	var gm: Node = Game.manager()
	if not gm:
		return
	var menu: Node = gm.get("pause_menu")
	if menu and menu.has_method("open_if_allowed"):
		menu.open_if_allowed()
