class_name BoardView
extends VBoxContainer

# the server's boards: each player's best run in a mode, alone or together.

const MODES: Array[String] = ["", "standard", "sprint", "boss_rush", "boss_rush_custom", "endless", "daily", "onslaught", "tempest", "hunt", "draft", "deadline"]
const ROWS: int = 20
const DAY: int = 24 * 60 * 60

# what is being looked at, kept while the panel is closed
static var _mode: int = 0
static var _team: bool = false
static var _days_ago: int = 0

var _server: ServerAddress
var _mode_button: Button
var _team_button: Button
var _day_row: HBoxContainer
var _day_label: Label
var _later: Button
var _said: Label
var _table: GridContainer
## goes up with every question, so a late answer can tell it is not the one
var _asked: int = 0


func _ready() -> void:
	add_theme_constant_override("separation", 10)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_server = ServerAddress.from_settings(GameSettings.load_settings())
	if not _server.exists():
		_said = _line("no server set. the boards are optional: add the address of one under settings, online, and claim a name there.")
		return
	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	add_child(top)
	_mode_button = _button(top, 280.0, func() -> void: _mode = (_mode + 1) % MODES.size())
	_team_button = _button(top, 150.0, func() -> void: _team = not _team)
	_day_row = HBoxContainer.new()
	top.add_child(_day_row)
	_button(_day_row, 38.0, func() -> void: _days_ago += 1).text = "<"
	_day_label = UiKit.label("", 16)
	_day_label.custom_minimum_size = Vector2(110, 0)
	_day_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_day_row.add_child(_day_label)
	_later = _button(_day_row, 38.0, func() -> void: _days_ago = maxi(0, _days_ago - 1))
	_later.text = ">"
	_said = _line("")
	_table = GridContainer.new()
	_table.columns = 7
	_table.add_theme_constant_override("h_separation", 26)
	_table.add_theme_constant_override("v_separation", 6)
	add_child(_table)
	_ask()


func _button(row: HBoxContainer, width: float, change: Callable) -> Button:
	var b: Button = UiKit.button("", 16, Vector2(width, 38))
	b.pressed.connect(func() -> void:
		change.call()
		_ask())
	row.add_child(b)
	return b


func _line(text: String) -> Label:
	var l: Label = UiKit.label(text, 16, UiKit.TEXT_DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(l)
	return l


func _ask() -> void:
	var mode: String = MODES[_mode]
	var day: String = Time.get_date_string_from_unix_time(int(Time.get_unix_time_from_system()) - _days_ago * DAY)
	_mode_button.text = "every mode" if mode.is_empty() else RunReporter.mode_name(mode)
	_team_button.text = "together" if _team else "alone"
	_day_row.visible = mode == "daily"
	_day_label.text = "today" if _days_ago == 0 else day
	_later.disabled = _days_ago == 0

	var path: String = "/api/leaderboard?limit=%d" % ROWS
	if not mode.is_empty():
		path += "&mode=" + mode
	if mode == "daily":
		path += "&day=" + day
	if _team:
		path += "&team=1"
	_say("asking the server ...")
	_asked += 1
	var question: int = _asked
	var reply: ServerClient.Reply = await ServerClient.ask(_server, HTTPClient.METHOD_GET, path, {}, "", self)
	if question != _asked:
		return
	if reply.why == "unknown_player":
		# the board is there for everyone, whoever we think we are
		_server.secret = ""
		_ask()
	elif reply.ok:
		_show(reply.json, mode.is_empty())
	else:
		_say(OnlineWords.say(reply.why), UiKit.WARN)


func _say(text: String, color: Color = UiKit.TEXT_DIM) -> void:
	for child: Node in _table.get_children():
		_table.remove_child(child)
		child.queue_free()
	_said.text = text
	_said.add_theme_color_override("font_color", color)


func _show(answer: Dictionary, every_mode: bool) -> void:
	var rows: Array = answer.get("rows") if answer.get("rows") is Array else []
	var own: Dictionary = answer.get("you") if answer.get("you") is Dictionary else {}
	if rows.is_empty():
		_say("nobody is on this board yet.")
		return
	_say("the best run of each player." if not own.is_empty() or not _server.secret.is_empty()
			else "the best run of each player. claim a name under settings, online, to be among them.")
	for title: String in ["", "", "score", "rooms", "kills", "time", ""]:
		_cell(title, UiKit.TEXT_DIM, not title.is_empty(), 14)
	var listed: bool = false
	for row: Variant in rows:
		if row is Dictionary:
			var mine: bool = not own.is_empty() and row.get("rank") == own.get("rank")
			listed = listed or mine
			_row(row, mine, every_mode)
	if not own.is_empty() and not listed:
		_row(own, true, every_mode)


func _row(row: Dictionary, mine: bool, every_mode: bool) -> void:
	var color: Color = UiKit.ACCENT if mine else UiKit.TEXT
	_cell(str(ServerClient.number(row.get("rank"))), color, true)
	# somebody may well be called "dash"
	_cell(OnlineAccount.clean_name(str(row.get("name"))), color, false).auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_cell(str(ServerClient.number(row.get("score"))), color, true)
	_cell(str(ServerClient.number(row.get("rooms"))), color, true)
	_cell(str(ServerClient.number(row.get("kills"))), color, true)
	_cell(UiKit.format_time(ServerClient.number(row.get("time_ms")) / 1000.0), color, true)
	var notes: PackedStringArray = PackedStringArray()
	if every_mode:
		notes.append(RunReporter.mode_name(str(row.get("mode"))))
	var difficulty: StringName = Difficulty.valid(str(row.get("difficulty")))
	if difficulty != Difficulty.DEFAULT:
		notes.append(Difficulty.display_name(difficulty))
	if ServerClient.number(row.get("ascension")) > 0:
		notes.append(tr("ascension %d") % ServerClient.number(row.ascension))
	if row.get("completed") != true:
		notes.append(tr("fell"))
	if row.get("checked") != true:
		notes.append(tr("from before runs were checked"))
	_cell("  ·  ".join(notes), UiKit.TEXT_DIM, false, 15)


func _cell(text: String, color: Color, right: bool, size: int = 18) -> Label:
	var l: Label = UiKit.label(text, size, color)
	if right:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_table.add_child(l)
	return l
