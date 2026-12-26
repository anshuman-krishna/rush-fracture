extends "res://tests/unit/run_case.gd"

# the clock of deadline mode.


func _init() -> void:
	mode = RunData.MODE_DEADLINE


func test_it_runs_in_a_fight_and_runs_out() -> void:
	await start()
	var clock: Deadline = game.deadline
	near(clock.left, Deadline.START, "a full clock", 1.0)
	game.room_controller.room_active = false
	var left: float = clock.left
	clock._process(5.0)
	near(clock.left, left, "nothing to fight, nothing lost")
	game.room_controller.room_active = true
	clock._process(5.0)
	near(clock.left, left - 5.0, "five seconds of fighting")
	run.on_room_enemies_cleared()
	near(clock.left, left - 5.0 + Deadline.PER_ROOM, "a cleared room puts some back")
	choose_everything()
	game.party.take_door(0)
	check(run.is_active, "there is time left")
	game.room_controller.room_active = true
	clock._process(200.0)
	check(not run.is_active, "none is")
	eq(run.data.status, RunData.RunStatus.FAILED, "and the run is lost")


func test_only_its_own_mode_has_one() -> void:
	await start()
	run.start_run({"mode": RunData.MODE_SPRINT, "seed": 3})
	eq(game.deadline.left, -1.0, "a sprint has all the time in the world")
