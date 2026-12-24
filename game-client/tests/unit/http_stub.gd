extends Node

# stands in for the game's server over plain http: it remembers what it was
# asked, and answers with what the test has lined up.

## {method, path, body, headers} of every request, headers by lowercase name
var asked: Array[Dictionary] = []
## [status, body] for the next requests, in order. null hangs up instead
var answers: Array = []
## when there is nothing left of those: the answer to every question that
## begins like this, and an empty 204 to the rest
var always: Dictionary = {}

var _tcp: TCPServer = TCPServer.new()
var _open: Array[Dictionary] = []


func _init() -> void:
	_tcp.listen(0, "127.0.0.1")


func address() -> String:
	return "http://127.0.0.1:%d" % _tcp.get_local_port()


func _process(_delta: float) -> void:
	while _tcp.is_connection_available():
		_open.append({"tcp": _tcp.take_connection(), "raw": PackedByteArray()})
	for one: Dictionary in _open.duplicate():
		var tcp: StreamPeerTCP = one.tcp
		tcp.poll()
		if tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			_open.erase(one)
		elif tcp.get_available_bytes() > 0:
			one.raw += tcp.get_data(tcp.get_available_bytes())[1]
			if _take(one.raw):
				_answer(tcp, asked[-1].path)
				_open.erase(one)


## true once the whole request is there.
func _take(raw: PackedByteArray) -> bool:
	var text: String = raw.get_string_from_utf8()
	var split: int = text.find("\r\n\r\n")
	if split < 0:
		return false
	var lines: PackedStringArray = text.left(split).split("\r\n")
	var headers: Dictionary = {}
	for i: int in range(1, lines.size()):
		headers[lines[i].get_slice(":", 0).to_lower()] = lines[i].get_slice(":", 1).strip_edges()
	var body: String = text.substr(split + 4)
	if body.to_utf8_buffer().size() < int(headers.get("content-length", "0")):
		return false
	asked.append({"method": lines[0].get_slice(" ", 0), "path": lines[0].get_slice(" ", 1),
			"body": JSON.parse_string(body) if not body.is_empty() else {}, "headers": headers})
	return true


func _answer(tcp: StreamPeerTCP, path: String) -> void:
	var answer: Variant = [204, {}]
	if not answers.is_empty():
		answer = answers.pop_front()
	else:
		for start: String in always:
			if path.begins_with(start):
				answer = always[start]
	if answer != null:
		var body: PackedByteArray = (JSON.stringify(answer[1]) if answer[0] != 204 else "").to_utf8_buffer()
		tcp.put_data(("HTTP/1.1 %d x\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [answer[0], body.size()]).to_utf8_buffer() + body)
	tcp.disconnect_from_host()
