class_name OpenRoomsPanel
extends Control

# the rooms whose hosts let anybody in, as the server lists them.

signal closed
signal room_picked(code: String)

const REFRESH_EVERY: float = 5.0

var _server: ServerAddress
var _list: VBoxContainer
var _said: Label
var _timer: Timer
var _asking: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	visible = false
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 70)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 60)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)
	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.custom_minimum_size = Vector2(860, 0)
	margin.add_child(panel)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.add_child(col)
	col.add_child(UiKit.label("rooms anyone can join", 34, UiKit.ACCENT, true))
	_said = UiKit.label("", 16, UiKit.TEXT_DIM)
	_said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_said)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_list)
	var back: Button = UiKit.button("back", 18, Vector2(180, 44))
	back.pressed.connect(close)
	col.add_child(back)
	_timer = Timer.new()
	_timer.wait_time = REFRESH_EVERY
	_timer.timeout.connect(_refresh)
	add_child(_timer)


func open(server: ServerAddress) -> void:
	_server = server
	visible = true
	_show([])
	_said.text = "asking the server ..."
	_timer.start()
	_refresh()


func close() -> void:
	_timer.stop()
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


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
	for child: Node in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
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
