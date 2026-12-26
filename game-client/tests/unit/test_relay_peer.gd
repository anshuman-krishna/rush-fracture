extends "res://tests/unit/test_case.gd"

# RelayPeer against a stand-in for the server that the test works by hand:
# it can go silent, hang up, lose its memory or talk nonsense.

const RELIABLE: MultiplayerPeer.TransferMode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
const UNRELIABLE: MultiplayerPeer.TransferMode = MultiplayerPeer.TRANSFER_MODE_UNRELIABLE

var _tcp: TCPServer
var _end: WebSocketPeer
var _peer: RelayPeer
## everything the server's end has received: text as a Dictionary, packets as bytes
var _heard: Array = []
var _events: PackedStringArray = PackedStringArray()


func before_each() -> void:
	_tcp = TCPServer.new()
	check(_tcp.listen(0, "127.0.0.1") == OK, "a port to listen on")
	_peer = RelayPeer.new()
	_peer.entered.connect(func() -> void: _events.append("entered"))
	_peer.ended.connect(func(why: String) -> void: _events.append("ended " + why))
	_peer.line_broke.connect(func() -> void: _events.append("broke"))
	_peer.line_mended.connect(func() -> void: _events.append("mended"))
	_peer.peer_away.connect(func(id: int) -> void: _events.append("away %d" % id))
	_peer.peer_back.connect(func(id: int) -> void: _events.append("back %d" % id))
	_peer.peer_connected.connect(func(id: int) -> void: _events.append("joined %d" % id))
	_peer.peer_disconnected.connect(func(id: int) -> void: _events.append("left %d" % id))


func after_each() -> void:
	_peer.close()
	_peer = null # its signals hold on to this test
	_tcp.stop()


func _server() -> ServerAddress:
	var a: ServerAddress = ServerAddress.new()
	a.base = "http://127.0.0.1:%d" % _tcp.get_local_port()
	a.key = "the key"
	a.secret = "rfp_secret"
	return a


## runs both ends until `done`, or gives up after two seconds.
func _until(done: Callable, what: String) -> bool:
	for i: int in 400:
		_peer.poll()
		if _tcp.is_connection_available():
			_end = WebSocketPeer.new()
			_end.max_queued_packets = 16384
			_end.inbound_buffer_size = 4 << 20
			_end.outbound_buffer_size = 4 << 20
			_end.accept_stream(_tcp.take_connection())
			_heard.clear()
		if _end:
			_end.poll()
			while _end.get_available_packet_count() > 0:
				var raw: PackedByteArray = _end.get_packet()
				_heard.append(JSON.parse_string(raw.get_string_from_utf8()) if _end.was_string_packet() else raw)
		if done.call():
			return true
		OS.delay_msec(5)
	return check(false, "still waiting for %s. heard %s, events %s" % [what, str(_heard).left(300), _events])


func _tell(message: Dictionary) -> void:
	_end.send_text(JSON.stringify(message))


func _packet(from: int, number: int, body: String, mode: int = 2) -> PackedByteArray:
	var raw: PackedByteArray = PackedByteArray()
	raw.resize(RelayPeer.HEADER)
	raw.encode_s32(0, from)
	raw[4] = mode
	raw[5] = 1
	raw.encode_u32(6, number)
	return raw + body.to_utf8_buffer()


func _says(op: String) -> Callable:
	return func() -> bool: return _heard.any(func(m: Variant) -> bool: return m is Dictionary and m.op == op)


func _saw(event: String) -> Callable:
	return func() -> bool: return _events.has(event)


## the numbered packets the server's end has, as "number:text"
func _packets() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for m: Variant in _heard:
		if m is PackedByteArray:
			out.append("%d:%s" % [m.decode_u32(6), m.slice(RelayPeer.HEADER).get_string_from_utf8()])
	return out


func _put(text: String, mode: MultiplayerPeer.TransferMode = RELIABLE, to: int = 0) -> void:
	_peer.transfer_mode = mode
	_peer.set_target_peer(to)
	_peer.put_packet(text.to_utf8_buffer())


func _hosting() -> bool:
	_peer.host(_server())
	if not _until(_says("host"), "the hello"):
		return false
	_tell({"op": "hosted", "code": "K7Q2MX", "id": 1, "pass": "a pass"})
	return _until(_saw("entered"), "the room")


func _playing() -> bool:
	_peer.join(_server(), "K7Q2MX")
	if not _until(_says("join"), "the hello"):
		return false
	_tell({"op": "joined", "code": "K7Q2MX", "id": 7, "pass": "a pass", "name": "rook"})
	return _until(_saw("entered"), "the room")


func _hang_up() -> void:
	_end.close(-1)


