class_name RelayPeer
extends MultiplayerPeerExtension

# online play without sharing an address: everyone connects out to the relay
# on the game's server, which carries the packets between the host and the
# others by room code. what goes over the wire is described in
# backend/internal/relay/protocol.go. to the rest of the game this is an
# ordinary multiplayer peer: the host is peer 1, and the others only ever
# talk to the host.
#
# a broken connection is not the end of a game. whatever has to arrive is
# numbered and kept until the server has it, and a new connection takes the
# same seat and picks up where the old one stopped. the engine never notices;
# whoever listens to line_broke and line_mended can tell the player.
#
# everything shares one tcp stream, so "unreliable" packets arrive in order
# too. when more is waiting than the line can carry, or it is down, they are
# dropped: a position from a second ago is no use to anyone.

## the room is open, or we are in it. room_code, names and the id are known
signal entered
## it is over, or never began. OnlineWords has the sentence for each reason
signal ended(why: String)
signal line_broke
signal line_mended
## somebody else's line. 1 is the host's, as the players see it
signal peer_away(id: int)
signal peer_back(id: int)

const PROTOCOL: int = 2
const HEADER: int = 10
const MAX_PAYLOAD: int = 64 * 1024 - HEADER
const HELLO_TIMEOUT_MS: int = 10000
const RESUME_TIMEOUT_MS: int = 5000
## both sides send something this often, however quiet the game is
const BEAT_MS: int = 3000
const SILENCE_MS: int = 8000
## how long the server keeps a seat for somebody who dropped out
const GRACE_MS: int = 45000
const RETRY_MS: int = 1500
const ACK_EVERY: int = 256
## what may wait for an ack: less than the server takes at once, which is
## less for the others than for the host
const MAX_KEPT_BYTES: int = 1 << 20
const MAX_KEPT_COUNT: int = 6000
const MAX_KEPT_BYTES_AS_GUEST: int = 256 << 10
const MAX_KEPT_COUNT_AS_GUEST: int = 2000
## bytes waiting to go out before unreliable packets are dropped
const CROWDED: int = 32 * 1024

enum Line { GREETING, OPEN, BROKEN }

var room_code: String = ""
## the names people have proven to the server, by peer id
var names: Dictionary = {}

var _ws: WebSocketPeer
var _url: String = ""
var _headers: PackedStringArray = PackedStringArray()
var _greeting: Dictionary = {}
var _pass: String = ""
var _line: Line = Line.GREETING
var _greeted: bool = false
var _dialed_ms: int = 0
var _heard_ms: int = 0
var _beat_ms: int = 0
var _broke_ms: int = 0
var _retry_ms: int = 0

# what has to arrive, both ways, counted from 1
var _sent: int = 0
var _got: int = 0
var _told: int = 0
var _kept: Array = []
var _kept_bytes: int = 0
## what went wrong while sending. seen to in the next poll, since the engine
## is in the middle of something when it sends
var _overrun: bool = false

var _hosting: bool = false
var _status: MultiplayerPeer.ConnectionStatus = MultiplayerPeer.CONNECTION_DISCONNECTED
var _unique_id: int = 0
var _peers: Dictionary = {}
var _target: int = 0
var _mode: MultiplayerPeer.TransferMode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _channel: int = 0
var _refusing: bool = false
# incoming packets: [from, mode, channel, payload]
var _queue: Array = []
## who has left, for as long as something they sent before is in the queue
var _left: Array[int] = []


## opens a room. `about` is what the public list says of it, when it is public.
func host(server: ServerAddress, public: bool = false, about: Dictionary = {}) -> Error:
	_hosting = true
	_greeting = {"op": "host", "public": public}
	if not about.is_empty():
		_greeting["about"] = about
	return _open(server)


## joins the room with this code. with the pass of an earlier seat in it, also
## after its game has started.
func join(server: ServerAddress, code: String, old_pass: String = "") -> Error:
	_hosting = false
	_greeting = {"op": "join", "code": code}
	if not old_pass.is_empty():
		_greeting["pass"] = old_pass
	return _open(server)


