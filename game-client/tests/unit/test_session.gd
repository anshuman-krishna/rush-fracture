extends "res://tests/unit/test_case.gd"

# playing together: what everyone is called, and how a room code is read.

var _net: NetworkManager
var _line: RelayPeer


func before_each() -> void:
	_net = NetworkManager.new()
	tree().root.add_child(_net)
	# it would ask the others whether they are there
	_net.set_process(false)
	_line = RelayPeer.new()


func after_each() -> void:
	_net.free()


## peer 7, playing with the host and peer 9
func _playing() -> void:
	_net.state = NetworkManager.State.CONNECTED
	_net.set("_relay", _line)
	_net.local_peer_id = 7
	_net.connected_peers = [1, 7, 9]
	_net.names = {1: "magpie", 7: "rook", 9: "wren"}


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
