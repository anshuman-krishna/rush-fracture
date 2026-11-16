class_name NetworkManager
extends Node

# manages multiplayer connections using godot high-level api.
#
# two ways to play together:
# - online: everyone connects out to the relay on the game's server
#   (RelayPeer). the host gets a room code from the server and the others
#   join with the code alone. nobody shares an ip address or opens a port.
# - local network: a direct ENet connection. the code picks the port and the
#   joiner types the host's address (the fallback when no server is set).

signal connection_succeeded
signal connection_failed
signal player_connected(peer_id: int)
signal player_disconnected(peer_id: int)
signal server_disconnected

enum State { OFFLINE, HOSTING, JOINING, CONNECTED }

const DEFAULT_PORT: int = 27015
const MAX_CLIENTS: int = 4
const CODE_LENGTH: int = 6

var state: State = State.OFFLINE
var local_peer_id: int = 0
var connected_peers: Array[int] = []
var room_code: String = ""
## true while the session runs through the relay
var via_relay: bool = false
## why the last connection attempt failed or the session ended, for the screen
var last_error: String = ""
var _relay: RelayPeer


func _debug_log(msg: String) -> void:
	if OS.is_debug_build():
		print(msg)


func is_ready() -> bool:
	return is_inside_tree() and get_tree() != null and get_tree().get_multiplayer() != null


func _get_mp() -> MultiplayerAPI:
	if not is_ready():
		push_error("multiplayer api not available")
		return null
	return get_tree().get_multiplayer()


func generate_room_code() -> String:
	var chars: String = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
	var code: String = ""
	for i in CODE_LENGTH:
		code += chars[randi() % chars.length()]
	return code


func code_to_port(code: String) -> int:
	# deterministic port from code so host and client resolve the same port
	var hash_val: int = 0
	for i in code.length():
		hash_val = hash_val * 31 + code.unicode_at(i)
	# port range 10000-60000
	return 10000 + (absi(hash_val) % 50000)


func host_game(port: int = -1) -> Error:
	var mp: MultiplayerAPI = _get_mp()
	if mp == null:
		push_error("multiplayer api is null — cannot host")
		return ERR_UNAVAILABLE

	# generate room code and derive port
	room_code = generate_room_code()
	if port < 0:
		port = code_to_port(room_code)

	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		push_error("enet create_server failed: %s" % error_string(err))
		room_code = ""
		return err

	mp.multiplayer_peer = peer

	if not mp.has_multiplayer_peer():
		push_error("multiplayer peer assignment failed after host")
		room_code = ""
		return ERR_UNAVAILABLE

	state = State.HOSTING
	local_peer_id = mp.get_unique_id()
	connected_peers = [local_peer_id]

	mp.peer_connected.connect(_on_peer_connected)
	mp.peer_disconnected.connect(_on_peer_disconnected)

	_debug_log("hosting with code %s on port %d — peer id: %d" % [room_code, port, local_peer_id])
	connection_succeeded.emit()
	return OK


func join_game(address: String, port: int = DEFAULT_PORT) -> Error:
	var mp: MultiplayerAPI = _get_mp()
	if mp == null:
		push_error("multiplayer api is null — cannot join")
		return ERR_UNAVAILABLE

	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: Error = peer.create_client(address, port)
	if err != OK:
		push_error("enet create_client failed: %s" % error_string(err))
		return err

	mp.multiplayer_peer = peer

	if not mp.has_multiplayer_peer():
		push_error("multiplayer peer assignment failed after join")
		return ERR_UNAVAILABLE

	state = State.JOINING

	mp.connected_to_server.connect(_on_connected_to_server)
	mp.connection_failed.connect(_on_connection_failed)
	mp.server_disconnected.connect(_on_server_disconnected)
	mp.peer_connected.connect(_on_peer_connected)
	mp.peer_disconnected.connect(_on_peer_disconnected)

	_debug_log("joining %s:%d" % [address, port])
	return OK


## hosts a room on the online server. the code arrives a moment later:
## connection_succeeded fires once it has (or connection_failed).
func host_online(server: String, key: String = "") -> Error:
	var mp: MultiplayerAPI = _get_mp()
	if mp == null:
		return ERR_UNAVAILABLE
	disconnect_game()
	var peer: RelayPeer = RelayPeer.new()
	var err: Error = peer.host(server, key)
	if err != OK:
		last_error = peer.last_reason
		return err
	_relay = peer
	via_relay = true
	last_error = ""
	peer.hosted.connect(_on_relay_hosted)
	peer.failed.connect(_on_relay_failed)
	peer.closed.connect(_on_relay_closed)
	mp.multiplayer_peer = peer
	state = State.JOINING
	mp.peer_connected.connect(_on_peer_connected)
	mp.peer_disconnected.connect(_on_peer_disconnected)
	_debug_log("hosting online through %s" % RelayPeer.relay_url(server))
	return OK


