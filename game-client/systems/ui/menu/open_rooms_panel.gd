class_name OpenRoomsPanel
extends MenuPanel

# the rooms whose hosts let anybody in, as the server lists them.

signal room_picked(code: String)

const REFRESH_EVERY: float = 5.0

var _server: ServerAddress
var _list: VBoxContainer
var _said: Label
var _timer: Timer
var _asking: bool = false


func _ready() -> void:
	_build_frame("rooms anyone can join", 860.0)
	_said = UiKit.label("", 16, UiKit.TEXT_DIM)
	_said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_column.add_child(_said)
	_list = _add_list()
	_add_way_out()
	_timer = Timer.new()
	_timer.wait_time = REFRESH_EVERY
	_timer.timeout.connect(_refresh)
	add_child(_timer)


func open(server: ServerAddress) -> void:
	_server = server
	_appear()
	_show([])
	_said.text = "asking the server ..."
	_timer.start()
	_refresh()


func close() -> void:
	_timer.stop()
	super()


func _refresh() -> void:
	if _asking:
		return
	_asking = true
	var reply: ServerClient.Reply = await ServerClient.ask(_server, HTTPClient.METHOD_GET, "/api/rooms", {}, "", self)
	_asking = false
	var rooms: Variant = reply.json.get("rooms")
	if not reply.ok:
		_said.text = OnlineWords.say(reply.why)
		_show([])
	elif rooms is Array:
		_said.text = "nobody is waiting for company right now. host a room and open it to anyone." if rooms.is_empty() else "pick one to join."
		_show(rooms)


func _show(rooms: Array) -> void:
	# keep the pick of somebody going through the list with the keys or a pad
	var focused: Control = get_viewport().gui_get_focus_owner()
	var picked: String = str(focused.get_meta(&"code", "")) if focused and _list.is_ancestor_of(focused) else ""
	UiKit.empty(_list)
	for room: Variant in rooms:
		if room is Dictionary:
			var card: Button = _card(room)
			_list.add_child(card)
			if picked == str(room.get("code")):
				card.grab_focus()


func _card(room: Dictionary) -> Button:
	var code: String = NetworkManager.clean_code(str(room.get("code")))
	var game: String = str(room.get("game")).left(20)
	var fits: bool = game == RelayPeer.game_version()
	var about: PackedStringArray = PackedStringArray()
	var together: int = maxi(0, LobbyBox.TOGETHER_IDS.find(str(room.get("together"))))
	about.append(tr(LobbyBox.TOGETHER[together]))
	if together == GameModeManager.GameMode.COOP:
		about.append(GameModeManager.run_mode_name(StringName(str(room.get("mode")))))
		var difficulty: StringName = Difficulty.valid(str(room.get("difficulty")))
		if difficulty != Difficulty.DEFAULT:
			about.append(Difficulty.display_name(difficulty))
		if ServerClient.number(room.get("ascension")) > 0:
			about.append(tr("ascension %d") % ServerClient.number(room.ascension))
	var card: Button = UiKit.card(OnlineAccount.clean_name(str(room.get("host"))), "  ·  ".join(about), UiKit.ACCENT,
			tr("%d of %d players") % [ServerClient.number(room.get("players")), ServerClient.number(room.get("seats"))] if fits
			else tr("plays version %s, and you have %s") % [game, RelayPeer.game_version()])
	# the name on it is somebody's own, and the rest is translated already
	card.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	card.disabled = not fits
	card.set_meta(&"code", code)
	card.pressed.connect(func() -> void:
		close()
		room_picked.emit(code))
	return card
