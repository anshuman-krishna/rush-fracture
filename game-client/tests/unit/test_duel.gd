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


func test_whoever_leaves_has_lost() -> void:
	await start()
	_duel.start_pvp()
	guest_leaves()
	eq(_winner, 1)
