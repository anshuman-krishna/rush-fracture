extends Control

# title screen: pick a mode and difficulty, manage the armory and
# progression, change settings, or host / join a multiplayer room.

const RUN_MODES: Array[StringName] = [
	RunData.MODE_STANDARD, RunData.MODE_SPRINT, RunData.MODE_ENDLESS, RunData.MODE_BOSS_RUSH, RunData.MODE_DAILY,
	RunData.MODE_ONSLAUGHT, RunData.MODE_TEMPEST, RunData.MODE_HUNT, RunData.MODE_DRAFT, RunData.MODE_DEADLINE,
]

var _profile: PlayerProfile
var _network: NetworkManager
var _modes: GameModeManager
var _backdrop: MenuBackdrop
var _audio: AudioManager

var _run_mode_index: int = 0
var _ascension: int = 0
var _difficulty: StringName = Difficulty.DEFAULT

var _root_panel: Control
var _mode_tabs: Array[IconTab] = []
var _mode_name: Label
## the best sprint or daily run with this difficulty, null if there is none
var _best: GhostTape
var _difficulty_buttons: Dictionary = {}
var _difficulty_blurb: Label
var _ascension_box: HBoxContainer
var _ascension_value: Label
var _mode_button: Button
var _rush_button: Button
var _race_button: Button
var _mode_blurb: Label
var _ascension_button: Button
var _ascension_blurb: Label
var _start_button: Button
var _training_button: Button
var _shards_label: Label
var _stats_label: Label
var _seed_input: LineEdit
var _lobby: LobbyBox

var _armory: ArmoryPanel
var _progression: ProgressionPanel
var _settings_panel: SettingsPanel
var _controls_panel: ControlsPanel
var _left_at: Control
var _rush_panel: BossRushPanel
var _rooms_panel: OpenRoomsPanel


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Engine.time_scale = 1.0
	get_tree().paused = false

	GameSettings.load_settings().apply()
	_profile = PlayerProfile.load_profile()
	_ascension = _profile.ascension_selected
	_difficulty = Difficulty.valid(_profile.difficulty_selected)

	_audio = AudioManager.new()
	_audio.name = "MenuAudio"
	add_child(_audio)
	Game.set_audio(_audio)
	_audio.play_music(&"menu")
	_audio.set_music_state(AudioManager.MusicState.MENU)

	_backdrop = MenuBackdrop.new()
	add_child(_backdrop)
	_backdrop.set_tint(Skins.accent(_profile.skin))
	_backdrop.show_random_boss()

	_setup_persistent_nodes()
	_build()
	_refresh()

	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.4)


func _exit_tree() -> void:
	if Game.audio() == _audio:
		Game.set_audio(null)


## the network and mode managers live on the tree root so they survive the
## change into the run scene. reuse them when coming back from a run.
func _setup_persistent_nodes() -> void:
	var root: Node = get_tree().root
	_network = root.get_node_or_null("NetworkManager") as NetworkManager
	if not _network:
		_network = NetworkManager.new()
		_network.name = "NetworkManager"
		root.add_child.call_deferred(_network)
	_modes = root.get_node_or_null("GameModeManager") as GameModeManager
	if not _modes:
		_modes = GameModeManager.new()
		_modes.name = "GameModeManager"
		root.add_child.call_deferred(_modes)
		# a fresh launch: the mode played last time
		_run_mode_index = maxi(0, RUN_MODES.find(StringName(_profile.mode_selected)))
	else:
		_run_mode_index = RUN_MODES.find(_modes.run_mode)
	if _run_mode_index < 0:
		# back from the training room, which is not one of them
		_run_mode_index = maxi(0, RUN_MODES.find(StringName(_profile.mode_selected)))


