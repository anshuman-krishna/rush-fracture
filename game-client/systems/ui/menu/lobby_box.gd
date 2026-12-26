class_name LobbyBox
extends VBoxContainer

# the multiplayer part of the title screen: open a room or join one, and once
# in it, who is there. what will be played is picked above it.

## what can be picked depends on whether we are in a room, and whose it is
signal changed
signal list_requested

const TOGETHER: Array[String] = ["co-op", "race", "pvp encounter"]
## the same three in the server's list of open rooms
const TOGETHER_IDS: Array[String] = ["coop", "race", "versus"]

## GameModeManager.GameMode
var together: int = 0
var network: NetworkManager

var _settings: GameSettings
var _via_server: bool = true
var _public: bool = false
## how to begin the sentence when it does not work
var _attempt: String = ""
## what the server's list says of our room
var _listed: Dictionary = {}

var _together_button: Button
var _via_button: Button
## open a room or see who has one, and join one by its code
var _door: VBoxContainer
var _host_button: Button
var _code_row: HBoxContainer
var _code_input: LineEdit
var _ip_input: LineEdit
var _join_button: Button
var _list_button: Button
var _room: HBoxContainer
var _code_label: Label
var _copy_button: Button
var _public_button: Button
var _leave_button: Button
var _people: Label
var _status: Label


func _init(net: NetworkManager) -> void:
	network = net
	add_theme_constant_override("separation", 8)


func _ready() -> void:
	_build()
	network.connection_succeeded.connect(func() -> void:
		_say("")
		changed.emit())
	network.connection_failed.connect(func() -> void: _on_over(_attempt))
	network.server_disconnected.connect(_on_over.bind("the room is closed"))
	network.player_connected.connect(func(_id: int) -> void: changed.emit())
	network.player_disconnected.connect(func(_id: int) -> void: changed.emit())
	network.names_changed.connect(changed.emit)
	network.line_changed.connect(func() -> void:
		_say("")
		changed.emit())
	# back from a session that ended by itself: say why
	if network.state == NetworkManager.State.OFFLINE and not network.last_error.is_empty():
		_on_over("the game is over")


func _build() -> void:
	var how: HBoxContainer = _add_row(self)
	_via_button = _button(how, "", 16, Vector2(150, 38), _switch_via)
	_together_button = _button(how, "", 17, Vector2(0, 38), func() -> void:
		together = (together + 1) % TOGETHER.size()
		changed.emit())
	_together_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_door = VBoxContainer.new()
	_door.add_theme_constant_override("separation", 8)
	add_child(_door)
	var rooms: HBoxContainer = _add_row(_door)
	_host_button = _button(rooms, "open a room", 17, Vector2(0, 40), _on_host)
	_host_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_button = _button(rooms, "rooms anyone can join", 17, Vector2(0, 40), list_requested.emit)
	_list_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_row = _add_row(_door)
	_code_input = _field("room code", 140.0)
	_code_input.text_submitted.connect(func(_text: String) -> void: _on_join())
	# a code pasted with spaces, dashes or in lower case still works
	_code_input.text_changed.connect(func(typed: String) -> void:
		var clean: String = NetworkManager.clean_code(typed)
		if clean != typed:
			_code_input.text = clean
			_code_input.caret_column = clean.length())
	_button(_code_row, "paste", 15, Vector2(80, 40), func() -> void:
		_code_input.text = NetworkManager.clean_code(DisplayServer.clipboard_get()))
	_ip_input = _field("the host's address", 180.0)
	_join_button = _button(_code_row, "join", 17, Vector2(110, 40), _on_join)

	_room = _add_row(self)
	_code_label = UiKit.label("", 28, UiKit.ACCENT)
	_code_label.add_theme_font_override("font", UiKit.font_tag())
	_code_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room.add_child(_code_label)
	_copy_button = _button(_room, "copy", 16, Vector2(80, 38), func() -> void:
		DisplayServer.clipboard_set(network.room_code)
		_say("copied"))
	_public_button = _button(_room, "", 16, Vector2(170, 38), _switch_public)
	_leave_button = _button(_room, "leave", 16, Vector2(90, 38), func() -> void:
		network.disconnect_game()
		_say("")
		changed.emit())
	_people = UiKit.label("", 16, UiKit.TEXT)
	_people.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_people)
	_status = UiKit.label("", 15, UiKit.TEXT_DIM)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)


func _add_row(list: Container) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	list.add_child(row)
	return row


func _button(row: Container, text: String, size: int, min_size: Vector2, act: Callable) -> Button:
	var b: Button = UiKit.button(text, size, min_size)
	b.pressed.connect(act)
	row.add_child(b)
	return b


func _field(hint: String, width: float) -> LineEdit:
	var edit: LineEdit = LineEdit.new()
	edit.placeholder_text = hint
	edit.custom_minimum_size = Vector2(width, 40)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code_row.add_child(edit)
	return edit