## the host's line in the list of public rooms, or its place out of it.
func advertise(public: bool, about: Dictionary) -> void:
	if _hosting and _status == MultiplayerPeer.CONNECTION_CONNECTED:
		_ask({"op": "about", "public": public, "about": about})


## proof of having been in the room, to get back in with later.
func seat_pass() -> String:
	return _pass


func is_hosting() -> bool:
	return _hosting


func is_line_down() -> bool:
	return _status == MultiplayerPeer.CONNECTION_CONNECTED and _line != Line.OPEN


## seconds until the server gives our seat away
func seconds_left() -> int:
	return maxi(0, ceili((GRACE_MS - (Time.get_ticks_msec() - _broke_ms)) / 1000.0))


func _open(server: ServerAddress) -> Error:
	_url = server.websocket("/relay")
	_headers = server.headers()
	_greeting["v"] = PROTOCOL
	_greeting["game"] = game_version()
	var err: Error = _dial()
	if err == OK:
		_status = MultiplayerPeer.CONNECTION_CONNECTING
	return err


static func game_version() -> String:
	return String(ProjectSettings.get_setting("application/config/version", ""))


# --- the line -------------------------------------------------------------------

func _dial() -> Error:
	_ws = WebSocketPeer.new()
	_ws.outbound_buffer_size = 2 << 20
	# room for everything a seat may have missed
	_ws.inbound_buffer_size = 4 << 20
	_ws.max_queued_packets = 16384
	_ws.handshake_headers = _headers
	_line = Line.GREETING
	_greeted = false
	_dialed_ms = Time.get_ticks_msec()
	return _ws.connect_to_url(_url)


func _poll() -> void:
	if _status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	if _overrun:
		_end("lost")
		return
	if _queue.is_empty():
		for id: int in _left.duplicate():
			_left.erase(id)
			peer_disconnected.emit(id)
	var now: int = Time.get_ticks_msec()
	if _line == Line.BROKEN:
		if now - _broke_ms > GRACE_MS:
			_end("lost")
		elif now >= _retry_ms and _dial() != OK:
			_break()
		return

	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _greeted:
				_greeted = true
				_ws.send_text(JSON.stringify(_greeting))
			_read(now)
		WebSocketPeer.STATE_CLOSED:
			# the server always says why. without a reason it broke
			var why: String = _ws.get_close_reason()
			if _ws.get_close_code() != 1000 or why.is_empty():
				_break()
			elif _queue.is_empty():
				_end(why)
			return

	if _status == MultiplayerPeer.CONNECTION_DISCONNECTED or _line == Line.BROKEN:
		return
	if _line == Line.GREETING:
		if now - _dialed_ms > (HELLO_TIMEOUT_MS if _broke_ms == 0 else RESUME_TIMEOUT_MS):
			_break()
	elif now - _heard_ms > SILENCE_MS:
		_break()
	elif now - _beat_ms >= BEAT_MS or _got - _told >= ACK_EVERY:
		_beat_ms = now
		_told = _got
		_ws.send_text(JSON.stringify({"op": "ack", "got": _got}))


func _read(now: int) -> void:
	while _line != Line.BROKEN and _ws.get_available_packet_count() > 0:
		_heard_ms = now
		var raw: PackedByteArray = _ws.get_packet()
		var made_sense: bool = _on_text(raw.get_string_from_utf8()) if _ws.was_string_packet() else _on_packet(raw)
		if not made_sense:
			_break()
		if _status == MultiplayerPeer.CONNECTION_DISCONNECTED:
			return


## the connection is gone. with a seat in a room it is worth trying again.
func _break() -> void:
	_ws.close(-1)
	if _status == MultiplayerPeer.CONNECTION_CONNECTING:
		_end("unreachable")
		return
	var now: int = Time.get_ticks_msec()
	_retry_ms = now + RETRY_MS
	var first: bool = _broke_ms == 0
	if first:
		_broke_ms = now
		_retry_ms = now
		_greeting = {"op": "resume", "v": PROTOCOL, "code": room_code, "pass": _pass}
	_greeting["got"] = _got
	_line = Line.BROKEN
	if first:
		line_broke.emit()