func _build() -> void:
	# the build's version, bottom right, for bug reports
	var version: Label = UiKit.label("v%s" % String(ProjectSettings.get_setting("application/config/version", "")), 13, UiKit.TEXT_DIM)
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	version.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	version.grow_vertical = Control.GROW_DIRECTION_BEGIN
	version.position -= Vector2(16, 12)
	version.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(version)
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 90)
	margin.add_theme_constant_override("margin_top", 70)
	margin.add_theme_constant_override("margin_bottom", 60)
	margin.add_theme_constant_override("margin_right", 90)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)
	_root_panel = margin

	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.custom_minimum_size = Vector2(560, 0)
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)

	var name_label: Label = UiKit.label("RUSH FRACTURE", 84, Color(0.97, 0.94, 0.88))
	name_label.add_theme_font_override("font", UiKit.font_title())
	col.add_child(name_label)
	var motto: Label = UiKit.label("break speed. survive chaos.", 17, UiKit.ACCENT)
	motto.add_theme_font_override("font", UiKit.font_tag())
	col.add_child(motto)
	var purse: HBoxContainer = HBoxContainer.new()
	purse.add_theme_constant_override("separation", 18)
	col.add_child(purse)
	_shards_label = UiKit.label("", 19, UiKit.GOLD, true)
	purse.add_child(_shards_label)
	_stats_label = UiKit.label("", 14, UiKit.TEXT_DIM)
	_stats_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	purse.add_child(_stats_label)

	var start_row: HBoxContainer = HBoxContainer.new()
	start_row.add_theme_constant_override("separation", 10)
	col.add_child(start_row)
	_start_button = UiKit.button("start run", 26, Vector2(400, 62))
	_start_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_start_button.add_theme_color_override("font_color", UiKit.ACCENT)
	_start_button.add_theme_font_override("font", UiKit.font_title())
	_start_button.pressed.connect(_on_start)
	start_row.add_child(_start_button)
	_training_button = UiKit.button("training", 18, Vector2(150, 62))
	_training_button.pressed.connect(_begin.bind(RunData.MODE_TRAINING))
	start_row.add_child(_training_button)

	# --- the run: which mode, how hard, which seed
	col.add_child(_tag("the run"))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	col.add_child(grid)
	for i: int in RUN_MODES.size():
		var tab: IconTab = IconTab.new()
		tab.glyph = GameModeManager.run_mode_glyph(RUN_MODES[i])
		tab.caption = GameModeManager.RUN_MODES[RUN_MODES[i]].name
		var index: int = i
		tab.pressed.connect(func() -> void:
			_run_mode_index = index
			Game.sfx(&"ui_select", -8.0)
			_refresh())
		grid.add_child(tab)
		_mode_tabs.append(tab)

	var mode_row: HBoxContainer = HBoxContainer.new()
	col.add_child(mode_row)
	_mode_name = UiKit.label("", 24, UiKit.BONE)
	_mode_name.add_theme_font_override("font", UiKit.font_title())
	_mode_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mode_row.add_child(_mode_name)
	# boss rush only: who to fight and how many times round
	_rush_button = UiKit.button("lineup", 14, Vector2(86, 30))
	_rush_button.add_theme_color_override("font_color", UiKit.ACCENT)
	_rush_button.pressed.connect(_open_rush)
	mode_row.add_child(_rush_button)
	# sprint only: the best run so far, once more in the same rooms
	_race_button = UiKit.button("race your best run", 14, Vector2(0, 30))
	_race_button.add_theme_color_override("font_color", UiKit.ACCENT)
	_race_button.pressed.connect(func() -> void: _begin(RunData.MODE_SPRINT, _best.seed_value))
	mode_row.add_child(_race_button)
	# steps to the next mode: for a pad, and for the menu test, which presses it
	_mode_button = UiKit.button("next", 14, Vector2(70, 30))
	_mode_button.pressed.connect(func() -> void:
		_run_mode_index = (_run_mode_index + 1) % RUN_MODES.size()
		Game.sfx(&"ui_select", -8.0)
		_refresh())
	mode_row.add_child(_mode_button)
	_mode_blurb = UiKit.label("", 15, UiKit.TEXT_DIM)
	_mode_blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mode_blurb.custom_minimum_size = Vector2(0, 40)
	col.add_child(_mode_blurb)

	var diff_row: HBoxContainer = HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 8)
	col.add_child(diff_row)
	for id: StringName in Difficulty.ORDER:
		var b: Button = UiKit.button(Difficulty.DEFS[id].name, 16, Vector2(0, 36))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var chosen: StringName = id
		b.pressed.connect(func() -> void:
			_difficulty = chosen
			_profile.difficulty_selected = String(chosen)
			_profile.save()
			Game.sfx(&"ui_select", -8.0)
			_refresh())
		diff_row.add_child(b)
		_difficulty_buttons[id] = b
	_difficulty_blurb = UiKit.label("", 14, UiKit.TEXT_DIM)
	_difficulty_blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_difficulty_blurb)

	var tune_row: HBoxContainer = HBoxContainer.new()
	tune_row.add_theme_constant_override("separation", 8)
	col.add_child(tune_row)
	_ascension_box = HBoxContainer.new()
	_ascension_box.add_theme_constant_override("separation", 6)
	tune_row.add_child(_ascension_box)
	_ascension_box.add_child(UiKit.label("ascension", 15, UiKit.TEXT_DIM))
	var down: Button = UiKit.button("-", 16, Vector2(34, 34))
	down.pressed.connect(func() -> void: _step_ascension(-1))
	_ascension_box.add_child(down)
	_ascension_value = UiKit.label("0", 20, UiKit.BONE, true)
	_ascension_value.custom_minimum_size = Vector2(30, 0)
	_ascension_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ascension_box.add_child(_ascension_value)
	_ascension_button = UiKit.button("+", 16, Vector2(34, 34))
	_ascension_button.pressed.connect(func() -> void: _step_ascension(1))
	_ascension_box.add_child(_ascension_button)
	var gap: Control = Control.new()
	gap.custom_minimum_size = Vector2(16, 0)
	_ascension_box.add_child(gap)
	tune_row.add_child(UiKit.label("seed", 15, UiKit.TEXT_DIM))
	_seed_input = LineEdit.new()
	_seed_input.placeholder_text = "random"
	_seed_input.max_length = str(GameModeManager.MAX_SEED).length()
	_seed_input.custom_minimum_size = Vector2(150, 34)
	tune_row.add_child(_seed_input)
	_ascension_blurb = UiKit.label("", 14, UiKit.TEXT_DIM)
	_ascension_blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_ascension_blurb)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	col.add_child(row)
	_small_button(row, "armory", _open_armory)
	_small_button(row, "progression", _open_progression)
	_small_button(row, "controls", _open_controls)
	_small_button(row, "settings", _open_settings)
	_small_button(row, "quit", func() -> void:
		_network.disconnect_game()
		get_tree().quit())

	col.add_child(_spacer(6))
	col.add_child(_tag("multiplayer"))
	_lobby = LobbyBox.new(_network)
	_lobby.changed.connect(_refresh)
	_lobby.list_requested.connect(_open_rooms)
	col.add_child(_lobby)

	_armory = ArmoryPanel.new()
	add_child(_armory)
	_armory.closed.connect(_on_panel_closed)
	_armory.profile_changed.connect(_refresh)
	_armory.preview_requested.connect(func(path: String, skin: StringName) -> void:
		_backdrop.set_tint(Skins.accent(skin))
		_backdrop.show_model(path, skin, 0.6))
	_progression = ProgressionPanel.new()
	add_child(_progression)
	_progression.closed.connect(_on_panel_closed)
	_progression.profile_changed.connect(_refresh)
	_settings_panel = SettingsPanel.new()
	add_child(_settings_panel)
	_settings_panel.closed.connect(_on_panel_closed)
	_controls_panel = ControlsPanel.new()
	add_child(_controls_panel)
	_controls_panel.closed.connect(_on_panel_closed)
	_rush_panel = BossRushPanel.new()
	add_child(_rush_panel)
	_rush_panel.closed.connect(_on_panel_closed)
	_rush_panel.preview_requested.connect(func(path: String) -> void:
		_backdrop.show_model(path, &"default", 0.4))

	_rooms_panel = OpenRoomsPanel.new()
	add_child(_rooms_panel)
	_rooms_panel.closed.connect(_on_panel_closed)
	_rooms_panel.room_picked.connect(_lobby.join)

	_start_button.grab_focus.call_deferred()


