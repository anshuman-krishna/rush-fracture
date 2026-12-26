class_name GameSettings
extends RefCounted

# persistent game settings: audio, input, display, feel, accessibility.
# saved to user://game_settings.cfg.

const DEFAULT_SAVE_PATH: String = "user://game_settings.cfg"

static var save_path: String = DEFAULT_SAVE_PATH

# audio (0.0 to 1.0)
var master_volume: float = 0.8
var sfx_volume: float = 1.0
var music_volume: float = 0.6

# input
var mouse_sensitivity: float = 0.002
var invert_mouse_y: bool = false

# display
var fullscreen: bool = false
## 0 windowed, 1 borderless fullscreen, 2 exclusive fullscreen
var window_mode: int = 0
var vsync: bool = true
## frames a second at most; 0 = no cap
var fps_cap: int = 0
## 3d resolution as a share of the window, for slower machines
var render_scale: float = 1.0
var show_fps: bool = false
## 0 low, 1 medium, 2 high
var quality: int = 2
var fov: float = 90.0

# controller
## right-stick turn speed at full tilt, radians a second
var pad_sensitivity: float = 3.0
var pad_deadzone: float = 0.2
## one of InputSetup.PAD_LAYOUTS
var pad_layout: String = InputSetup.DEFAULT_LAYOUT
var pad_swap_sticks: bool = false
## whose button names to show: "" follows the connected pad
var pad_style: String = ""
## AimAssist.OFF / LIGHT / STRONG. only ever acts for a controller.
var aim_assist: int = AimAssist.LIGHT
var vibration: bool = true

# feel and accessibility
## 0 turns camera shake off, 1 is full
var screen_shake: float = 1.0
## 0 turns hit-stop off, 1 is full
var hit_stop: float = 1.0
var damage_numbers: bool = true
var hud_scale: float = 1.0
## crosshair: CROSSHAIR_STYLES index, size multiplier, CROSSHAIR_COLORS index
var crosshair_style: int = 0
var crosshair_size: float = 1.0
var crosshair_color: int = 0

# convenience
## press slide once to slide, again to stand, instead of holding it
var toggle_slide: bool = false
## go on to the next room by itself once the rewards are taken
var auto_continue: bool = false
## show the best run so far in the daily and the sprint, see Ghost
var race_ghost: bool = true
var pause_unfocused: bool = true
var mute_unfocused: bool = false

# accessibility
## a key of Words.LANGUAGES
var language: String = ""
## see SafeColors: an index of DANGER_NAMES and one of EDGE_NAMES
var danger_color: int = 0
var enemy_edge: int = 0
var reduce_flashing: bool = false
## name tags with health over the other players (online)
var name_tags: bool = true

const FPS_CAPS: Array[int] = [0, 30, 60, 90, 120, 144, 165, 240]
const WINDOW_MODES: Array[String] = ["windowed", "borderless", "fullscreen"]
const CROSSHAIR_STYLES: Array[String] = ["cross", "dot", "circle", "cross and dot", "small cross"]
const CROSSHAIR_COLOR_NAMES: Array[String] = ["white", "green", "cyan", "yellow", "magenta", "red"]
const CROSSHAIR_COLORS: Array[Color] = [Color(1, 1, 1), Color(0.45, 1.0, 0.4), Color(0.35, 0.95, 1.0), Color(1.0, 0.92, 0.3), Color(1.0, 0.4, 0.95), Color(1.0, 0.3, 0.25)]

# onboarding
var has_seen_onboarding: bool = false

# the online server: the boards and online play by room code. empty
# falls back to the address baked into the build (project setting
# rush_fracture/online/default_server), and when that is empty too nothing
# online happens at all. the name we hold there is not a setting, see
# OnlineAccount.
const DEFAULT_SERVER_SETTING: String = "rush_fracture/online/default_server"
const DEFAULT_KEY_SETTING: String = "rush_fracture/online/default_key"
var server_url: String = ""
var server_key: String = ""
## what the others see in a game on one network, and the name to claim online
var player_name: String = ""
# what the first version of the server called this player, and "address|name"
# for whom. shown once when claiming a name there, to get the old scores back
var old_player_id: String = ""
var old_player_at: String = ""

# key rebinding: action name -> physical keycode override. actions not
# present here use whatever the input map has by default.
const REBINDABLE_ACTIONS: PackedStringArray = [
	"move_forward", "move_backward", "move_left", "move_right",
	"jump", "dash", "slide", "ability", "weapon_1", "weapon_2", "weapon_3",
]
var key_bindings: Dictionary = {}


