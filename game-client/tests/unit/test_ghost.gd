extends "res://tests/unit/run_case.gd"

# your own best run: written down while you play, raced on the next try, and
# never a reason for anything to go wrong.


func _init() -> void:
	mode = RunData.MODE_SPRINT


func before_each() -> void:
	_forget()
	super()


func after_each() -> void:
	super()
	_forget()


static func _forget() -> void:
	for name: StringName in Ghost.RACED:
		var path: String = GhostTape.path_for(name, Difficulty.DEFAULT, 0)
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


static func _tape(rooms: int = 3, samples: int = 200, time: float = 180.0, finished: bool = true) -> GhostTape:
	var tape: GhostTape = GhostTape.new()
	tape.mode = RunData.MODE_SPRINT
	tape.seed_value = 1999999999
	tape.time = time
	tape.finished = finished
	for i: int in rooms:
		var room: GhostTape.Room = GhostTape.Room.new()
		room.seed_value = 4000000000 + i
		room.cleared_at = i * 60.0 + 50.0
		for s: int in samples:
			room.add(Vector3(sin(s * 0.1) * 30.0, 1.0 + s * 0.01, -s * 0.2), s * 0.05)
		tape.rooms.append(room)
	return tape


func test_a_tape_can_be_written_and_read() -> void:
	var tape: GhostTape = _tape()
	var again: GhostTape = GhostTape.read(tape.write())
	if not check(again != null, "it reads its own writing"):
		return
	eq([again.mode, again.seed_value, again.time, again.finished], [tape.mode, tape.seed_value, tape.time, tape.finished], "what it is of")
	eq(again.rooms_cleared(), 3, "its rooms")
	var room: GhostTape.Room = again.room(4000000001)
	eq(room.length(), 200, "the samples of a room")
	near(room.position(100).distance_to(Vector3(sin(10.0) * 30.0, 2.0, -20.0)), 0.0, "a place", 0.03)
	near(angle_difference(room.yaw(100), 5.0), 0.0, "a direction", 0.02)
	eq(again.room(17), null, "a room it never saw")


func test_a_whole_sprint_is_small() -> void:
	var size: int = _tape(6, 600).write().size()
	check(size < 24 * 1024, "six minutes take %d bytes" % size)


func test_nothing_but_a_tape_is_read_as_one() -> void:
	var good: PackedByteArray = _tape(2, 50).write()
	eq(GhostTape.read(PackedByteArray()), null, "nothing")
	eq(GhostTape.read("RFGHOST1".to_ascii_buffer()), null, "only the first word")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5
	for i: int in 300:
		var bad: PackedByteArray = good.duplicate()
		if i % 2:
			bad = bad.slice(0, rng.randi() % bad.size())
		else:
			var at: int = rng.randi() % bad.size()
			bad[at] = (bad[at] + 1 + rng.randi() % 255) % 256
		eq(GhostTape.read(bad), null, "a damaged file")
	# whole on the outside, and nonsense inside
	for i: int in 300:
		var noise: PackedByteArray = PackedByteArray()
		for b: int in 1 + rng.randi() % 80:
			noise.append(rng.randi() % 256)
		eq(GhostTape.read(_wrapped(noise, noise.size())), null, "nonsense")
	eq(GhostTape.read(_wrapped(PackedByteArray([1, 2, 3]), 1 << 31)), null, "one that wants two gigabytes")


static func _wrapped(body: PackedByteArray, says: int) -> PackedByteArray:
	var packed: PackedByteArray = body.compress(FileAccess.COMPRESSION_ZSTD)
	var out: StreamPeerBuffer = StreamPeerBuffer.new()
	out.put_data(GhostTape.MAGIC.to_ascii_buffer())
	out.put_u32(says)
	out.put_u32(hash(packed))
	out.put_data(packed)
	return out.data_array


## a tape cut off anywhere inside, and packed as if it were whole.
func test_a_tape_that_ends_too_early() -> void:
	var tape: GhostTape = _tape(2, 20)
	var good: PackedByteArray = tape.write()
	var head: int = GhostTape.MAGIC.length()
	var body: PackedByteArray = good.slice(head + 8).decompress(good.decode_u32(head), FileAccess.COMPRESSION_ZSTD)
	check(GhostTape.read(_wrapped(body, body.size())) != null, "the whole one")
	for length: int in body.size():
		if GhostTape.read(_wrapped(body.slice(0, length), length)) != null:
			check(false, "%d of its %d bytes are taken for a tape" % [length, body.size()])
			return


func test_numbers_no_run_has() -> void:
	var tape: GhostTape = _tape(1, 10)
	tape.rooms[0].cleared_at = NAN
	eq(GhostTape.read(tape.write()), null, "a time that is none")
	tape.rooms[0].cleared_at = -1.0
	eq(GhostTape.read(tape.write()), null, "a time before the start")
	eq(GhostTape.read(_tape(GhostTape.MOST_ROOMS + 1, 2).write()), null, "more rooms than a run has")


