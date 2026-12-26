class_name OnlineSettings
extends VBoxContainer

# settings, online: which server, and the name we hold on it.

const NAME_HINT: String = "2 to 20 letters"

var _settings: GameSettings
var _account: OnlineAccount
## everything below the server's address, which depends on it
var _rows: VBoxContainer
var _said: Label
## what is off while the server is being asked something
var _asking: Array[Button] = []


func _init(settings: GameSettings) -> void:
	_settings = settings
	add_theme_constant_override("separation", 8)


func _ready() -> void:
	var shipped: String = String(ProjectSettings.get_setting(GameSettings.DEFAULT_SERVER_SETTING, ""))
	_line(self, "the board and online play need a server. whoever runs one gives you its address, and a key if it has one." if shipped.is_empty()
			else "leave this empty for the server the game came with.")
	var address: LineEdit = _field(UiKit.setting_row(self, "server address"), _settings.server_url, "rush.example.com", 256)
	_when_done(address, func() -> void:
		_settings.server_url = address.text.strip_edges()
		_server_changed())
	var key: LineEdit = _field(UiKit.setting_row(self, "server key"), _settings.server_key, "if it has one", 256)
	key.secret = true
	_when_done(key, func() -> void:
		_settings.server_key = key.text.strip_edges()
		_server_changed())
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 8)
	add_child(_rows)
	_said = _line(self, "")
	_show_account()


func _server_changed() -> void:
	_settings.save()
	_say("")
	_show_account()


func _show_account() -> void:
	var server: ServerAddress = ServerAddress.from_settings(_settings)
	_account = OnlineAccount.at(server.base)
	_account.answered.connect(_on_answered)
	if _account.exists():
		_account.look_up(server.key)
	_show_rows()


func _show_rows() -> void:
	for child: Node in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_asking.clear()

	var server: ServerAddress = ServerAddress.from_settings(_settings)
	var host: String = ServerAddress.host_of(server.base)
	if server.is_readable_on_the_way():
		_line(_rows, "whatever goes to this server can be read on the way, your secret included. if it has a certificate, write https:// in front.", UiKit.WARN)
	if not server.exists() and not _settings.online_server().is_empty():
		_line(_rows, OnlineWords.say("bad_address"), UiKit.WARN)

	var row: HBoxContainer = UiKit.setting_row(_rows, "your name")
	if not server.exists():
		var plain: LineEdit = _field(row, _settings.player_name, NAME_HINT, OnlineAccount.MAX_NAME)
		_when_done(plain, func() -> void: _keep_name(plain.text))
		_line(_rows, "what the others see when you play on one network.")
	elif _account.exists():
		_show_claimed(row, server, host)
	else:
		_show_unclaimed(row, server, host)


func _show_claimed(row: HBoxContainer, server: ServerAddress, host: String) -> void:
	var edit: LineEdit = _field(row, _account.name, NAME_HINT, OnlineAccount.MAX_NAME)
	var change: Button = _button(row, "change")
	change.pressed.connect(_ask.bind(func() -> void: _account.rename(server.key, _keep_name(edit.text))))
	_line(_rows, tr("yours alone on %s. the runs you play go on its board under this name.") % host)
	var more: HBoxContainer = UiKit.setting_row(_rows, "")
	var copy: Button = UiKit.button("copy recovery code", 16, Vector2(190, 36))
	copy.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(_account.secret)
		_say("copied. it gets your name back on another computer. whoever has it can play as you, so keep it to yourself."))
	more.add_child(copy)
	UiKit.ask_twice(_button(more, "remove"), _ask.bind(func() -> void: _account.remove(server.key)))


func _show_unclaimed(row: HBoxContainer, server: ServerAddress, host: String) -> void:
	var wanted: String = _settings.player_name
	var old_id: String = ""
	if not _settings.old_player_id.is_empty() and ServerAddress.host_of(_settings.old_player_at.get_slice("|", 0)) == host:
		old_id = _settings.old_player_id
		wanted = OnlineAccount.clean_name(_settings.old_player_at.get_slice("|", 1))
	var edit: LineEdit = _field(row, wanted, NAME_HINT, OnlineAccount.MAX_NAME)
	_when_done(edit, func() -> void: _keep_name(edit.text))
	var claim: Button = _button(row, "claim")
	claim.pressed.connect(_ask.bind(func() -> void: _account.claim(server.key, _keep_name(edit.text), old_id)))
	_line(_rows, tr("claim it, and nobody else can use it on %s, and your runs go on its board.") % host if old_id.is_empty()
			else tr("you have runs on %s from before names could be claimed. claim yours to get them back.") % host)
	var back: HBoxContainer = UiKit.setting_row(_rows, "recovery code")
	var code: LineEdit = _field(back, "", "from another computer", 80)
	code.secret = true
	var use: Button = _button(back, "use it")
	use.pressed.connect(_ask.bind(func() -> void: _account.use_code(server.key, code.text.strip_edges())))


func _ask(what: Callable) -> void:
	_say("asking the server ...")
	for b: Button in _asking:
		b.disabled = true
	what.call()


func _on_answered(why: String) -> void:
	if why == "unknown_player":
		# the secret stays in its file until there is a new one: the server may
		# only be running with the wrong data
		_account.secret = ""
		_show_rows()
	if not why.is_empty():
		_say(OnlineWords.say(why), UiKit.WARN)
		for b: Button in _asking:
			b.disabled = false
		return
	_settings.old_player_id = ""
	_settings.old_player_at = ""
	if _account.exists():
		_keep_name(_account.name)
	_settings.save()
	_say(tr("the name %s is yours.") % _account.name if _account.exists() else "your name and your runs are off the server.", UiKit.GOOD)
	_show_account()


func _keep_name(typed: String) -> String:
	_settings.player_name = OnlineAccount.clean_name(typed)
	_settings.save()
	return _settings.player_name


func _say(text: String, color: Color = UiKit.TEXT_DIM) -> void:
	_said.text = text
	_said.add_theme_color_override("font_color", color)


func _line(list: Container, text: String, color: Color = UiKit.TEXT_DIM) -> Label:
	var l: Label = UiKit.label(text, 14, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_child(l)
	return l


func _button(row: HBoxContainer, text: String) -> Button:
	var b: Button = UiKit.button(text, 16, Vector2(110, 36))
	row.add_child(b)
	_asking.append(b)
	return b


func _field(row: HBoxContainer, value: String, hint: String, max_len: int) -> LineEdit:
	var edit: LineEdit = LineEdit.new()
	edit.text = value
	edit.placeholder_text = hint
	edit.max_length = max_len
	edit.custom_minimum_size = Vector2(320, 36)
	edit.add_theme_font_size_override("font_size", 16)
	row.add_child(edit)
	return edit


## when the field is left or enter is pressed, and something else is in it.
func _when_done(edit: LineEdit, act: Callable) -> void:
	var last: Array[String] = [edit.text]
	var done: Callable = func(_text: String = "") -> void:
		if edit.text != last[0]:
			last[0] = edit.text
			act.call()
	edit.text_submitted.connect(done)
	edit.focus_exited.connect(done)