## a small spaced heading over a group of controls, with a rule after it.
func _tag(text: String) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var l: Label = UiKit.label(text, 13, UiKit.BONE)
	l.add_theme_font_override("font", UiKit.font_tag())
	row.add_child(l)
	var line: ColorRect = ColorRect.new()
	line.color = Color(UiKit.BONE.r, UiKit.BONE.g, UiKit.BONE.b, 0.3)
	line.custom_minimum_size = Vector2(0, 1)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(line)
	return row


func _step_ascension(by: int) -> void:
	_ascension = posmod(_ascension + by, _profile.ascension_unlocked + 1)
	_profile.ascension_selected = _ascension
	_profile.save()
	Game.sfx(&"ui_select", -8.0)
	_refresh()


func _spacer(height: float) -> Control:
	var c: Control = Control.new()
	c.custom_minimum_size = Vector2(0, height)
	return c


func _small_button(row: HBoxContainer, text: String, callback: Callable) -> void:
	var b: Button = UiKit.button(text, 15, Vector2(104, 42))
	b.pressed.connect(callback)
	row.add_child(b)


# --- state ----------------------------------------------------------------------

func _refresh() -> void:
	if not _mode_button:
		return
	var mode: StringName = RUN_MODES[_run_mode_index]
	var online: bool = _network.is_online()
	var hosting: bool = _network.is_host()
	var versus: bool = online and _lobby.together != GameModeManager.GameMode.COOP

	_shards_label.text = tr_n("%d shard", "%d shards", _profile.fracture_shards) % _profile.fracture_shards
	_stats_label.text = "   ·   ".join(_profile.get_stat_summary().slice(0, 3))

	_mode_name.text = GameModeManager.run_mode_name(mode)
	_mode_blurb.text = GameModeManager.run_mode_description(mode)
	var locked: bool = versus or (online and not hosting)
	for i: int in _mode_tabs.size():
		_mode_tabs[i].selected = i == _run_mode_index
		_mode_tabs[i].disabled = locked
		_mode_tabs[i].queue_redraw()
	for id: StringName in _difficulty_buttons:
		var b: Button = _difficulty_buttons[id]
		var tint: Color = Difficulty.color(id)
		b.disabled = locked
		if id == _difficulty:
			b.add_theme_stylebox_override("normal", UiKit.box(UiKit.CARD.lerp(tint, 0.18), tint, 2))
			b.add_theme_color_override("font_color", tint)
		else:
			b.remove_theme_stylebox_override("normal")
			b.remove_theme_color_override("font_color")
	_difficulty_blurb.text = Difficulty.text(_difficulty)
	_rush_button.visible = mode == RunData.MODE_BOSS_RUSH and not locked
	if mode == RunData.MODE_BOSS_RUSH and not locked:
		_mode_blurb.text = "%s\n%s" % [GameModeManager.run_mode_description(mode),
			BossRushPanel.summary_text(RoomGenerator.rush_lineup(_profile.rush_lineup).size(), _profile.rush_level)]
	_find_best(mode, online)
	if mode == RunData.MODE_DAILY and _profile.daily_last_played == GameModeManager.daily_key():
		_mode_blurb.text += " " + tr("(already played today: best %d kills)") % _profile.daily_best_kills
	_mode_button.disabled = versus or (online and not hosting)

	_ascension = clampi(_ascension, 0, _profile.ascension_unlocked)
	_ascension_box.visible = _profile.ascension_unlocked > 0
	_ascension_blurb.visible = _profile.ascension_unlocked > 0
	_ascension_value.text = str(_ascension)
	_ascension_blurb.text = MetaProgression.ascension_description(_ascension)
	_ascension_button.disabled = online and not hosting

	_training_button.visible = not online
	_seed_input.editable = mode != RunData.MODE_DAILY and (not online or hosting)

	_lobby.refresh({"mode": mode, "difficulty": _difficulty, "ascension": _ascension})

	if _network.state == NetworkManager.State.JOINING:
		_start_button.text = "connecting..."
		_start_button.disabled = true
	elif not online:
		_start_button.text = "start run"
		_start_button.disabled = false
	elif hosting:
		var others: int = _network.connected_peers.size() - 1
		_start_button.text = tr("start for everyone (%d joined)") % others
		_start_button.disabled = false
	else:
		_start_button.text = "waiting for the host"
		_start_button.disabled = true