func test_hosting() -> void:
	if not _hosting():
		return
	eq(_heard[0].v, 2.0, "the protocol's version")
	eq(_heard[0].game, RelayPeer.game_version(), "the game's version")
	eq(_peer.room_code, "K7Q2MX", "the code")
	eq(_peer.get_unique_id(), 1, "the host is peer 1")
	eq(_peer.get_connection_status(), MultiplayerPeer.CONNECTION_CONNECTED, "connected")
	var asked: PackedStringArray = _end.get_requested_url().split("/")
	eq(asked[asked.size() - 1], "relay", "the address")

	_tell({"op": "peer_joined", "id": 7, "name": "magpie", "n": 1})
	_until(_saw("joined 7"), "a player")
	eq(_peer.names.get(7), "magpie", "their proven name")
	_peer.refuse_new_connections = true
	_until(_says("lock"), "the lock")
	_tell({"op": "peer_joined", "id": 8, "n": 2})
	_until(_says("kick"), "somebody too late to be sent away")
	check(not _events.has("joined 8"), "the game never hears of them")
	_tell({"op": "peer_left", "id": 7, "n": 3})
	_until(_saw("left 7"), "them to leave")


func test_packets_both_ways() -> void:
	if not _playing():
		return
	eq(_peer.names.get(1), "rook", "the host's proven name")
	_end.send(_packet(1, 1, "hello"))
	_end.send(_packet(1, 0, "a place", 0))
	_end.send(_packet(9, 0, "somebody else", 0))
	_until(func() -> bool: return _peer.get_available_packet_count() >= 2, "both packets")
	eq(_peer.get_packet_peer(), 1, "from the host")
	eq(_peer.get_packet_channel(), 1, "the channel")
	eq(_peer.get_packet_mode(), RELIABLE, "the mode")
	eq(_peer.get_packet().get_string_from_utf8(), "hello", "what it said")
	eq(_peer.get_packet().get_string_from_utf8(), "a place", "and the other")
	eq(_peer.get_available_packet_count(), 0, "a player only ever hears from the host")
	_put("one")
	_put("two", UNRELIABLE)
	_put("three")
	_until(func() -> bool: return _packets().size() == 3, "three packets")
	eq(_packets(), PackedStringArray(["1:one", "0:two", "2:three"]), "only what must arrive has a number")


func test_last_words() -> void:
	if not _hosting():
		return
	_tell({"op": "peer_joined", "id": 7, "n": 1})
	_until(_saw("joined 7"), "a player")
	_end.send(_packet(7, 2, "that was fun"))
	_tell({"op": "peer_left", "id": 7, "n": 3})
	_until(func() -> bool: return _peer.get_available_packet_count() == 1 and _peer.get("_left").size() == 1, "both messages")
	_peer.poll()
	check(not _events.has("left 7"), "somebody whose words are still to be read is still here")
	_peer.get_packet()
	_until(_saw("left 7"), "them to leave after that")


func test_why_it_ended() -> void:
	for why: String in ["busy", "version 9.9.9"]:
		_events.clear()
		_peer = RelayPeer.new()
		_peer.ended.connect(func(w: String) -> void: _events.append("ended " + w))
		_peer.join(_server(), "K7Q2MX")
		_until(_says("join"), "the hello")
		_end.close(1000, why)
		_until(_saw("ended " + why), "the reason")
		eq(_peer.get_connection_status(), MultiplayerPeer.CONNECTION_DISCONNECTED, "over")


func test_a_reason_after_a_game_ends_it_for_good() -> void:
	if not _playing():
		return
	_tell({"op": "host_away", "n": 1})
	_until(_saw("away 1"), "the host to be away")
	_end.close(1000, "host_lost")
	_until(_saw("ended host_lost"), "the end")
	check(_events.has("left 1") and not _events.has("broke"), "no second try: %s" % _events)


func test_a_server_that_says_nothing() -> void:
	_peer.join(_server(), "K7Q2MX")
	if not _until(_says("join"), "the hello"):
		return
	_peer.poll()
	eq(_peer.get_connection_status(), MultiplayerPeer.CONNECTION_CONNECTING, "still hoping for an answer")
	_peer.set("_dialed_ms", Time.get_ticks_msec() - RelayPeer.HELLO_TIMEOUT_MS - 1)
	_peer.poll()
	eq(_events, PackedStringArray(["ended unreachable"]), "until it has taken too long")


func test_nobody_there() -> void:
	var server: ServerAddress = _server()
	_tcp.stop()
	_peer.join(server, "K7Q2MX")
	# linux says at once that nobody listens on a port, windows keeps trying for
	# seconds, and the player waits no longer than for an answer
	for i: int in 10:
		_peer.poll()
		OS.delay_msec(5)
	_peer.set("_dialed_ms", Time.get_ticks_msec() - RelayPeer.HELLO_TIMEOUT_MS - 1)
	_until(_saw("ended unreachable"), "it to give up")
	eq(_events.size(), 1, "and it says so once: %s" % _events)


