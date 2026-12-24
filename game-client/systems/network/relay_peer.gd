class_name RelayPeer
extends MultiplayerPeerExtension

# online play without sharing an ip address: every player connects out to
# the relay in backend/internal/relay over a websocket, and it carries the
# game's packets between the host and the others by room code. the rest of
# the game sees an ordinary multiplayer peer: the host is peer 1, and the
# others only ever talk to the host, exactly as with a direct ENet session
# (the engine's server relay passes player-to-player messages through the
# host).
#
# wire format, after the text hello: a 4-byte little-endian peer id, a byte
# for the transfer mode, a byte for the channel, then the payload. the relay
# overwrites the id with the real sender's.
#
# everything travels over one tcp stream, so "unreliable" packets arrive
# reliably and in order; slower on a bad line than ENet, never lost.

signal hosted(code: String)
signal joined(code: String)
signal failed(reason: String)
signal closed(reason: String)

const HEADER: int = 6
const MAX_PAYLOAD: int = 64 * 1024 - HEADER
const HELLO_TIMEOUT_MS: int = 10000

var room_code: String = ""
## why the last attempt failed or the session ended, for the screen
var last_reason: String = ""

var _ws: WebSocketPeer = WebSocketPeer.new()
var _hosting: bool = false
var _want_code: String = ""
var _hello_sent: bool = false
var _started_ms: int = 0
var _status: MultiplayerPeer.ConnectionStatus = MultiplayerPeer.CONNECTION_DISCONNECTED
var _unique_id: int = 0
var _peers: Dictionary = {}
var _target: int = 0
var _mode: MultiplayerPeer.TransferMode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _channel: int = 0
var _refusing: bool = false
# incoming packets: [from, mode, channel, payload]
var _queue: Array = []


static func game_version() -> String:
	return String(ProjectSettings.get_setting("application/config/version", ""))


## the relay's websocket url from the server address the player typed.
static func relay_url(base: String) -> String:
	var b: String = ServerAddress.parse(base)
	if b.is_empty():
		return ""
	if b.begins_with("https://"):
		return "wss://" + b.substr(8) + "/relay"
	return "ws://" + b.substr(7) + "/relay"


## starts hosting a room. the code arrives with `hosted`.
func host(base: String, key: String) -> Error:
	_hosting = true
	return _open(base, key)


## joins the room with this code. `joined` or `failed` follows.
func join(base: String, key: String, code: String) -> Error:
	_hosting = false
	_want_code = code.strip_edges().to_upper()
	return _open(base, key)


func _open(base: String, key: String) -> Error:
	var url: String = relay_url(base)
	if url.is_empty():
		last_reason = "no online server set"
		return ERR_INVALID_PARAMETER
	_ws.outbound_buffer_size = 1 << 20
	_ws.inbound_buffer_size = 1 << 20
	_ws.max_queued_packets = 4096
	var headers: PackedStringArray = PackedStringArray()
	if not key.strip_edges().is_empty():
		headers.append("X-API-Key: " + key.strip_edges())
	_ws.handshake_headers = headers
	var err: Error = _ws.connect_to_url(url)
	if err != OK:
		last_reason = "could not reach the server (%s)" % error_string(err)
		return err
	_status = MultiplayerPeer.CONNECTION_CONNECTING
	_unique_id = 1 if _hosting else 0
	_started_ms = Time.get_ticks_msec()
	return OK


# --- MultiplayerPeer ------------------------------------------------------------

func _poll() -> void:
	if _status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	_ws.poll()
	var state: WebSocketPeer.State = _ws.get_ready_state()
	if state == WebSocketPeer.STATE_OPEN:
		if not _hello_sent:
			_hello_sent = true
			var hello: Dictionary = {"op": "host"} if _hosting else {"op": "join", "code": _want_code}
			_ws.send_text(JSON.stringify(hello))
		while _ws.get_available_packet_count() > 0:
			var raw: PackedByteArray = _ws.get_packet()
			if _ws.was_string_packet():
				_on_control(raw.get_string_from_utf8())
			else:
				_on_data(raw)
	elif state == WebSocketPeer.STATE_CLOSED:
		var why: String = last_reason
		if why.is_empty():
			why = "could not reach the server" if _status == MultiplayerPeer.CONNECTION_CONNECTING else "lost the connection to the server"
		_shut(why)
		return
	if _status == MultiplayerPeer.CONNECTION_CONNECTING and Time.get_ticks_msec() - _started_ms > HELLO_TIMEOUT_MS:
		_shut("the server did not answer")


func _on_control(text: String) -> void:
	var msg: Variant = JSON.parse_string(text)
	if not msg is Dictionary:
		return
	match str(msg.get("op", "")):
		"hosted":
			room_code = str(msg.get("code", ""))
			_status = MultiplayerPeer.CONNECTION_CONNECTED
			hosted.emit(room_code)
		"joined":
			room_code = str(msg.get("code", ""))
			_unique_id = int(msg.get("id", 0))
			_status = MultiplayerPeer.CONNECTION_CONNECTED
			_peers[1] = true
			peer_connected.emit(1)
			joined.emit(room_code)
		"peer_joined":
			var id: int = int(msg.get("id", 0))
			if not _hosting or id <= 1:
				return
			if _refusing:
				_ws.send_text(JSON.stringify({"op": "kick", "id": id}))
				return
			_peers[id] = true
			peer_connected.emit(id)
		"peer_left":
			var id: int = int(msg.get("id", 0))
			if _peers.erase(id):
				peer_disconnected.emit(id)
		"error", "closed":
			last_reason = str(msg.get("reason", "the server closed the room"))


func _on_data(raw: PackedByteArray) -> void:
	if raw.size() < HEADER:
		return
	var from: int = raw.decode_s32(0)
	# a player only ever hears from the host; the relay guarantees it, and a
	# packet claiming otherwise is dropped rather than trusted
	if not _hosting and from != 1:
		return
	if _hosting and not _peers.has(from):
		return
	_queue.append([from, raw[4], raw[5], raw.slice(HEADER)])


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


func _put_packet_script(buffer: PackedByteArray) -> Error:
	if _status != MultiplayerPeer.CONNECTION_CONNECTED:
		return ERR_UNCONFIGURED
	if buffer.size() > MAX_PAYLOAD:
		return ERR_OUT_OF_MEMORY
	var target: int = _target if _hosting else 1
	var out: PackedByteArray = PackedByteArray()
	out.resize(HEADER)
	out.encode_s32(0, target)
	out[4] = int(_mode)
	out[5] = clampi(_channel, 0, 255)
	out.append_array(buffer)
	return _ws.send(out, WebSocketPeer.WRITE_MODE_BINARY)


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
		_ws.send_text(JSON.stringify({"op": "lock" if enable else "unlock"}))


func _is_refusing_new_connections() -> bool:
	return _refusing


func _disconnect_peer(peer: int, _force: bool) -> void:
	if _hosting and _peers.has(peer):
		_ws.send_text(JSON.stringify({"op": "kick", "id": peer}))
		_peers.erase(peer)
		peer_disconnected.emit(peer)


func _close() -> void:
	_ws.close()
	_shut("")


func _shut(reason: String) -> void:
	if _status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	var was_connecting: bool = _status == MultiplayerPeer.CONNECTION_CONNECTING
	if not reason.is_empty():
		last_reason = reason
	for id: int in _peers.keys():
		peer_disconnected.emit(id)
	_peers.clear()
	_queue.clear()
	_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	if _ws.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		_ws.close()
	if was_connecting:
		failed.emit(last_reason)
	else:
		closed.emit(last_reason)