func _end(why: String) -> void:
	if _status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	_ws.close(-1)
	for id: int in _left + _peers.keys():
		peer_disconnected.emit(id)
	_peers.clear()
	_left.clear()
	_queue.clear()
	_kept.clear()
	ended.emit(why)


## leaves for good: the server gives the seat away at once.
func _close() -> void:
	if _status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	_ws.close(1000)
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	_peers.clear()
	_queue.clear()
	_kept.clear()


# --- what has to arrive -----------------------------------------------------------

## the number for the next message that has to arrive.
func _number() -> int:
	_sent += 1
	return _sent


func _send(message: Variant) -> void:
	if message is String:
		_ws.send_text(message)
	else:
		_ws.send(message, WebSocketPeer.WRITE_MODE_BINARY)


func _send_and_keep(message: Variant) -> void:
	_kept.append(message)
	_kept_bytes += _size(message)
	if _kept_bytes > (MAX_KEPT_BYTES if _hosting else MAX_KEPT_BYTES_AS_GUEST) \
			or _kept.size() > (MAX_KEPT_COUNT if _hosting else MAX_KEPT_COUNT_AS_GUEST):
		_overrun = true
	elif _line == Line.OPEN:
		_send(message)


func _size(message: Variant) -> int:
	return (message as String).length() if message is String else (message as PackedByteArray).size()


## something the host wants from the server.
func _ask(request: Dictionary) -> void:
	request["n"] = _number()
	_send_and_keep(JSON.stringify(request))


## the server has everything up to `got`. false when that cannot be.
func _acknowledged(got: int) -> bool:
	var done: int = got - (_sent - _kept.size())
	if done < 0 or done > _kept.size():
		return false
	for i: int in done:
		_kept_bytes -= _size(_kept[i])
	_kept = _kept.slice(done)
	return true


## 1 for the next message in line, 0 for one we had before, -1 when some are missing.
func _count(number: int) -> int:
	if number <= _got:
		return 0
	if number > _got + 1:
		return -1
	_got = number
	return 1


# --- what the server says -----------------------------------------------------------

func _on_text(text: String) -> bool:
	var json: JSON = JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return false
	var msg: Dictionary = json.data
	var op: String = str(msg.get("op", ""))
	match op:
		"ack":
			return _line == Line.OPEN and _acknowledged(_int(msg, "got"))
		"resumed":
			if _broke_ms == 0 or not _acknowledged(_int(msg, "got")):
				return false
			_line = Line.OPEN
			_broke_ms = 0
			_beat_ms = _heard_ms
			_told = _got
			for message: Variant in _kept:
				_send(message)
			line_mended.emit()
			return true
		"hosted", "joined":
			return _on_seated(msg)
	if _line != Line.OPEN:
		return false
	var fresh: int = _count(_int(msg, "n"))
	if fresh != 1:
		return fresh == 0
	var id: int = _int(msg, "id")
	match op:
		"peer_joined":
			_on_peer_joined(id, str(msg.get("name", "")))
		"peer_left":
			names.erase(id)
			if _peers.erase(id):
				_left.append(id)
		"peer_away", "peer_back", "host_away", "host_back":
			if op.begins_with("host"):
				id = 1
			if _peers.has(id):
				(peer_away if op.ends_with("away") else peer_back).emit(id)
	return true


func _on_seated(msg: Dictionary) -> bool:
	if _status != MultiplayerPeer.CONNECTION_CONNECTING:
		return false
	room_code = str(msg.get("code", ""))
	_pass = str(msg.get("pass", ""))
	if _pass.is_empty():
		_end("version") # the first version of the server gave none
		return true
	_unique_id = _int(msg, "id")
	_status = MultiplayerPeer.CONNECTION_CONNECTED
	_line = Line.OPEN
	_beat_ms = _heard_ms
	if not _hosting:
		names[1] = str(msg.get("name", ""))
		_peers[1] = true
		peer_connected.emit(1)
	entered.emit()
	return true