## joins a room on the online server with its code alone.
func join_online(server: String, code: String, key: String = "") -> Error:
	var mp: MultiplayerAPI = _get_mp()
	if mp == null:
		return ERR_UNAVAILABLE
	var clean: String = code.strip_edges().to_upper()
	if clean.length() != CODE_LENGTH:
		last_error = "enter the %d-character room code" % CODE_LENGTH
		return ERR_INVALID_PARAMETER
	disconnect_game()
	var peer: RelayPeer = RelayPeer.new()
	var err: Error = peer.join(server, key, clean)
	if err != OK:
		last_error = peer.last_reason
		return err
	_relay = peer
	via_relay = true
	last_error = ""
	room_code = clean
	peer.failed.connect(func(reason: String) -> void: last_error = reason)
	peer.closed.connect(func(reason: String) -> void: last_error = reason)
	mp.multiplayer_peer = peer
	state = State.JOINING
	mp.connected_to_server.connect(_on_connected_to_server)
	mp.connection_failed.connect(_on_connection_failed)
	mp.server_disconnected.connect(_on_server_disconnected)
	mp.peer_connected.connect(_on_peer_connected)
	mp.peer_disconnected.connect(_on_peer_disconnected)
	_debug_log("joining room %s online" % clean)
	return OK


func _on_relay_hosted(code: String) -> void:
	var mp: MultiplayerAPI = _get_mp()
	room_code = code
	state = State.HOSTING
	local_peer_id = mp.get_unique_id() if mp else 1
	connected_peers = [local_peer_id]
	_debug_log("hosting online with code %s" % code)
	connection_succeeded.emit()


func _on_relay_failed(reason: String) -> void:
	last_error = reason
	var mp: MultiplayerAPI = _get_mp()
	if mp:
		mp.multiplayer_peer = null
	state = State.OFFLINE
	room_code = ""
	via_relay = false
	_relay = null
	_disconnect_signals()
	connection_failed.emit()


## the host lost the server: everyone in the room is gone with it.
func _on_relay_closed(reason: String) -> void:
	if state != State.HOSTING:
		return
	last_error = reason
	var mp: MultiplayerAPI = _get_mp()
	if mp:
		mp.multiplayer_peer = null
	state = State.OFFLINE
	local_peer_id = 0
	connected_peers.clear()
	room_code = ""
	via_relay = false
	_relay = null
	_disconnect_signals()
	server_disconnected.emit()


func join_by_code(code: String, address: String = "127.0.0.1") -> Error:
	room_code = code.strip_edges().to_upper()
	if room_code.length() != CODE_LENGTH:
		push_error("invalid room code: %s" % room_code)
		return ERR_INVALID_PARAMETER
	var port: int = code_to_port(room_code)
	_debug_log("joining room %s → %s:%d" % [room_code, address, port])
	return join_game(address, port)


func disconnect_game() -> void:
	if state == State.OFFLINE:
		return

	var mp: MultiplayerAPI = _get_mp()
	if mp:
		if mp.multiplayer_peer:
			mp.multiplayer_peer.close()
		mp.multiplayer_peer = null
	state = State.OFFLINE
	local_peer_id = 0
	connected_peers.clear()
	room_code = ""
	via_relay = false
	_relay = null

	_disconnect_signals()
	_debug_log("disconnected")


func is_host() -> bool:
	return state == State.HOSTING


func is_online() -> bool:
	return state == State.HOSTING or state == State.CONNECTED


func is_local_authority(peer_id: int) -> bool:
	return peer_id == local_peer_id


var estimated_ping_ms: float = 0.0
var _ping_send_time: float = 0.0
var _ping_timer: float = 0.0

const PING_INTERVAL: float = 1.0


func _process(delta: float) -> void:
	if not is_online():
		return
	_ping_timer -= delta
	if _ping_timer <= 0:
		_ping_timer = PING_INTERVAL
		_send_ping()


