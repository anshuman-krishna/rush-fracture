extends "res://tests/unit/test_case.gd"

var _menu: Control


func before_each() -> void:
	_menu = (load("res://scenes/main_menu.tscn") as PackedScene).instantiate()
	tree().root.add_child(_menu)


func after_each() -> void:
	_menu.free()


func test_a_copied_seed_can_be_typed() -> void:
	var field: LineEdit = _menu.get("_seed_input")
	for seed_value: int in [1, 1987654321, GameModeManager.MAX_SEED]:
		field.clear()
		field.insert_text_at_caret(str(seed_value))
		eq(_menu.call("_selected_seed"), seed_value)
	field.text = "9999999999"
	eq(_menu.call("_selected_seed"), GameModeManager.MAX_SEED, "no run ever has that one")
	for text: String in ["", "abc", "0"]:
		field.text = text
		eq(_menu.call("_selected_seed"), 0, "\"%s\" is a random one" % text)


# --- without a mouse --------------------------------------------------------------------

func _tap(event: InputEvent) -> void:
	for pressed: bool in [true, false]:
		var part: InputEvent = event.duplicate()
		part.set("pressed", pressed)
		Input.parse_input_event(part)
		for i: int in 3:
			await tree().process_frame


func _pad(button: JoyButton) -> void:
	var event: InputEventJoypadButton = InputEventJoypadButton.new()
	event.button_index = button
	await _tap(event)


func _key(code: Key) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	await _tap(event)


func _selected() -> Control:
	return tree().root.gui_get_focus_owner()


func test_a_controller_finds_its_way_through_the_armory() -> void:
	var armory: MenuPanel = _menu.get("_armory")
	var way_in: Button = null
	for stop: Control in UiKit.stops(_menu):
		if stop is Button and (stop as Button).text == "armory":
			way_in = stop as Button
	await tree().process_frame
	way_in.grab_focus()
	await _pad(JOY_BUTTON_A)
	check(armory.visible and armory.is_ancestor_of(_selected()), "it opens with something selected")
	var slots: HBoxContainer = armory.get("_slots_row")
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	eq(_selected(), slots.get_child(1), "one to the right")
	await _pad(JOY_BUTTON_A)
	eq(armory.get("_selected_slot"), 1, "the second slot is picked")
	eq(_selected(), slots.get_child(1), "and still selected, though the buttons are new")
	await _pad(JOY_BUTTON_B)
	check(not armory.visible, "B closes it")
	eq(_selected(), way_in, "back where it was opened")


func test_a_long_list_turns_by_the_page() -> void:
	_menu.call("_open_settings")
	for i: int in 3:
		await tree().process_frame
	var list: ScrollContainer = _menu.get("_settings_panel").get("_scroll")
	eq(list.scroll_vertical, 0, "from the top")
	await _key(KEY_PAGEDOWN)
	check(list.scroll_vertical > 300, "a page on (%d)" % list.scroll_vertical)
	check(list.get_global_rect().encloses(_selected().get_global_rect()), "the selection came along")
	await _key(KEY_PAGEUP)
	eq(list.scroll_vertical, 0, "and back")


func test_a_key_is_not_waited_for_on_a_controller() -> void:
	_menu.call("_open_settings")
	var settings: SettingsPanel = _menu.get("_settings_panel")
	settings.set("_listening_action", "jump")
	await _pad(JOY_BUTTON_B)
	eq(settings.get("_listening_action"), "", "B gives up on it")
	check(settings.visible, "and does nothing else")
