extends UiModal

# escape menu. solo it pauses the game; in multiplayer the world keeps
# running (one peer freezing its own simulation would desync it from
# everyone else), so it is only an overlay there.

signal resume_requested
signal restart_requested
signal main_menu_requested
## the player changed something in settings while paused
signal settings_changed

var _buttons: VBoxContainer
var _settings_panel: SettingsPanel
var _controls_panel: ControlsPanel


func _ready() -> void:
	panel_width = 680.0
	super._ready()
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputSetup.ensure()


func _unhandled_input(event: InputEvent) -> void:
	# opening has its own action (escape, or start on a pad). "back" closes
	# the menu but must not open it: on a pad that button is also dash.
	var opens: bool = event.is_action_pressed("pause")
	var closes: bool = opens or event.is_action_pressed("ui_cancel")
	if not closes:
		return
	if (_settings_panel and _settings_panel.visible) or (_controls_panel and _controls_panel.visible):
		return
	if _active:
		_resume()
		get_viewport().set_input_as_handled()
	elif opens and _can_open():
		_show()
		get_viewport().set_input_as_handled()


func is_paused() -> bool:
	return _active


func _can_open() -> bool:
	# not on top of another panel: those own escape while they are open
	var parent: Node = get_parent()
	if parent:
		for sibling: Node in parent.get_children():
			if sibling != self and sibling is UiModal and (sibling as UiModal).is_open():
				return false
	return true


func _show() -> void:
	_clear_content()
	_heading("paused" if not Game.is_online() else "menu", UiKit.BONE)

	var run: RunManager = Game.run()
	if run and run.data:
		var strip: BuildStrip = BuildStrip.new()
		strip.set_build(run.data.chosen_upgrades, run.data.chosen_mutations)
		if strip.is_empty():
			strip.free()
		else:
			_content.add_child(strip)
			_note(", ".join(strip.names()), UiKit.TEXT_DIM, 14)
			_rule()

	_buttons = VBoxContainer.new()
	_buttons.add_theme_constant_override("separation", 10)
	_buttons.custom_minimum_size = Vector2(380, 0)
	_buttons.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_content.add_child(_buttons)
	_add("resume", _resume)
	_add("controls", _open_controls)
	_add("settings", _open_settings)
	if Game.is_host_or_solo():
		_add_confirmed("restart run", func() -> void:
			_close_quietly()
			restart_requested.emit())
	_add_confirmed("main menu", func() -> void:
		_close_quietly()
		main_menu_requested.emit())
	_add_confirmed("quit game", func() -> void: get_tree().quit())

	if not Game.is_online():
		get_tree().paused = true
	_open()
	_focus_first(_buttons)


func _add(text: String, callback: Callable) -> Button:
	var b: Button = UiKit.button(text, 19, Vector2(0, 48))
	b.pressed.connect(callback)
	_buttons.add_child(b)
	return b


## a button that ends the run asks once: the first press turns it into
## "sure? press again", the second does it. it goes back after a few seconds.
func _add_confirmed(text: String, callback: Callable) -> void:
	var state: Array = [0]
	var b: Button = UiKit.button(text, 19, Vector2(0, 48))
	b.pressed.connect(func() -> void:
		if state[0] == 0:
			state[0] = 1
			b.text = "%s: sure? press again" % text
			get_tree().create_timer(3.0, true, false, true).timeout.connect(func() -> void:
				if is_instance_valid(b):
					state[0] = 0
					b.text = text)
			return
		callback.call())
	_buttons.add_child(b)


## for the focus watch: opens the menu if it may be opened now.
func open_if_allowed() -> void:
	if not _active and _can_open():
		_show()


## shows the same settings screen as the main menu, over the paused game.
func _open_settings() -> void:
	if not _settings_panel:
		_settings_panel = SettingsPanel.new()
		add_child(_settings_panel)
		_settings_panel.closed.connect(_on_settings_closed)
	_panel.visible = false
	_settings_panel.open()


func _on_settings_closed() -> void:
	_panel.visible = true
	settings_changed.emit()
	if _active:
		_focus_first(_buttons)


## the controls card: what every key and button does, with the bindings as
## they are right now.
func _open_controls() -> void:
	if not _controls_panel:
		_controls_panel = ControlsPanel.new()
		_controls_panel.dim = 0.0
		add_child(_controls_panel)
		_controls_panel.closed.connect(func() -> void:
			_panel.visible = true
			if _active:
				_focus_first(_buttons))
	_panel.visible = false
	_controls_panel.open()


func _resume() -> void:
	_close_quietly()
	resume_requested.emit()


func _close_quietly() -> void:
	if _settings_panel:
		_settings_panel.visible = false
	if _controls_panel:
		_controls_panel.visible = false
	_panel.visible = true
	get_tree().paused = false
	hide_panel()
