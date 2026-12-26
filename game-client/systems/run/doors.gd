class_name Doors
extends Node

# the way out of a cleared room. a single door opens on a key, or by itself if
# the settings say so. between several the host chooses, for everybody.

signal taken(option: int)

enum Way { NONE, ONE, SEVERAL }

const CONTINUE_PROMPT: String = "press %s to continue"
const AUTO_CONTINUE_DELAY: float = 1.5

## what this player can do about it right now
var way: Way = Way.NONE
var auto_continue: bool = false
var _auto_in: float = 0.0

@onready var _choice: PathChoiceUI = $"../UI/PathChoice"
@onready var _hud: Hud = $"../UI/Hud"


func _ready() -> void:
	_choice.path_chosen.connect(func(option: int) -> void:
		if way == Way.SEVERAL:
			Game.sfx(&"ui_select", -6.0)
			_take(option))


func _process(delta: float) -> void:
	if way == Way.ONE and auto_continue:
		_auto_in -= delta
		if _auto_in < 0.0:
			_take(0)


func _unhandled_input(event: InputEvent) -> void:
	if way == Way.ONE and event.is_action_pressed("jump"):
		_take(0)


func open(data: RunData) -> void:
	var options: Array = data.next_options()
	if options.size() <= 1:
		way = Way.ONE
		_auto_in = AUTO_CONTINUE_DELAY
		_hud.show_prompt(CONTINUE_PROMPT % InputSetup.prompt_label("jump").to_lower())
	elif Game.is_host_or_solo():
		way = Way.SEVERAL
		_choice.show_options(options, data.current_room_index + 2, data.total_rooms())
	else:
		_hud.show_prompt("the host is choosing the path")


func shut() -> void:
	way = Way.NONE
	_choice.hide_panel()
	_hud.hide_prompt()


func _take(option: int) -> void:
	way = Way.NONE
	_hud.hide_prompt()
	taken.emit(option)
