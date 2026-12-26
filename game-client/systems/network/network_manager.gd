class_name NetworkManager
extends Node

# who is in the game with us, over one of two kinds of connection:
# - online: through the relay on the game's server (RelayPeer). the server
#   gives the room its code, and nobody shares an address or opens a port.
# - on one network: straight to the host over ENet. the code says which port,
#   and whoever joins types the host's address.

signal connection_succeeded
signal connection_failed
signal player_connected(peer_id: int)
signal player_disconnected(peer_id: int)
## the session ended under us
signal server_disconnected
## a connection broke or came back, ours or somebody else's
signal line_changed
signal names_changed
signal match_starting(coop_mode: int, run_mode: String, ascension: int, seed_value: int)

enum State { OFFLINE, HOSTING, JOINING, CONNECTED }

const GAME_SCENE: String = "res://scenes/main.tscn"
const MAX_CLIENTS: int = 4
const CODE_LENGTH: int = 6
const CODE_LETTERS: String = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const PING_INTERVAL: float = 1.0

var state: State = State.OFFLINE
var local_peer_id: int = 0
var connected_peers: Array[int] = []
var room_code: String = ""
## true while the session runs through the relay
var via_relay: bool = false
## why the last attempt failed or the last session ended, as a sentence
var last_error: String = ""
## what everyone is called, by peer id. the host gives them out
var names: Dictionary = {}
## the others whose connection is down right now and may come back, and the
## tick when it broke
var away: Dictionary = {}
var estimated_ping_ms: float = 0.0

var _relay: RelayPeer
var _my_name: String = ""
## one network: the host turned us away, and said why
var _refused_why: String = ""
var _ping_send_time: float = 0.0
var _heard_ms: int = 0
var _ping_timer: float = 0.0
## goes up with every session, so a late answer can tell its own is over
var _session: int = 0


func _ready() -> void:
	# a connection does not stop because the game is paused
	process_mode = Node.PROCESS_MODE_ALWAYS
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_host)
	multiplayer.connection_failed.connect(_on_lan_ended.bind("lan_unreachable"))
	multiplayer.server_disconnected.connect(_on_lan_ended.bind("lan_lost"))


func _exit_tree() -> void:
	disconnect_game()


func _debug_log(msg: String) -> void:
	if OS.is_debug_build():
		print(msg)


func is_host() -> bool:
	return state == State.HOSTING


func is_online() -> bool:
	return state == State.HOSTING or state == State.CONNECTED


## our own connection is down, and may come back.
func is_line_down() -> bool:
	return _relay != null and _relay.is_line_down()


## how long a connection that is down has left to come back, ours or another's.
func seconds_left(peer_id: int = local_peer_id) -> int:
	if peer_id == local_peer_id:
		return _relay.seconds_left() if _relay else 0
	var gone_for: int = Time.get_ticks_msec() - int(away.get(peer_id, 0))
	return maxi(0, ceili((RelayPeer.GRACE_MS - gone_for) / 1000.0))


## seconds since anybody answered. they are asked once a second
func quiet_for() -> float:
	return (Time.get_ticks_msec() - _heard_ms) / 1000.0 if connected_peers.size() > 1 else 0.0


func name_of(peer_id: int) -> String:
	return names.get(peer_id, Words.of("player"))


# --- coming and going -------------------------------------------------------------

static func code_to_port(code: String) -> int:
	# host and client work out the same port from the code
	var hash_val: int = 0
	for i: int in code.length():
		hash_val = hash_val * 31 + code.unicode_at(i)
	return 10000 + (absi(hash_val) % 50000)


static func random_code() -> String:
	var out: String = ""
	for i: int in CODE_LENGTH:
		out += CODE_LETTERS[randi() % CODE_LETTERS.length()]
	return out


static func clean_code(typed: String) -> String:
	var out: String = ""
	for letter: String in typed.to_upper():
		if CODE_LETTERS.contains(letter):
			out += letter
	return out.left(CODE_LENGTH)


func host_game(my_name: String = "", code: String = random_code()) -> Error:
	disconnect_game()
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(code_to_port(code), MAX_CLIENTS)
	if err != OK:
		return err
	_begin(peer, my_name)
	_now_hosting(code)
	return OK


