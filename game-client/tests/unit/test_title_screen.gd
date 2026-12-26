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