## run: the mode, difficulty and ascension picked, for the list of open rooms.
func refresh(run: Dictionary) -> void:
	var here: bool = network.is_online()
	var pending: bool = network.state == NetworkManager.State.JOINING
	var hosting: bool = network.is_host()
	var via_server: bool = network.via_relay if here or pending else _via_server and _has_server()

	_together_button.text = tr("together as:  %s") % tr(TOGETHER[together])
	_together_button.disabled = here and not hosting
	_door.visible = not here and not pending
	_via_button.visible = _door.visible
	_via_button.text = "online" if via_server else "local network"
	_ip_input.visible = not via_server
	_list_button.visible = via_server

	_room.visible = here or pending
	_code_label.text = network.room_code if here else "..."
	_copy_button.visible = here
	_public_button.visible = hosting and via_server
	_public_button.text = "open to anyone" if _public else "by code only"
	_leave_button.text = "leave" if here else "cancel"
	_people.visible = here
	_people.text = "   ·   ".join(_names())

	if here and network.is_line_down():
		_say("your connection broke. trying to get back in ...", UiKit.WARN)
	elif hosting and _status.text.is_empty():
		_say(_how_to_join())
	elif here and not hosting and _status.text.is_empty():
		_say("the host starts the run.")

	var about: Dictionary = {"together": TOGETHER_IDS[together], "mode": String(run.mode), "difficulty": String(run.difficulty), "ascension": int(run.ascension)}
	if about != _listed:
		_listed = about
		network.advertise(_public, about)


func _names() -> PackedStringArray:
	var ids: Array[int] = network.connected_peers.duplicate()
	ids.sort()
	var out: PackedStringArray = PackedStringArray()
	for id: int in ids:
		var said: String = network.name_of(id)
		if id == 1:
			said = tr("%s (host)") % said
		if id == network.local_peer_id:
			said = tr("%s (you)") % said
		if network.away.has(id):
			said = tr("%s (away)") % said
		out.append(said)
	return out


func _how_to_join() -> String:
	if network.via_relay:
		return tr("friends join with the code alone, from anywhere.")
	var ip: String = _own_address()
	if ip.is_empty():
		return tr("on this network: friends join with the code and this computer's address.")
	return tr("on this network: friends join with the code and the address %s.") % ip


func say_connecting() -> void:
	_say("asking the server ..." if network.via_relay else "looking for the host ...")
	changed.emit()


func _say(text: String, color: Color = UiKit.TEXT_DIM) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", color)


func _on_over(what: String) -> void:
	_say(Words.about(tr(what), network.last_error) + ".", UiKit.WARN)
	network.last_error = ""
	changed.emit()


# --- buttons ----------------------------------------------------------------------

func settings_changed() -> void:
	_settings = null
	_via_server = true


func _server() -> ServerAddress:
	if not _settings:
		_settings = GameSettings.load_settings()
	return ServerAddress.from_settings(_settings)


func _has_server() -> bool:
	return _server().exists()


func _switch_via() -> void:
	if not _has_server():
		_say("online play needs a server: add one under settings, online. on one network you need none.", UiKit.WARN)
		return
	_via_server = not _via_server
	_say("")
	changed.emit()


func _switch_public() -> void:
	if not _public and _server().secret.is_empty():
		_say(OnlineWords.say("no_name"), UiKit.WARN)
		return
	_public = not _public
	_listed = {}
	_say("your room is on the list of open rooms until you start." if _public else "")
	changed.emit()


func _on_host() -> void:
	_public = false
	_listed = {}
	_attempt = "could not open a room"
	var server: ServerAddress = _server()
	_say("")
	var err: Error = network.host_online(server) if _via_server and server.exists() else network.host_game(_settings.player_name)
	if err != OK:
		_say(Words.about(tr(_attempt), OnlineWords.say("port_taken")) + ".", UiKit.WARN)
	elif network.state == NetworkManager.State.JOINING:
		say_connecting()
	changed.emit()


func _on_join() -> void:
	join(_code_input.text)


func join(code: String) -> void:
	_code_input.text = NetworkManager.clean_code(code)
	if _code_input.text.length() != NetworkManager.CODE_LENGTH:
		_say(tr("a room code has %d letters and digits.") % NetworkManager.CODE_LENGTH, UiKit.WARN)
		return
	_attempt = "could not get in"
	var server: ServerAddress = _server()
	var err: Error
	if _via_server and server.exists():
		err = network.join_online(server, _code_input.text)
	else:
		var address: String = _ip_input.text.strip_edges()
		err = network.join_by_code(_code_input.text, address if not address.is_empty() else "127.0.0.1", _settings.player_name)
	if err != OK:
		_say(Words.about(tr(_attempt), OnlineWords.say("lan_unreachable")) + ".", UiKit.WARN)
		return
	say_connecting()


## an address on the home network for the host to pass on, if one can be told.
static func _own_address() -> String:
	for address: String in IP.get_local_addresses():
		if not address.contains(":") and not address.begins_with("127.") and not address.begins_with("169.254.") and ServerAddress.is_nearby(address):
			return address
	return ""