static func load_settings() -> GameSettings:
	var s: GameSettings = GameSettings.new()
	var config: ConfigFile = ConfigFile.new()
	if SaveUtil.load_with_backup(config, save_path) != OK:
		return s

	s.master_volume = _num(config, "audio", "master_volume", 0.8, 0.0, 1.0)
	s.sfx_volume = _num(config, "audio", "sfx_volume", 1.0, 0.0, 1.0)
	s.music_volume = _num(config, "audio", "music_volume", 0.6, 0.0, 1.0)
	s.mouse_sensitivity = _num(config, "input", "mouse_sensitivity", 0.002, 0.0005, 0.01)
	s.invert_mouse_y = _flag(config, "input", "invert_mouse_y", false)
	s.fullscreen = _flag(config, "display", "fullscreen", false)
	# older saves only had the fullscreen switch
	s.window_mode = int(_num(config, "display", "window_mode", 2.0 if s.fullscreen else 0.0, 0.0, 2.0))
	s.fullscreen = s.window_mode != 0
	s.vsync = _flag(config, "display", "vsync", true)
	var cap: int = int(_num(config, "display", "fps_cap", 0.0, 0.0, 1000.0))
	s.fps_cap = cap if FPS_CAPS.has(cap) else 0
	s.render_scale = _num(config, "display", "render_scale", 1.0, 0.5, 1.0)
	s.show_fps = _flag(config, "display", "show_fps", false)
	s.crosshair_style = int(_num(config, "feel", "crosshair_style", 0.0, 0.0, float(CROSSHAIR_STYLES.size() - 1)))
	s.crosshair_size = _num(config, "feel", "crosshair_size", 1.0, 0.5, 2.0)
	s.crosshair_color = int(_num(config, "feel", "crosshair_color", 0.0, 0.0, float(CROSSHAIR_COLORS.size() - 1)))
	s.toggle_slide = _flag(config, "input", "toggle_slide", false)
	s.auto_continue = _flag(config, "flags", "auto_continue", false)
	s.race_ghost = _flag(config, "flags", "race_ghost", true)
	s.pause_unfocused = _flag(config, "flags", "pause_unfocused", true)
	s.mute_unfocused = _flag(config, "flags", "mute_unfocused", false)
	s.language = _text(config, "access", "language", 8)
	if not Words.LANGUAGES.has(s.language):
		s.language = ""
	# saved as warning_palette since it was the colour of floor warnings alone
	s.danger_color = int(_num(config, "access", "warning_palette", 0.0, 0.0, float(SafeColors.DANGER.size() - 1)))
	s.enemy_edge = int(_num(config, "access", "enemy_edge", 0.0, 0.0, float(SafeColors.EDGES.size() - 1)))
	s.reduce_flashing = _flag(config, "access", "reduce_flashing", false)
	s.name_tags = _flag(config, "access", "name_tags", true)
	s.quality = int(_num(config, "display", "quality", 2.0, 0.0, 2.0))
	s.fov = _num(config, "display", "fov", 90.0, 70.0, 120.0)
	s.screen_shake = _num(config, "feel", "screen_shake", 1.0, 0.0, 1.0)
	s.hit_stop = _num(config, "feel", "hit_stop", 1.0, 0.0, 1.0)
	s.damage_numbers = _flag(config, "feel", "damage_numbers", true)
	s.hud_scale = _num(config, "feel", "hud_scale", 1.0, 0.75, 1.5)
	s.has_seen_onboarding = _flag(config, "flags", "has_seen_onboarding", false)
	s.pad_sensitivity = _num(config, "pad", "sensitivity", 3.0, 1.0, 7.0)
	s.pad_deadzone = _num(config, "pad", "deadzone", 0.2, 0.05, 0.5)
	var layout: Variant = config.get_value("pad", "layout", InputSetup.DEFAULT_LAYOUT)
	s.pad_layout = InputSetup.valid_layout(String(layout) if layout is String else "")
	s.pad_swap_sticks = _flag(config, "pad", "swap_sticks", false)
	var style: Variant = config.get_value("pad", "style", "")
	s.pad_style = String(style) if style is String and InputSetup.PAD_STYLES.has(style) else ""
	s.aim_assist = AimAssist.valid(int(_num(config, "pad", "aim_assist", float(AimAssist.LIGHT), 0.0, 2.0)))
	s.vibration = _flag(config, "pad", "vibration", true)
	s.server_url = _text(config, "online", "url", 256)
	s.server_key = _text(config, "online", "key", 256)
	s.player_name = OnlineAccount.clean_name(_text(config, "online", "name", 64))
	s.old_player_id = _text(config, "online", "user_id", 64)
	s.old_player_at = _text(config, "online", "user_for", 320)

	var kb_keys: Variant = config.get_value("keybinds", "keys", PackedStringArray())
	if kb_keys is PackedStringArray:
		for action: String in kb_keys:
			var code: Variant = config.get_value("keybinds", "key_%s" % action, 0)
			if code is int and code != 0:
				s.key_bindings[action] = code
	return s