func _on_peer_joined(id: int, peer_name: String) -> void:
	if not _hosting or id <= 1:
		return
	if _refusing:
		_ask({"op": "kick", "id": id, "why": "started"})
		return
	names[id] = peer_name
	_peers[id] = true
	peer_connected.emit(id)


## a number from a json object, whatever is really there
static func _int(msg: Dictionary, key: String) -> int:
	var value: Variant = msg.get(key, 0)
	return int(value) if value is float or value is int else 0


func _on_packet(raw: PackedByteArray) -> bool:
	if raw.size() < HEADER or _line != Line.OPEN:
		return false
	var number: int = raw.decode_u32(6)
	if number != 0:
		var fresh: int = _count(number)
		if fresh != 1:
			return fresh == 0
	# the relay puts in who a packet is from, and a player only ever hears
	# from the host
	var from: int = raw.decode_s32(0)
	if _peers.has(from):
		_queue.append([from, raw[4], raw[5], raw.slice(HEADER)])
	return true


# --- MultiplayerPeer ------------------------------------------------------------

func _put_packet_script(buffer: PackedByteArray) -> Error:
	if _status != MultiplayerPeer.CONNECTION_CONNECTED:
		return ERR_UNCONFIGURED
	if buffer.size() > MAX_PAYLOAD:
		return ERR_OUT_OF_MEMORY
	var must_arrive: bool = _mode == MultiplayerPeer.TRANSFER_MODE_RELIABLE
	if not must_arrive and (_line != Line.OPEN or _ws.get_current_outbound_buffered_amount() > CROWDED):
		return OK
	var out: PackedByteArray = PackedByteArray()
	out.resize(HEADER)
	out.encode_s32(0, _target if _hosting else 1)
	out[4] = int(_mode)
	out[5] = clampi(_channel, 0, 255)
	if must_arrive:
		out.encode_u32(6, _number())
	out.append_array(buffer)
	if must_arrive:
		_send_and_keep(out)
	else:
		_send(out)
	return OK


func _get_available_packet_count() -> int:
	return _queue.size()


func _get_packet_script() -> PackedByteArray:
	if _queue.is_empty():
		return PackedByteArray()
	var packet: Array = _queue.pop_front()
	return packet[3]


func _get_packet_peer() -> int:
	return int(_queue[0][0]) if not _queue.is_empty() else 0


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return int(_queue[0][1]) as MultiplayerPeer.TransferMode if not _queue.is_empty() else MultiplayerPeer.TRANSFER_MODE_RELIABLE


func _get_packet_channel() -> int:
	return int(_queue[0][2]) if not _queue.is_empty() else 0


func _get_max_packet_size() -> int:
	return MAX_PAYLOAD


func _set_target_peer(peer: int) -> void:
	_target = peer


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode


func _set_transfer_mode(mode: MultiplayerPeer.TransferMode) -> void:
	_mode = mode


func _get_transfer_channel() -> int:
	return _channel


func _set_transfer_channel(channel: int) -> void:
	_channel = channel


func _get_unique_id() -> int:
	return _unique_id


func _is_server() -> bool:
	return _hosting


func _is_server_relay_supported() -> bool:
	return true


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _status


func _set_refuse_new_connections(enable: bool) -> void:
	_refusing = enable
	if _hosting and _status == MultiplayerPeer.CONNECTION_CONNECTED:
		_ask({"op": "lock" if enable else "unlock"})


func _is_refusing_new_connections() -> bool:
	return _refusing


func _disconnect_peer(peer: int, _force: bool) -> void:
	# gone once the server says so
	if _hosting and _peers.has(peer):
		_ask({"op": "kick", "id": peer})
