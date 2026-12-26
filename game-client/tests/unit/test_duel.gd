extends "res://tests/unit/run_case.gd"

# the duel that ends a versus match, seen by its host.

var _duel: PvPManager
var _winner: int = 0


func _init() -> void:
	online = true


func before_each() -> void:
	super()
	_duel = game.versus.pvp
	_duel.match_over.connect(func(id: int) -> void: _winner = id)


func _guest_hits(target: int, damage: int) -> void:
	_company.sender = GUEST
	_duel.call("_rpc_ask_for_hit", target, damage)
	_company.sender = 0


func test_a_guest_is_believed_about_their_own_hits() -> void:
	await start()
	_duel.start_pvp()
	_guest_hits(1, 50)
	eq(_duel.get_pvp_health(1), 150, "the host is hurt")
	eq(game.standings.of(GUEST).damage_dealt, 50, "and the guest is given the damage")
	_guest_hits(1, 0)
	_guest_hits(1, -50)
	_guest_hits(GUEST, 50)
	_guest_hits(99, 50)
	eq([_duel.get_pvp_health(1), _duel.get_pvp_health(GUEST)], [150, 200], "nobody is healed, and nobody hits themselves")
	eq(game.standings.of(GUEST).damage_dealt, 50, "or somebody who is not there")


func test_no_hit_is_worth_more_than_everything() -> void:
	await start()
	_guest_hits(1, 50)
	eq(game.standings.of(GUEST).damage_dealt, 0, "there is no duel yet")
	_duel.start_pvp()
	_guest_hits(1, 1 << 40)
	eq(game.standings.of(GUEST).damage_dealt, PvPManager.HEALTH, "one whole health bar")
	eq(_winner, GUEST, "which ends it")
	check(not _duel.is_active(), "for good")


func test_whoever_is_out_hits_nobody() -> void:
	await start()
	_duel.start_pvp()
	# a third one, so that it goes on without the guest
	(_duel.get("_health") as Dictionary)[99] = PvPManager.HEALTH
	_duel.call("_hit", GUEST, PvPManager.HEALTH, 1)
	eq(_winner, 0, "two are left")
	_guest_hits(1, 50)
	eq(_duel.get_pvp_health(1), PvPManager.HEALTH, "the guest is not one of them")
	eq(game.standings.of(1).pvp_kills, 1, "and that was the host")


func test_the_last_blow_of_the_gauntlet_is_dealt_in_full() -> void:
	_modes.set_mode(GameModeManager.GameMode.RACE)
	_modes.register_race_peer(1)
	_modes.race_rooms_before_encounter = 1
	await start()
	var rooms: RoomController = game.room_controller
	rooms.set("_spawn_in", -1.0)
	rooms.room_active = true
	# one that the room waits for, and one that was only summoned
	rooms.call("_spawn", &"tank", null)
	rooms.summon(&"swarmling", Vector3.ZERO)
	for enemy: EnemyBase in rooms.brood.living():
		enemy.global_position = Vector3(0, 0.15, 0)
		enemy.health.invulnerable = false
	eq(rooms.brood.living().size(), 2)
	game.combat.blast(Vector3.ZERO, 6.0, 9999.0)
	eq(game.standings.of(1).enemy_kills, 1, "the kill that ends it counts")
	check(not game.versus.in_duel, "nobody is taken away while the blow is dealt")
	await tree().process_frame
	await tree().process_frame
	check(game.versus.in_duel, "then it begins")
	eq(rooms.brood.get_child_count(), 0, "between the two of them alone")


func test_whoever_leaves_has_lost() -> void:
	await start()
	_duel.start_pvp()
	guest_leaves()
	eq(_winner, 1)