func _send_ping() -> void:
	if not is_online() or not is_ready():
		return
	_ping_send_time = Time.get_ticks_msec()
	if is_host():
		_rpc_ping.rpc()
	else:
		_rpc_ping.rpc_id(1)


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_ping() -> void:
	var mp: MultiplayerAPI = _get_mp()
	if not mp:
		return
	var sender: int = mp.get_remote_sender_id()
	_rpc_pong.rpc_id(sender)


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_pong() -> void:
	estimated_ping_ms = Time.get_ticks_msec() - _ping_send_time


func get_state_name() -> String:
	return ["offline", "hosting", "joining", "connected"][state]


func _on_connected_to_server() -> void:
	var mp: MultiplayerAPI = _get_mp()
	if not mp:
		return
	state = State.CONNECTED
	local_peer_id = mp.get_unique_id()
	connected_peers.append(local_peer_id)
	_debug_log("connected as peer %d" % local_peer_id)
	connection_succeeded.emit()


func _on_connection_failed() -> void:
	if _relay and last_error.is_empty():
		last_error = _relay.last_reason
	via_relay = false
	_relay = null
	state = State.OFFLINE
	local_peer_id = 0
	room_code = ""
	_debug_log("connection failed")
	connection_failed.emit()
	_disconnect_signals()


func _on_server_disconnected() -> void:
	if _relay and last_error.is_empty():
		last_error = _relay.last_reason
	via_relay = false
	_relay = null
	state = State.OFFLINE
	local_peer_id = 0
	connected_peers.clear()
	room_code = ""
	_debug_log("server disconnected")
	server_disconnected.emit()
	_disconnect_signals()


func _on_peer_connected(id: int) -> void:
	if id not in connected_peers:
		connected_peers.append(id)
	_debug_log("peer connected: %d" % id)
	player_connected.emit(id)


func _on_peer_disconnected(id: int) -> void:
	connected_peers.erase(id)
	_debug_log("peer disconnected: %d" % id)
	player_disconnected.emit(id)


func _disconnect_signals() -> void:
	if not is_inside_tree():
		return
	var mp: MultiplayerAPI = _get_mp()
	if not mp:
		return
	if mp.connected_to_server.is_connected(_on_connected_to_server):
		mp.connected_to_server.disconnect(_on_connected_to_server)
	if mp.connection_failed.is_connected(_on_connection_failed):
		mp.connection_failed.disconnect(_on_connection_failed)
	if mp.server_disconnected.is_connected(_on_server_disconnected):
		mp.server_disconnected.disconnect(_on_server_disconnected)
	if mp.peer_connected.is_connected(_on_peer_connected):
		mp.peer_connected.disconnect(_on_peer_connected)
	if mp.peer_disconnected.is_connected(_on_peer_disconnected):
		mp.peer_disconnected.disconnect(_on_peer_disconnected)


# --- starting a match together ---------------------------------------------------

signal match_starting(coop_mode: int, run_mode: String, ascension: int, seed_value: int)

const GAME_SCENE: String = "res://scenes/main.tscn"


## host only: tells every client which mode was picked and to load the run
## scene, then loads it here too.
func start_match(coop_mode: int, run_mode: String, ascension: int, seed_value: int, difficulty: String = "standard") -> void:
	if not is_host():
		return
	# nobody can join a match that is already under way
	var mp: MultiplayerAPI = _get_mp()
	if mp and mp.multiplayer_peer:
		mp.multiplayer_peer.refuse_new_connections = true
	_rpc_start_match.rpc(coop_mode, run_mode, ascension, seed_value, difficulty)
	_load_match(coop_mode, run_mode, ascension, seed_value, difficulty)


@rpc("authority", "call_remote", "reliable")
func _rpc_start_match(coop_mode: int, run_mode: String, ascension: int, seed_value: int, difficulty: String) -> void:
	_load_match(coop_mode, run_mode, ascension, seed_value, difficulty)


func _load_match(coop_mode: int, run_mode: String, ascension: int, seed_value: int, difficulty: String) -> void:
	var modes: GameModeManager = get_node_or_null("/root/GameModeManager") as GameModeManager
	if modes:
		modes.set_mode(clampi(coop_mode, 0, GameModeManager.GameMode.size() - 1) as GameModeManager.GameMode)
		modes.run_mode = StringName(run_mode)
		modes.ascension = clampi(ascension, 0, MetaProgression.MAX_ASCENSION)
		modes.custom_seed = seed_value
		modes.difficulty = Difficulty.valid(difficulty)
	match_starting.emit(coop_mode, run_mode, ascension, seed_value)
	var err: Error = get_tree().change_scene_to_file(GAME_SCENE)
	if err != OK:
		push_error("failed to load the run scene: %s" % error_string(err))