## the server to use: the player's own, else the one the build ships with.
func online_server() -> String:
	var own: String = server_url.strip_edges()
	if not own.is_empty():
		return own
	return String(ProjectSettings.get_setting(DEFAULT_SERVER_SETTING, "")).strip_edges()


func online_key() -> String:
	if not server_url.strip_edges().is_empty():
		return server_key.strip_edges()
	return String(ProjectSettings.get_setting(DEFAULT_KEY_SETTING, "")).strip_edges()


## a switch from the file: only a real true or false counts, anything else
## (a hand edit, a damaged file) is the default.
static func _flag(config: ConfigFile, section: String, key: String, fallback: bool) -> bool:
	var v: Variant = config.get_value(section, key, fallback)
	return v if v is bool else fallback


static func _text(config: ConfigFile, section: String, key: String, max_len: int) -> String:
	var v: Variant = config.get_value(section, key, "")
	return String(v).left(max_len) if v is String else ""


static func _num(config: ConfigFile, section: String, key: String, fallback: float, lo: float, hi: float) -> float:
	var v: Variant = config.get_value(section, key, fallback)
	if v is float or v is int:
		return clampf(float(v), lo, hi)
	return fallback


func save() -> void:
	var config: ConfigFile = ConfigFile.new()
	config.set_value("audio", "master_volume", master_volume)
	config.set_value("audio", "sfx_volume", sfx_volume)
	config.set_value("audio", "music_volume", music_volume)
	config.set_value("input", "mouse_sensitivity", mouse_sensitivity)
	config.set_value("input", "invert_mouse_y", invert_mouse_y)
	config.set_value("display", "fullscreen", window_mode != 0)
	config.set_value("display", "window_mode", window_mode)
	config.set_value("display", "vsync", vsync)
	config.set_value("display", "fps_cap", fps_cap)
	config.set_value("display", "render_scale", render_scale)
	config.set_value("display", "show_fps", show_fps)
	config.set_value("feel", "crosshair_style", crosshair_style)
	config.set_value("feel", "crosshair_size", crosshair_size)
	config.set_value("feel", "crosshair_color", crosshair_color)
	config.set_value("input", "toggle_slide", toggle_slide)
	config.set_value("flags", "auto_continue", auto_continue)
	config.set_value("flags", "race_ghost", race_ghost)
	config.set_value("flags", "pause_unfocused", pause_unfocused)
	config.set_value("flags", "mute_unfocused", mute_unfocused)
	config.set_value("access", "language", language)
	config.set_value("access", "warning_palette", danger_color)
	config.set_value("access", "enemy_edge", enemy_edge)
	config.set_value("access", "reduce_flashing", reduce_flashing)
	config.set_value("access", "name_tags", name_tags)
	config.set_value("display", "quality", quality)
	config.set_value("display", "fov", fov)
	config.set_value("feel", "screen_shake", screen_shake)
	config.set_value("feel", "hit_stop", hit_stop)
	config.set_value("feel", "damage_numbers", damage_numbers)
	config.set_value("feel", "hud_scale", hud_scale)
	config.set_value("flags", "has_seen_onboarding", has_seen_onboarding)
	config.set_value("pad", "sensitivity", pad_sensitivity)
	config.set_value("pad", "deadzone", pad_deadzone)
	config.set_value("pad", "layout", pad_layout)
	config.set_value("pad", "swap_sticks", pad_swap_sticks)
	config.set_value("pad", "style", pad_style)
	config.set_value("pad", "aim_assist", aim_assist)
	config.set_value("pad", "vibration", vibration)
	config.set_value("online", "url", server_url)
	config.set_value("online", "key", server_key)
	config.set_value("online", "name", player_name)
	config.set_value("online", "user_id", old_player_id)
	config.set_value("online", "user_for", old_player_at)

	var kb_keys: PackedStringArray = PackedStringArray()
	for action: String in key_bindings:
		kb_keys.append(action)
		config.set_value("keybinds", "key_%s" % action, key_bindings[action])
	config.set_value("keybinds", "keys", kb_keys)
	config.set_value("save", "version", SaveUtil.SAVE_FORMAT_VERSION)
	SaveUtil.save_atomic(config, save_path)


