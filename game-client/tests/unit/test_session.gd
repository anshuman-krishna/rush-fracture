extends "res://tests/unit/test_case.gd"

# playing together: what everyone is called, who a broken connection stops,
# and what happens to the body of somebody who is away.

var _net: NetworkManager
var _line: FakeLine
var _in_duel: bool = false


class FakeLine extends RelayPeer:
	var down: bool = false

	func is_line_down() -> bool:
		return down

	func _poll() -> void:
		pass

	func _close() -> void:
		pass


func before_each() -> void:
	_net = NetworkManager.new()
	tree().root.add_child(_net)
	# it would ask the others whether they are there
	_net.set_process(false)
	_line = FakeLine.new()


func after_each() -> void:
	_net.free()
	tree().paused = false


## peer 7, playing with the host and peer 9
func _playing() -> void:
	_net.state = NetworkManager.State.CONNECTED
	_net.set("_relay", _line)
	_net.local_peer_id = 7
	_net.connected_peers = [1, 7, 9]
	_net.names = {1: "magpie", 7: "rook", 9: "wren"}


func _is_gone(id: int) -> void:
	_net.away[id] = Time.get_ticks_msec()
	_net.line_changed.emit()


func _is_back(id: int) -> void:
	_net.away.erase(id)
	_net.line_changed.emit()


func _frames() -> void:
	for i: int in 2:
		await tree().process_frame


func test_no_two_are_called_the_same() -> void:
	var given: PackedStringArray = PackedStringArray()
	for wanted: String in ["rook", "rook", "", "rook 2", "  ", "player 3"]:
		var got: String = _net.call("_free_name", wanted)
		_net.names[given.size() + 1] = got
		given.append(got)
	eq(given, PackedStringArray(["rook", "rook 2", "player 3", "rook 2 2", "player 5", "player 3 2"]), "names")


func test_the_host_cannot_say_who_the_host_is() -> void:
	_playing()
	_net.via_relay = true
	_line.names[1] = "magpie"
	_net.call("_rpc_names", {1: "somebody famous", 7: "rook", 9: "line\nbreak", "x": "y", 10: 5})
	eq(_net.names, {1: "magpie", 7: "rook", 9: "linebreak"}, "the server knows better, and names stay names")


func test_a_code_is_read_however_it_was_typed() -> void:
	eq(NetworkManager.clean_code(" k7q-2mx\n"), "K7Q2MX", "typed")
	eq(NetworkManager.clean_code("0O1IK"), "K", "what a code never has is left out")
	for i: int in 20:
		var code: String = NetworkManager.random_code()
		eq(NetworkManager.clean_code(code), code, "a code is its own clean version")
		var port: int = NetworkManager.code_to_port(code)
		check(port >= 10000 and port < 60000, "%s leads to a port: %d" % [code, port])


func test_who_everyone_waits_for() -> void:
	_playing()
	var hold: ConnectionHold = ConnectionHold.new(_net, func() -> bool: return _in_duel)
	tree().root.add_child(hold)
	await _frames()
	check(not tree().paused and not hold.is_open(), "everybody is there")

	_is_gone(9)
	await _frames()
	check(not tree().paused, "another player is gone, and the others play on")
	_in_duel = true
	await _frames()
	check(tree().paused and hold.is_open(), "but a duel waits for both")
	check((hold.get("_who") as Label).text.contains("wren"), "and says for whom")
	check((hold.get("_countdown") as Label).text.to_int() > 40, "and how long")
	_is_back(9)
	await _frames()
	check(not tree().paused and not hold.is_open(), "it goes on when they are back")
	_in_duel = false

	_is_gone(1)
	await _frames()
	check(tree().paused and (hold.get("_who") as Label).text.contains("magpie"), "nothing goes on without the host")
	_is_back(1)
	_line.down = true
	await _frames()
	check(tree().paused and (hold.get("_who") as Label).text.contains("your connection"), "or without us")
	tree().paused = false
	await _frames()
	check(tree().paused, "closing the pause menu does not end the wait")
	hold.enabled = false
	await _frames()
	check(not tree().paused and not hold.is_open(), "the summary waits for nobody")
	hold.queue_free()


func test_the_fallen_wait_for_the_hosts_own_to_fall() -> void:
	_line.set("_unique_id", 7)
	_line.set("_status", MultiplayerPeer.CONNECTION_CONNECTED)
	tree().get_multiplayer().multiplayer_peer = _line
	for enemy: EnemyBase in [EnemyTypes.create(&"swarmling", 1.0), BossDefs.create(&"warden")]:
		tree().root.add_child(enemy)
		var before: Array[Tween] = tree().get_processed_tweens()
		enemy.health.kill()
		for tw: Tween in tree().get_processed_tweens():
			if not tw in before:
				tw.custom_step(1.6)
		check(not enemy.visible, "%s has fallen here" % enemy.display_name)
		check(not enemy.is_queued_for_deletion(), "the host may still send where it is")
		enemy.free()
	tree().get_multiplayer().multiplayer_peer = OfflineMultiplayerPeer.new()


func test_a_player_who_is_away_is_out_of_reach() -> void:
	var players: PlayerManager = PlayerManager.new()
	Game.register(null, players, null, null, null, null, null, null)
	var player: PlayerController = (load("res://scenes/player.tscn") as PackedScene).instantiate()
	tree().root.add_child(player)
	eq(players.get_nearest_player(Vector3.ZERO), player, "there to be shot at")
	player.set_away(true)
	eq(players.get_all_players().size(), 0, "nobody to aim for")
	check(not player.is_in_group("player") and player.collision_layer == 0, "nothing to hit")
	player.take_damage(50)
	eq(player.health, player.max_health, "and nothing hurts")
	player.set_away(false)
	eq(players.get_nearest_player(Vector3.ZERO), player, "back in the game")
	check(player.is_in_group("player") and player.collision_layer == Layers.PLAYER, "in every way")
	player.free()
	Game.clear()
	players.free()
