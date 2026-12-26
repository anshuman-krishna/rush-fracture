extends "res://tests/unit/run_case.gd"

# hold a key in an online run and see everybody: who they are, how they are
# and what they have done.


func _init() -> void:
	online = true


func after_each() -> void:
	Input.action_release("scoreboard")
	super()


func _look() -> PackedStringArray:
	Input.action_press("scoreboard")
	game.scoreboard.call("_process", 1.0)
	var out: PackedStringArray = []
	for cell: Label in game.scoreboard.get("_grid").get_children():
		out.append(cell.text)
	return out


func _guest_did(kills: int, damage: int, rooms: int, ping: int) -> void:
	_company.sender = GUEST
	game.standings.call("_rpc_standing", kills, damage, rooms, ping)
	_company.sender = 0


func test_it_is_there_while_the_key_is_held() -> void:
	await start()
	check(not game.scoreboard.visible, "not by itself")
	var seen: PackedStringArray = _look()
	check(game.scoreboard.visible, "while the key is held")
	eq(seen.size(), 15, "five columns: the heads, us and them")
	Input.action_release("scoreboard")
	game.scoreboard.call("_process", 0.1)
	check(not game.scoreboard.visible, "and gone again")


func test_what_the_others_have_done() -> void:
	await start()
	_net.names = {1: "magpie", GUEST: "boss"}
	_guest_did(12, 3456, 2, 48)
	game.game_mode.register_kill(1)
	var seen: PackedStringArray = _look()
	eq(Array(seen.slice(5, 10)), ["magpie (you)", "%d / %d" % [game.player.health, game.player.max_health], "1", "0", "host"], "us")
	eq(Array(seen.slice(10)), ["boss", seen[11], "12", "3\u00a0456", "48 ms"], "them")


func test_somebody_who_is_away_or_down() -> void:
	await start()
	_net.away[GUEST] = Time.get_ticks_msec()
	eq(_look()[11], "reconnecting")
	_net.away.erase(GUEST)
	for player: PlayerController in game.player_manager.get_all_players():
		player.is_dead = true
	eq(_look()[11], "down")


func test_numbers_nobody_has() -> void:
	await start()
	_guest_did(-5, 1 << 40, 1 << 40, -1)
	var theirs: GameModeManager.MatchScore = game.standings.of(GUEST)
	eq([theirs.enemy_kills, theirs.damage_dealt, theirs.rooms_cleared, game.standings.pings[GUEST]], [0, 100000000, 1000, 0])


func test_not_over_a_choice() -> void:
	await start()
	var panel: UiModal = game.pause_menu
	panel.call("_show")
	_look()
	check(not game.scoreboard.visible, "the pause menu is open")
	panel.call("_close_quietly")
