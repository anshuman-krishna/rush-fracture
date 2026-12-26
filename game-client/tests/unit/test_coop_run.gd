extends "res://tests/unit/run_case.gd"

# an online run, seen by its host.


func _init() -> void:
	online = true


func test_the_run_waits_for_whoever_is_loading() -> void:
	await tree().process_frame
	check(not run.is_active, "one of two is there")
	guest_says(&"_rpc_loaded")
	check(run.is_active, "both are")


func test_but_not_for_long() -> void:
	await tree().process_frame
	game.party._process(Party.LOADING_PATIENCE + 0.1)
	check(run.is_active, "the others get the run once they have loaded")


func test_whoever_loads_late_lands_where_the_others_are() -> void:
	await tree().process_frame
	check(prompt().contains("loading"), "the host reads what it waits for")
	game.party._process(Party.LOADING_PATIENCE + 0.1)
	eq(prompt(), "", "until it does not any more")
	for room: int in 2:
		run.on_room_enemies_cleared()
		choose_everything()
		game.party.take_door(1)
	eq(run.data.current_room_index, 2, "who is not there yet has nothing to choose")
	run.on_room_enemies_cleared()
	guest_says(&"_rpc_loaded")
	var messages: Array[Array] = told(2)
	eq([messages[0][0], messages[1][0]], [&"_rpc_run", &"_rpc_room_cleared"], "the run, and that this room is won")
	var theirs: RunManager = RunManager.new()
	theirs.start_run(messages[0][1][0])
	eq(theirs.data.current_room_index, 2, "the same room")
	eq(theirs.data.current_room().seed_value, run.data.current_room().seed_value, "behind the same doors")
	theirs.free()


func test_the_last_to_choose_comes_along_to_the_next_room() -> void:
	await start()
	# every room has something to choose, and every other one a single way on
	var door: PathChoiceUI = game.get_node("../UI/PathChoice")
	var doors: int = 0
	for room: int in run.data.total_rooms() - 1:
		run.data.current_room().reward = RoomDefinitions.REWARD_UPGRADE
		var ways: Array = run.data.floors[room + 1]
		if room % 2 == 0:
			ways.resize(1)
		run.on_room_enemies_cleared()
		guest_says(&"_rpc_done_choosing")
		guest_says(&"_rpc_ask_for_door")
		eq(run.data.current_room_index, room, "the host is still choosing")
		choose_everything()
		if ways.size() > 1:
			doors += 1
			check(door.is_open(), "where there is a choice it is the host's")
			door.call("_choose", 0)
		eq(run.data.current_room_index, room + 1, "on to the next room")
		eq(prompt(), "", "with nothing left on the screen from the last one")
		check(not door.is_open(), "and no door")
	check(doors > 0, "there were doors to choose from")
	check(run.is_active and run.data.current_room().is_boss(), "the boss is still there to be fought")


func test_the_door_waits_for_who_is_still_choosing() -> void:
	await start()
	run.on_room_enemies_cleared()
	choose_everything()
	game.party.take_door(0)
	eq(run.data.current_room_index, 0, "the guest has not chosen")
	check(prompt().contains("waiting"), "and the host is told")
	game.party._process(Party.CHOOSING_PATIENCE - 1.0)
	eq(run.data.current_room_index, 0, "still not")
	game.party._process(1.1)
	eq(run.data.current_room_index, 1, "nobody waits forever")

	run.on_room_enemies_cleared()
	choose_everything()
	game.party.take_door(0)
	guest_leaves()
	await tree().process_frame
	eq(run.data.current_room_index, 2, "or for somebody who left")


func test_the_run_goes_on_while_somebody_stands() -> void:
	await start()
	game.party.report_down()
	check(run.is_active, "the guest is up")
	guest_says(&"_rpc_down")
	check(not run.is_active, "nobody is")


func test_a_fallen_guest_who_leaves_ends_nothing() -> void:
	await start()
	guest_says(&"_rpc_down")
	guest_leaves()
	check(run.is_active, "the host is up")


func test_the_last_one_standing_leaves() -> void:
	await start()
	game.party.report_down()
	guest_leaves()
	check(not run.is_active, "in the middle of a fight that is the end")


func test_the_last_one_standing_leaves_after_the_fight() -> void:
	await start()
	game.party.report_down()
	run.on_room_enemies_cleared()
	guest_leaves()
	check(run.is_active, "the room is won")


func test_a_curse_leaves_with_whoever_took_it() -> void:
	await start()
	guest_says(&"_rpc_curse", [0.25])
	var haste: Dictionary = game.room_controller.brood.get("_speed_mods")
	near(haste.get(&"cursed", 1.0), 1.25, "it was there")
	guest_leaves()
	near(haste.get(&"cursed", 1.0), 1.0, "the enemies calm down")


func test_curses_add_up() -> void:
	await start()
	game.party.set_curse(0.1)
	guest_says(&"_rpc_curse", [0.25])
	near(game.party.curse(), 0.35, "both count")
	guest_says(&"_rpc_curse", [900.0])
	near(game.party.curse(), 2.1, "a message can only claim so much")
	guest_says(&"_rpc_curse", [-5.0])
	near(game.party.curse(), 0.1, "and nothing below nothing")
	guest_says(&"_rpc_curse", [NAN])
	near(game.party.curse(), 0.1, "or that is no number at all")


func test_a_guest_who_is_nowhere_stays_where_they_were() -> void:
	await start()
	var guest: PlayerController = game.player_spawner.spawn_for_peer(GUEST)
	var puppet: PlayerPuppet = guest.get_node("Puppet")
	var here: Vector3 = Vector3(3.0, 1.0, 0.0)
	guest.sync_position = here
	puppet.follow(1.0)
	check(guest.global_position.is_equal_approx(here), "where they say they are")
	for nowhere: Vector3 in [Vector3(NAN, 1.0, 0.0), Vector3(0.0, INF, 0.0), Vector3(1e30, 1.0, 0.0)]:
		guest.sync_position = nowhere
		puppet.follow(1.0)
		check(guest.global_position.is_equal_approx(here), "and not where nobody can be")
	guest.sync_position = here + Vector3.RIGHT
	guest.sync_velocity = Vector3(NAN, 0.0, 0.0)
	puppet.follow(1.0)
	check(guest.velocity.is_finite(), "enemies aim ahead of a player by their speed")
	guest.sync_velocity = Vector3.ZERO
	puppet.follow(1.0)
	check(guest.global_position.is_equal_approx(here + Vector3.RIGHT), "and on from there once it makes sense")


func test_a_guest_ends_no_match() -> void:
	await start()
	guest_says(&"_rpc_ask_to_complete")
	check(run.is_active, "there are rooms left")
	guest_says(&"_rpc_ask_for_door")
	eq(run.data.current_room_index, 0, "and this one is not cleared")