func join_by_code(code: String, address: String = "127.0.0.1", my_name: String = "") -> Error:
	disconnect_game()
	var clean: String = clean_code(code)
	if clean.length() != CODE_LENGTH:
		return ERR_INVALID_PARAMETER
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: Error = peer.create_client(address, code_to_port(clean))
	if err != OK:
		return err
	_begin(peer, my_name)
	room_code = clean
	return OK


## opens a room on the server. connection_succeeded fires once it has a code.
func host_online(server: ServerAddress, public: bool = false, about: Dictionary = {}) -> Error:
	disconnect_game()
	_dial(server, func(peer: RelayPeer) -> Error: return peer.host(server, public, about))
	return OK


## joins a room on the server with its code alone.
func join_online(server: ServerAddress, code: String) -> Error:
	disconnect_game()
	var clean: String = clean_code(code)
	if clean.length() != CODE_LENGTH:
		return ERR_INVALID_PARAMETER
	_dial(server, func(peer: RelayPeer) -> Error: return peer.join(server, clean))
	room_code = clean
	return OK


## a websocket that does not open says nothing about why, so the server is
## asked the plain way first. what a relay answers to that is bad_request.
func _dial(server: ServerAddress, begin: Callable) -> void:
	state = State.JOINING
	via_relay = true
	var session: int = _session
	var reply: ServerClient.Reply = await ServerClient.ask(server, HTTPClient.METHOD_GET, "/relay")
	if session != _session:
		return
	if reply.why != "bad_request":
		_over(reply.why if not reply.ok else "not_a_server")
		return
	var peer: RelayPeer = _new_relay()
	if begin.call(peer) == OK:
		_begin(peer, server.name)
	else:
		_over("bad_address")


## host, online: what the list of open rooms says of ours, or its place out of it.
func advertise(public: bool, about: Dictionary) -> void:
	if _relay and is_host():
		_relay.advertise(public, about)


func disconnect_game() -> void:
	if state != State.OFFLINE:
		_debug_log("disconnected")
	_reset()


func _new_relay() -> RelayPeer:
	var peer: RelayPeer = RelayPeer.new()
	peer.entered.connect(_on_relay_entered)
	# deferred: it comes from inside the peer's own poll, and what follows
	# lets go of the peer
	peer.ended.connect(_on_ended.bind(_session), CONNECT_DEFERRED)
	peer.line_broke.connect(line_changed.emit)
	peer.line_mended.connect(line_changed.emit)
	peer.peer_away.connect(_set_away.bind(true))
	peer.peer_back.connect(_set_away.bind(false))
	return peer


func _begin(peer: MultiplayerPeer, my_name: String) -> void:
	_relay = peer as RelayPeer
	via_relay = _relay != null
	_my_name = OnlineAccount.clean_name(my_name)
	last_error = ""
	state = State.JOINING
	multiplayer.multiplayer_peer = peer


func _now_hosting(code: String) -> void:
	room_code = code
	state = State.HOSTING
	local_peer_id = 1
	connected_peers = [1]
	names = {1: _free_name(_my_name)}
	_debug_log("hosting %s with code %s" % ["online" if via_relay else "on this network", code])
	connection_succeeded.emit()


func _on_connected_to_host() -> void:
	if state != State.JOINING:
		return
	state = State.CONNECTED
	local_peer_id = multiplayer.get_unique_id()
	if local_peer_id not in connected_peers:
		connected_peers.append(local_peer_id)
	_debug_log("connected as peer %d" % local_peer_id)
	if not via_relay:
		_rpc_introduce.rpc_id(1, _my_name, RelayPeer.game_version())
	connection_succeeded.emit()


func _on_lan_ended(why: String) -> void:
	# the relay says more than the engine does, and says it itself
	if not via_relay:
		_on_ended.call_deferred(_refused_why if not _refused_why.is_empty() else why, _session)


func _on_relay_entered() -> void:
	if _relay.is_hosting():
		_now_hosting(_relay.room_code)


func _on_ended(why: String, session: int) -> void:
	if session == _session:
		_over("no_relay" if why == "unreachable" else why)


## the session ended, and not because we wanted it to.
func _over(why: String) -> void:
	var was: State = state
	if was == State.OFFLINE:
		return
	last_error = OnlineWords.say(why)
	_debug_log("session over: %s" % why)
	_reset()
	if was == State.JOINING:
		connection_failed.emit()
	else:
		server_disconnected.emit()