## applies everything that is global (audio buses, window, key bindings).
## per-scene things (fov, shake) are read by the nodes that use them.
func apply() -> void:
	InputSetup.ensure()
	AppWatch.ensure()
	Words.speak(language)
	AppWatch.pause_unfocused = pause_unfocused
	AppWatch.mute_unfocused = mute_unfocused
	SafeColors.danger = danger_color
	SafeColors.edge = enemy_edge
	Vfx.reduce_flashing = reduce_flashing
	_apply_volume()
	_apply_display()
	_apply_key_bindings()
	_apply_pad()


func _apply_pad() -> void:
	InputSetup.apply_pad(pad_layout, pad_swap_sticks, pad_deadzone)
	InputSetup.style_override = pad_style
	InputSetup.vibration = vibration


func _apply_key_bindings() -> void:
	for action: String in key_bindings:
		if not InputMap.has_action(action):
			continue
		_bind(action, key_bindings[action])


func _bind(action: String, physical_keycode: int) -> void:
	# replace only the keyboard events, so a gamepad or mouse binding on the
	# same action survives a rebind
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventKey:
			InputMap.action_erase_event(action, ev)
	var key: InputEventKey = InputEventKey.new()
	key.physical_keycode = physical_keycode as Key
	InputMap.action_add_event(action, key)


## current physical keycode for a rebindable action.
func get_key_for_action(action: String) -> int:
	if key_bindings.has(action):
		return key_bindings[action]
	if not InputMap.has_action(action):
		return KEY_NONE
	for ev: InputEvent in InputMap.action_get_events(action):
		if ev is InputEventKey:
			return (ev as InputEventKey).physical_keycode
	return KEY_NONE


func set_key_for_action(action: String, physical_keycode: int) -> void:
	key_bindings[action] = physical_keycode
	if InputMap.has_action(action):
		_bind(action, physical_keycode)
	save()


## the binding an action ships with: project.godot for the original actions,
## InputSetup's table for the ones registered at runtime.
func _default_keycode(action: String) -> int:
	var setting: Variant = ProjectSettings.get_setting("input/%s" % action, {})
	if setting is Dictionary and setting.has("events"):
		for ev: InputEvent in setting["events"]:
			if ev is InputEventKey:
				return (ev as InputEventKey).physical_keycode
	var extra: Array = InputSetup.EXTRA_ACTIONS.get(action, [])
	if not extra.is_empty():
		return int(extra[0])
	return KEY_NONE


func _reset_key_no_save(action: String) -> void:
	key_bindings.erase(action)
	var default_code: int = _default_keycode(action)
	if default_code != KEY_NONE and InputMap.has_action(action):
		_bind(action, default_code)


func reset_key_for_action(action: String) -> void:
	_reset_key_no_save(action)
	save()


func reset_all_key_bindings() -> void:
	for action: String in REBINDABLE_ACTIONS:
		_reset_key_no_save(action)
	save()


func _apply_volume() -> void:
	AudioManager.ensure_buses()
	_set_bus("Master", master_volume)
	_set_bus("SFX", sfx_volume)
	_set_bus("Music", music_volume)


func _set_bus(bus_name: String, linear: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	AudioServer.set_bus_mute(idx, linear <= 0.0)
	if linear > 0.0:
		AudioServer.set_bus_volume_db(idx, linear_to_db(linear))


## the frame cap the app started with (a --max-fps on the command line), so
## "no cap" in settings puts that back rather than lifting it.
static var _startup_fps: int = -1


func _apply_display() -> void:
	if _startup_fps < 0:
		_startup_fps = Engine.max_fps
	Engine.max_fps = fps_cap if fps_cap > 0 else _startup_fps
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree and tree.root:
		tree.root.scaling_3d_scale = clampf(render_scale, 0.5, 1.0)
	if DisplayServer.get_name() == "headless":
		return
	var modes: Array[int] = [DisplayServer.WINDOW_MODE_WINDOWED, DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	var want: int = modes[clampi(window_mode, 0, 2)]
	if DisplayServer.window_get_mode() != want:
		DisplayServer.window_set_mode(want)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
