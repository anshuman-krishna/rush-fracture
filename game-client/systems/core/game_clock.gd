class_name GameClock
extends Node

# time as the fight feels it, read as Game.clock. it stands still while the
# game is paused and slows with hit-stop and slow motion, so "two seconds
# without being hit" is two seconds in which somebody could have hit it.


func _enter_tree() -> void:
	Game.clock = 0.0


func _physics_process(delta: float) -> void:
	Game.clock += delta