func _find_best(mode: StringName, online: bool) -> void:
	_best = GhostTape.best(mode, _difficulty, _ascension) if mode in Ghost.RACED and not online else null
	if _best and mode == RunData.MODE_DAILY and _best.seed_value != GameModeManager.daily_seed():
		_best = null
	_race_button.visible = _best != null and mode == RunData.MODE_SPRINT
	if _best and _best.finished:
		_mode_blurb.text += "\n" + tr("your best run took %s.") % UiKit.format_time(_best.time)


func _selected_seed() -> int:
	var text: String = _seed_input.text.strip_edges()
	if text.is_empty() or not text.is_valid_int():
		return 0
	return mini(absi(text.to_int()), GameModeManager.MAX_SEED)


func _on_start() -> void:
	var mode: StringName = RUN_MODES[_run_mode_index]
	# boss rush plays the lineup set up here. online, the host's is the one used.
	_modes.rush_lineup = RoomGenerator.rush_lineup(_profile.rush_lineup)
	_modes.rush_level = RoomGenerator.rush_level(_profile.rush_level)
	if _profile.mode_selected != String(mode):
		_profile.mode_selected = String(mode)
		_profile.save()
	if _network.is_online():
		if not _network.is_host():
			return
		_network.start_match(_lobby.together, String(mode), _ascension, _selected_seed(), String(_difficulty))
		return
	_begin(mode)