func _reset() -> void:
	_session += 1
	state = State.OFFLINE
	_relay = null
	via_relay = false
	local_peer_id = 0
	connected_peers.clear()
	names.clear()
	away.clear()
	room_code = ""
	_refused_why = ""
	var peer: MultiplayerPeer = multiplayer.multiplayer_peer if is_inside_tree() else null
	if peer and not peer is OfflineMultiplayerPeer:
		peer.close()
		multiplayer.multiplayer_peer = null


# --- the others -------------------------------------------------------------------

func _on_peer_connected(id: int) -> void:
	if id not in connected_peers:
		connected_peers.append(id)
	_heard_ms = Time.get_ticks_msec()
	_debug_log("peer connected: %d" % id)
	if is_host():
		names[id] = _free_name(_relay.names.get(id, "") if _relay else "")
		_share_names()
		for gone: int in away:
			_rpc_away.rpc_id(id, gone, true)
	player_connected.emit(id)


func _on_peer_disconnected(id: int) -> void:
	connected_peers.erase(id)
	var was_away: bool = away.erase(id)
	_debug_log("peer disconnected: %d" % id)
	player_disconnected.emit(id)
	names.erase(id)
	if was_away:
		line_changed.emit()


func _set_away(id: int, gone: bool) -> void:
	if gone:
		away[id] = Time.get_ticks_msec()
	else:
		away.erase(id)
	if is_host():
		_rpc_away.rpc(id, gone)
	line_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _rpc_away(id: int, gone: bool) -> void:
	# somebody who was away hears about it too, once they are back
	if id != local_peer_id and id != 1:
		_set_away(id, gone)


# --- names ------------------------------------------------------------------------

# online the relay says who has proven which name. on one network everybody
# just says what they are called, and the host makes sure no two are the same.

@rpc("any_peer", "call_remote", "reliable")
func _rpc_introduce(their_name: String, version: String) -> void:
	if not is_host() or via_relay:
		return
	var id: int = multiplayer.get_remote_sender_id()
	if version != RelayPeer.game_version():
		_rpc_refuse.rpc_id(id, "version " + RelayPeer.game_version())
		return
	names.erase(id)
	names[id] = _free_name(their_name)
	_share_names()


@rpc("authority", "call_remote", "reliable")
func _rpc_refuse(why: String) -> void:
	_refused_why = why
	_on_lan_ended(why)


## the name, or "player 3" for want of one, that nobody else here has.
func _free_name(wanted: String) -> String:
	var base: String = OnlineAccount.clean_name(wanted)
	var number: int = 1
	var out: String = base
	if base.is_empty():
		base = Words.of("player")
		number = names.size() + 1
		out = "%s %d" % [base, number]
	while names.values().has(out):
		number += 1
		out = "%s %d" % [base, number]
	return out


func _share_names() -> void:
	_rpc_names.rpc(names)
	names_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _rpc_names(given: Dictionary) -> void:
	names.clear()
	for id: Variant in given:
		if id is int and given[id] is String and names.size() <= MAX_CLIENTS:
			names[id] = OnlineAccount.clean_name(given[id])
	# the server knows better than the host who the host is
	if via_relay:
		var proven: String = OnlineAccount.clean_name(_relay.names.get(1, ""))
		names[1] = proven if not proven.is_empty() else Words.of("player 1")
	names_changed.emit()


# --- ping -------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not is_online():
		return
	_ping_timer -= delta
	if _ping_timer <= 0.0:
		_ping_timer = PING_INTERVAL
		_ping_send_time = Time.get_ticks_msec()
		if is_host():
			_rpc_ping.rpc()
		else:
			_rpc_ping.rpc_id(1)


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_ping() -> void:
	_heard_ms = Time.get_ticks_msec()
	_rpc_pong.rpc_id(multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_pong() -> void:
	_heard_ms = Time.get_ticks_msec()
	estimated_ping_ms = _heard_ms - _ping_send_time


# --- starting a match together ------------------------------------------------------

## host only: tells every client which mode was picked and to load the run
## scene, then loads it here too.
func start_match(coop_mode: int, run_mode: String, ascension: int, seed_value: int, difficulty: String = "standard") -> void:
	if not is_host():
		return
	# nobody can join a match that is already under way
	multiplayer.multiplayer_peer.refuse_new_connections = true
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
