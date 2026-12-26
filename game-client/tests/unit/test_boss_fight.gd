extends "res://tests/unit/run_case.gd"

# a boss in a real room, with the player in its way.


func _boss(id: StringName) -> BossBase:
	var brood: Brood = game.room_controller.brood
	brood.call("_bear_boss", id, game.player.global_position + Vector3(0, 0, 3), 1.0, 1.0, 1)
	var boss: BossBase = brood.get_node("Boss")
	boss.health.invulnerable = false
	return boss


func test_it_can_die_of_what_it_runs_into() -> void:
	await start()
	game.upgrade_manager.apply(UpgradeDefinitions.find(&"thorns"))
	game.player.set("_invuln_timer", 0.0)
	var before: int = game.player.health
	var boss: BossBase = _boss(&"titan")
	boss.health.current_health = 10
	boss.call("_begin_charge", 0.0, 30.0, 1.0, 5, 4.0, Color.WHITE)
	boss.call("_tick_charge", 0.016)
	check(game.player.health < before, "it got to the player")
	check(not boss.health.is_alive(), "and their hide gave back more than it had left")