func test_the_better_run() -> void:
	var fast: GhostTape = _tape(3, 5, 100.0)
	var slow: GhostTape = _tape(3, 5, 200.0)
	var lost: GhostTape = _tape(2, 5, 50.0, false)
	var lost_early: GhostTape = _tape(1, 5, 20.0, false)
	check(lost_early.is_better_than(null), "anything beats nothing")
	check(fast.is_better_than(slow) and not slow.is_better_than(fast), "faster")
	check(slow.is_better_than(lost) and not lost.is_better_than(slow), "finishing counts for more than speed")
	check(lost.is_better_than(lost_early) and not lost_early.is_better_than(lost), "further")
	check(not fast.is_better_than(fast), "the same run is not better than itself")


# --- in a run -----------------------------------------------------------------------

## walks along a line through the first room for four seconds, and ends the run there.
func _walk(speed: float, finish: bool = true, from: float = 0.0) -> void:
	for i: int in 40:
		run.set_clock(from + i * 0.1)
		game.player.global_position = Vector3(i * 0.1 * speed, 1.0, 0.0)
		game.ghost.call("_physics_process", 0.1)
	run.on_room_enemies_cleared()
	if finish:
		run.complete_run()


func _again(same_rooms: bool) -> void:
	await tree().process_frame
	var button: Button = game.summary_ui.restart_button
	if same_rooms:
		for other: Button in button.get_parent().find_children("*", "Button", false, false):
			if other.text == "race your ghost":
				button = other
	button.pressed.emit()


func _best() -> GhostTape:
	return GhostTape.best(RunData.MODE_SPRINT, Difficulty.DEFAULT, 0)


func test_a_run_races_the_one_before() -> void:
	await start()
	var ghost: Ghost = game.ghost
	eq(ghost.theirs, null, "nobody to race the first time")
	_walk(4.0)
	if not check(_best() != null, "the run was kept"):
		return
	eq(ghost.verdict(), "this run is the ghost you race from now on")
	await _again(true)
	eq(run.data.seed_value, _best().seed_value, "the same rooms")
	run.set_clock(2.05)
	ghost.call("_physics_process", 0.1)
	var body: Node3D = ghost.get("_body")
	check(body.visible, "the other run can be seen")
	near(body.position.x, 8.2, "where it was two seconds in", 0.1)
	run.on_room_enemies_cleared()
	check(ghost.has_split(), "both have cleared the first room now")
	near(ghost.split, -1.85, "and this one was quicker", 0.05)
	check(body.visible, "the other one is still at it")
	run.set_clock(30.0)
	ghost.call("_physics_process", 0.1)
	check(not body.visible, "until its time in there is over")


func test_other_rooms_have_only_a_clock_to_race() -> void:
	await start()
	_walk(4.0)
	game.game_mode.custom_seed = 6
	await _again(false)
	eq(run.data.seed_value, 6, "other rooms")
	check(game.ghost.theirs != null and game.ghost.get("_showing") == null, "nobody to see")
	_walk(4.0, false)
	check(game.ghost.has_split(), "but a time to beat")


func test_a_slower_run_does_not_replace_it() -> void:
	await start()
	_walk(4.0)
	var kept: float = _best().time
	await _again(true)
	_walk(4.0, true, 300.0)
	eq(_best().time, kept, "the faster one stays")
	eq(game.ghost.verdict(), "300.0 s slower than your ghost")


func test_a_ghost_that_is_switched_off_is_kept_all_the_same() -> void:
	await start()
	_walk(4.0)
	var kept: float = _best().time
	game.ghost.enabled = false
	await _again(false)
	eq(game.ghost.get("_showing"), null, "not to be seen")
	_walk(4.0, true, 300.0)
	eq(_best().time, kept, "the better run is still there")
	eq(game.ghost.verdict(), "", "and nobody speaks of it")


func test_a_damaged_file_costs_nothing_but_the_ghost() -> void:
	await start()
	_walk(4.0)
	var file: FileAccess = FileAccess.open(GhostTape.path_for(RunData.MODE_SPRINT, Difficulty.DEFAULT, 0), FileAccess.WRITE)
	file.store_string("not a tape")
	file.close()
	await _again(false)
	eq(game.ghost.theirs, null, "no ghost")
	check(run.is_active, "and a run all the same")
	_walk(4.0)
	check(_best() != null, "which is kept in its place")


func test_yesterdays_daily_is_no_ghost() -> void:
	var old: GhostTape = _tape()
	old.mode = RunData.MODE_DAILY
	old.seed_value = GameModeManager.daily_seed() - 1
	old.save()
	game.game_mode.run_mode = RunData.MODE_DAILY
	await start()
	eq(run.data.mode, RunData.MODE_DAILY)
	eq(game.ghost.theirs, null, "another day, other rooms")
	_walk(4.0)
	eq(GhostTape.best(RunData.MODE_DAILY, Difficulty.DEFAULT, 0).seed_value, GameModeManager.daily_seed(), "today's takes its place")