## alone, with what is set up here.
func _begin(mode: StringName, raced_seed: int = 0) -> void:
	_modes.set_mode(GameModeManager.GameMode.COOP)
	_modes.run_mode = mode
	_modes.ascension = _ascension
	_modes.difficulty = _difficulty
	_modes.custom_seed = _selected_seed()
	_modes.raced_seed = raced_seed
	Game.sfx(&"run_start", -6.0)
	var tween: Tween = create_tween()
	tween.tween_property(self, "modulate:a", 0.0, 0.25)
	tween.tween_callback(func() -> void:
		var err: Error = get_tree().change_scene_to_file(NetworkManager.GAME_SCENE)
		if err != OK:
			push_error("failed to load the run scene: %s" % error_string(err)))


# --- panels ---------------------------------------------------------------------

func _open_armory() -> void:
	_make_way()
	_armory.open(_profile)


func _open_progression() -> void:
	_make_way()
	_progression.open(_profile)


func _open_settings() -> void:
	_make_way()
	_settings_panel.open()


func _open_rush() -> void:
	_make_way()
	_rush_panel.open(_profile)


func _open_controls() -> void:
	_make_way()
	_controls_panel.open()


func _open_rooms() -> void:
	_make_way()
	_rooms_panel.open(ServerAddress.from_settings(GameSettings.load_settings()))


func _make_way() -> void:
	_left_at = get_viewport().gui_get_focus_owner()
	_root_panel.visible = false


func _on_panel_closed() -> void:
	# the server may have just been set or cleared
	_lobby.settings_changed()
	_root_panel.visible = true
	_backdrop.set_tint(Skins.accent(_profile.skin))
	_backdrop.show_random_boss()
	_refresh()
	# back to the button that opened it, if the lobby still has it
	var back: Control = _left_at if is_instance_valid(_left_at) and _left_at.is_visible_in_tree() else _start_button
	back.grab_focus.call_deferred()
