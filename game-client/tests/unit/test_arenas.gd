extends "res://tests/unit/run_case.gd"

# a room with an enemy nobody can reach never ends.

const LAYOUTS: Array[String] = ["open", "tiers", "hall", "junction", "orbit", "lanes", "grove", "bridges", "colosseum", "warren", "spires"]


func _enter(type: RoomDefinitions.RoomType, seed_value: int, layout: String = "", boss: StringName = &"") -> void:
	var room: RunData.RoomData = RunData.RoomData.new()
	room.type = type
	room.seed_value = seed_value
	room.boss_id = boss
	room.metadata["layout"] = layout
	game.room_controller.enter_room(room)
	game.room_controller.set("_spawn_in", -1.0)
	game.room_controller.dice.seed = seed_value
	# far above it all, so that no place is too close
	game.player.global_position = Vector3(0, 60, 0)
	await tree().physics_frame
	await tree().physics_frame


## how many of so many enemies would be born with something solid in the same place.
func _born_inside(births: int) -> int:
	var body: CapsuleShape3D = CapsuleShape3D.new()
	body.radius = 0.4
	body.height = 1.0
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = body
	query.collision_mask = Layers.WORLD
	var space: PhysicsDirectSpaceState3D = game.get_viewport().find_world_3d().direct_space_state
	var out: int = 0
	for i: int in births:
		query.transform.origin = game.room_controller.open_ground(&"chaser") + Vector3(0, 0.6, 0)
		if not space.intersect_shape(query, 1).is_empty():
			out += 1
	return out


func test_nobody_is_born_inside_a_wall_or_a_ramp() -> void:
	await start()
	for layout: String in LAYOUTS:
		for seed_value: int in 6:
			await _enter(RoomDefinitions.RoomType.COMBAT, seed_value, layout)
			eq(_born_inside(120), 0, "%s with seed %d" % [layout, seed_value])
	for boss: StringName in BossDefs.DEFS:
		await _enter(RoomDefinitions.RoomType.BOSS, 1, "", boss)
		eq(_born_inside(120), 0, "the arena of the %s" % boss)


func test_an_enemy_stuck_in_a_block_is_brought_back() -> void:
	await start()
	await _enter(RoomDefinitions.RoomType.COMBAT, 1, "open")
	var rooms: RoomController = game.room_controller
	rooms.room_active = true
	game.player.set_physics_process(false)
	game.player.global_position = Vector3(0, 20, 0)
	var block: StaticBody3D = ArenaParts.solid()
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(4, 4, 4)
	block.add_child(shape)
	block.position = Vector3(0, 21, -8)
	rooms.arena_root.add_child(block)
	var enemies: Array[EnemyBase] = []
	for at: Vector3 in [Vector3(0, 20, -8), Vector3(0, 20, 8)]:
		var enemy: EnemyBase = rooms.summon(&"chaser", at)
		enemy.set_physics_process(false)
		enemy.global_position = at
		enemies.append(enemy)
	await tree().physics_frame
	await tree().physics_frame
	for look: int in int(StrayWatch.UNSEEN_LIMIT / StrayWatch.LOOK_EVERY) + 1:
		(rooms.get("_strays") as StrayWatch).tick(StrayWatch.LOOK_EVERY)
	check(enemies[0].global_position.y < 1.0, "the one in the block is down on the floor: %s" % enemies[0].global_position)
	eq(enemies[1].global_position, Vector3(0, 20, 8), "the one in plain sight stays where it is")