func test_a_broken_line_picks_up_where_it_stopped() -> void:
	if not _playing():
		return
	_end.send(_packet(1, 1, "a"))
	_put("one")
	_put("two")
	_put("three")
	_until(func() -> bool: return _packets().size() == 3 and _peer.get_available_packet_count() == 1, "the first packets")
	_hang_up()
	_until(_saw("broke"), "it to notice")
	check(_peer.is_line_down(), "the line is down")
	eq(_peer.get_connection_status(), MultiplayerPeer.CONNECTION_CONNECTED, "the engine is not told")
	check(_peer.seconds_left() > 40, "the seat is kept for a while: %d s" % _peer.seconds_left())
	_put("four")
	_put("where i was", UNRELIABLE)
	_until(_says("resume"), "another connection")
	var hello: Dictionary = _heard[0]
	eq([hello.code, hello["pass"], hello.got], ["K7Q2MX", "a pass", 1.0], "whose seat, and how far they got")
	# the server only ever had the first one
	_tell({"op": "resumed", "got": 1})
	_until(func() -> bool: return _packets().size() == 3, "the rest to be sent again")
	eq(_packets(), PackedStringArray(["2:two", "3:three", "4:four"]), "in order, none twice, no old places")
	check(_events.has("mended") and not _peer.is_line_down(), "all is well")
	# and the server repeats itself, too
	_end.send(_packet(1, 1, "a"))
	_end.send(_packet(1, 2, "b"))
	_until(func() -> bool: return _peer.get_available_packet_count() == 2, "what we missed")
	_peer.get_packet()
	eq(_peer.get_packet().get_string_from_utf8(), "b", "once each")


func test_a_missing_message_is_noticed() -> void:
	if not _playing():
		return
	_end.send(_packet(1, 1, "a"))
	_end.send(_packet(1, 3, "c"))
	_until(_saw("broke"), "the gap to be noticed")
	_until(_says("resume"), "it to ask again")
	eq(_heard[0].got, 1.0, "from before the gap")


func test_acks() -> void:
	if not _playing():
		return
	for i: int in RelayPeer.ACK_EVERY:
		_end.send(_packet(1, i + 1, "x"))
	_until(_says("ack"), "an ack without waiting for the beat")
	eq(_heard[-1].got, float(RelayPeer.ACK_EVERY), "for all of them")
	_put("one")
	_put("two")
	_until(func() -> bool: return _packets().size() == 2, "the packets")
	_tell({"op": "ack", "got": 1})
	_until(func() -> bool: return _peer.get("_kept").size() == 1, "the first to be let go")
	_tell({"op": "ack", "got": 3})
	_until(_saw("broke"), "an ack for what was never sent to be refused")


func test_silence_and_giving_up() -> void:
	if not _playing():
		return
	_peer.set("_heard_ms", Time.get_ticks_msec() - RelayPeer.SILENCE_MS - 1)
	_peer.poll()
	check(_events.has("broke"), "a server that says nothing is gone")
	_tcp.stop()
	_peer.set("_broke_ms", Time.get_ticks_msec() - RelayPeer.GRACE_MS - 1)
	# a try that is under way is let finish first
	_until(_saw("ended lost"), "it to give up")


func test_too_much_to_keep() -> void:
	if not _playing():
		return
	var big: String = "x".repeat(60000)
	for i: int in RelayPeer.MAX_KEPT_BYTES_AS_GUEST / 60000 + 1:
		_put(big)
	check(not _events.has("ended lost"), "never in the middle of sending")
	_peer.poll()
	check(_events.has("ended lost"), "but right after: %s" % _events)


func test_nonsense_from_the_server() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var words: Array = ["ack", "resumed", "hosted", "joined", "peer_joined", "peer_left", "peer_away", "peer_back", "host_away", "host_back", "dance"]
	var things: Array = [null, true, -1, 0, 1, 2, 7, 1e18, -1e300, "x", "", [], {}, [1, 2], {"op": 1}]
	if not _hosting():
		return
	for i: int in 300:
		if rng.randf() < 0.3:
			var bytes: PackedByteArray = PackedByteArray()
			for b: int in rng.randi_range(0, 30):
				bytes.append(rng.randi_range(0, 255))
			_end.send(bytes)
		elif rng.randf() < 0.1:
			_end.send_text(["{", "[]", "7", "", "null"][rng.randi_range(0, 4)])
		else:
			var msg: Dictionary = {"op": words[rng.randi_range(0, words.size() - 1)]}
			for key: String in ["id", "n", "got", "name", "code", "pass"]:
				if rng.randf() < 0.6:
					msg[key] = things[rng.randi_range(0, things.size() - 1)]
			_tell(msg)
		_peer.poll()
		_end.poll()
		if _peer.is_line_down():
			_until(_says("resume"), "another try")
			_tell({"op": "resumed", "got": _peer.get("_sent")})
			_until(func() -> bool: return not _peer.is_line_down(), "the line to come back")
		if not _events.is_empty() and _events[-1].begins_with("ended"):
			break
	check(_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED, "still in the room: %s" % _events.slice(-5))
	eq(_peer.get_unique_id(), 1, "still the host")
