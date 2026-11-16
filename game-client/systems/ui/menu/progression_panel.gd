class_name ProgressionPanel
extends Control

# the shard shop and record book: permanent upgrades, unlocks (weapon
# variants, perks, cosmetics), achievements, lifetime stats, and a codex of
# everything a run can offer.

signal closed
signal profile_changed

const TABS: Array[String] = ["upgrades", "unlocks", "achievements", "stats", "history", "codex", "leaderboard"]
## the modes the leaderboard tab can show, "" being every mode
const BOARD_MODES: Array[String] = ["", "standard", "sprint", "boss_rush", "boss_rush_custom", "endless", "daily", "onslaught", "tempest", "hunt", "draft", "deadline"]
const CODEX_ORDER: Array[StringName] = [
	UpgradeDefinitions.RARITY_COMMON, UpgradeDefinitions.RARITY_RARE,
	UpgradeDefinitions.RARITY_EPIC, UpgradeDefinitions.RARITY_CURSED,
]

var _profile: PlayerProfile
var _tab: String = "upgrades"
var _board_mode: int = 0
var _board: LeaderboardClient
var _tab_row: HBoxContainer
var _list: VBoxContainer
var _shards_label: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	visible = false

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 70)
	margin.add_theme_constant_override("margin_top", 60)
	margin.add_theme_constant_override("margin_bottom", 60)
	margin.add_theme_constant_override("margin_right", 70)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(margin)

	var panel: PanelContainer = PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.custom_minimum_size = Vector2(860, 0)
	margin.add_child(panel)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.add_child(col)

	var head: HBoxContainer = HBoxContainer.new()
	col.add_child(head)
	var title: Label = UiKit.label("progression", 34, UiKit.ACCENT, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_shards_label = UiKit.label("", 20, UiKit.ACCENT, true)
	head.add_child(_shards_label)

	_tab_row = HBoxContainer.new()
	_tab_row.add_theme_constant_override("separation", 8)
	col.add_child(_tab_row)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 560)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_list)

	var back: Button = UiKit.button("back", 18, Vector2(180, 44))
	back.pressed.connect(_close)
	col.add_child(back)


func open(profile: PlayerProfile) -> void:
	_profile = profile
	visible = true
	_rebuild()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	visible = false
	closed.emit()


func _rebuild() -> void:
	_shards_label.text = "%d shards" % _profile.fracture_shards
	for child: Node in _tab_row.get_children():
		child.queue_free()
	for child: Node in _list.get_children():
		child.queue_free()

	for name: String in TABS:
		var b: Button = UiKit.button(name, 16, Vector2(126, 42))
		if name == _tab:
			b.add_theme_stylebox_override("normal", UiKit.box(Color(0.14, 0.2, 0.15), UiKit.ACCENT, 2, 6))
		var tab_name: String = name
		b.pressed.connect(func() -> void:
			_tab = tab_name
			_rebuild())
		_tab_row.add_child(b)

	match _tab:
		"upgrades": _build_upgrades()
		"unlocks": _build_unlocks()
		"achievements": _build_achievements()
		"stats": _build_stats()
		"codex": _build_codex()
		"history": _build_history()
		"leaderboard": _build_leaderboard()


func _build_upgrades() -> void:
	for entry: Dictionary in MetaProgression.META_CATALOG:
		var level: int = _profile.get_meta_level(entry.id)
		var max_level: int = int(entry.max_level)
		var maxed: bool = level >= max_level
		var cost: int = MetaProgression.get_upgrade_cost(entry.id, level)
		var footer: String = "level %d / %d" % [level, max_level]
		footer += "   ·   maxed" if maxed else "   ·   next: %d shards" % cost
		var card: Button = UiKit.card(entry.name, entry.description, UiKit.WARN if maxed else UiKit.ACCENT, footer)
		card.custom_minimum_size = Vector2(0, 84)
		card.disabled = not MetaProgression.can_purchase(_profile, entry.id)
		var id: String = entry.id
		card.pressed.connect(func() -> void:
			if MetaProgression.purchase(_profile, id):
				Game.sfx(&"upgrade_pick", -4.0)
				profile_changed.emit()
				_rebuild())
		_list.add_child(card)


func _build_unlocks() -> void:
	var last_category: String = ""
	for entry: Dictionary in MetaProgression.unlock_catalog:
		var category: String = entry.category
		# weapons and skins are bought in the armory, next to their previews
		if category == "weapon" or category == "skin":
			continue
		if category != last_category:
			last_category = category
			_list.add_child(UiKit.label(category.replace("_", " ") + "s", 16, UiKit.TEXT_DIM, true))
		var owned: bool = _profile.has_unlock(entry.id)
		var req: String = MetaProgression.requirement_text(entry.get("requirement", ""))
		var met: bool = MetaProgression.is_requirement_met(_profile, entry.id)
		var footer: String = "owned" if owned else "%d shards" % int(entry.cost)
		if not owned and not req.is_empty():
			footer += "   ·   needs %s%s" % [req, "" if met else " (not yet)"]
		var card: Button = UiKit.card(entry.name, entry.description, UiKit.WARN if owned else UiKit.ACCENT, footer)
		card.custom_minimum_size = Vector2(0, 84)
		card.disabled = owned or not MetaProgression.can_unlock(_profile, entry.id)
		var id: String = entry.id
		card.pressed.connect(func() -> void:
			if MetaProgression.purchase_unlock(_profile, id):
				Game.sfx(&"upgrade_pick", -4.0)
				profile_changed.emit()
				_rebuild())
		_list.add_child(card)


func _build_achievements() -> void:
	var earned: int = 0
	for a: Dictionary in MetaProgression.ACHIEVEMENTS:
		if _profile.achievements.has(a.id):
			earned += 1
	_list.add_child(UiKit.label("%d of %d earned" % [earned, MetaProgression.ACHIEVEMENTS.size()], 16, UiKit.TEXT_DIM))
	for a: Dictionary in MetaProgression.ACHIEVEMENTS:
		var done: bool = _profile.achievements.has(a.id)
		var card: Button = UiKit.card(a.name, a.description, UiKit.WARN if done else UiKit.TEXT_DIM,
			"earned" if done else "reward: %d shards" % int(a.reward))
		card.custom_minimum_size = Vector2(0, 78)
		card.disabled = true
		_list.add_child(card)


func _build_stats() -> void:
	var lines: PackedStringArray = _profile.get_stat_summary()
	lines.append("time played: %d h %02d m" % [int(_profile.total_time_played) / 3600, (int(_profile.total_time_played) % 3600) / 60])
	lines.append("essence gathered: %d" % _profile.total_essence)
	lines.append("sprint wins: %d   ·   boss rush wins: %d" % [_profile.sprint_wins, _profile.boss_rush_wins])
	lines.append("best daily kills: %d" % _profile.daily_best_kills)
	for line: String in lines:
		_list.add_child(UiKit.label(line, 19, UiKit.TEXT))


## the last runs, newest first. a seed can be copied to play the same run again.
func _build_history() -> void:
	if _profile.run_history.is_empty():
		_list.add_child(UiKit.label("no runs yet. every run you finish or lose is listed here.", 17, UiKit.TEXT_DIM))
		return
	_list.add_child(UiKit.label("your last %d runs. click one to copy its seed." % _profile.run_history.size(), 16, UiKit.TEXT_DIM))
	for entry: Dictionary in _profile.run_history:
		var mode: String = GameModeManager.run_mode_name(StringName(entry.mode))
		var rooms: String = "%d / %d rooms" % [entry.rooms, entry.total] if int(entry.total) > 0 else "%d rooms" % entry.rooms
		var extra: PackedStringArray = PackedStringArray()
		if entry.difficulty != "standard":
			extra.append(String(entry.difficulty))
		if int(entry.ascension) > 0:
			extra.append("ascension %d" % entry.ascension)
		var title: String = "%s  ·  %s" % ["won" if entry.won else "fell", mode]
		var body: String = "%s   ·   %d kills   ·   best combo %d   ·   %s%s" % [
			rooms, entry.kills, entry.combo, UiKit.format_time(float(entry.time)),
			("   ·   " + ", ".join(extra)) if not extra.is_empty() else ""]
		var card: Button = UiKit.card(title, body, UiKit.GOOD if entry.won else UiKit.TEXT_DIM, "%s   ·   seed %d" % [entry.date, entry.seed])
		card.custom_minimum_size = Vector2(0, 78)
		var seed_text: String = str(entry.seed)
		card.pressed.connect(func() -> void:
			DisplayServer.clipboard_set(seed_text)
			var watch: Node = get_node_or_null("/root/AppWatch")
			if watch:
				watch.toast("seed %s copied" % seed_text))
		_list.add_child(card)


## the online board, when a server is set under settings.
func _build_leaderboard() -> void:
	var settings: GameSettings = GameSettings.load_settings()
	var mode: String = BOARD_MODES[_board_mode]
	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	_list.add_child(top)
	var pick: Button = UiKit.button("mode: %s" % ("every mode" if mode.is_empty() else mode.replace("_", " ")), 16, Vector2(240, 38))
	pick.pressed.connect(func() -> void:
		_board_mode = (_board_mode + 1) % BOARD_MODES.size()
		_rebuild())
	top.add_child(pick)
	if LeaderboardClient.base_url(settings.online_server()).is_empty():
		_list.add_child(UiKit.label("no server set. the board is optional: under settings, online, add the address of a server running the backend in this project, and a name.", 17, UiKit.TEXT_DIM))
		return
	var status: Label = UiKit.label("asking the server ...", 16, UiKit.TEXT_DIM)
	_list.add_child(status)
	if not is_instance_valid(_board):
		_board = LeaderboardClient.new()
		add_child(_board)
	var asked_tab: String = _tab
	var asked_mode: int = _board_mode
	_board.fetch(settings, mode, 20)
	var reply: Array = await _board.board_loaded
	# the player may have moved on while the answer was on its way
	if not is_instance_valid(status) or _tab != asked_tab or _board_mode != asked_mode:
		return
	var rows: Array = reply[0]
	var err: String = reply[1]
	if not err.is_empty():
		status.text = err
		return
	status.text = "best run of each player" if not rows.is_empty() else "nobody on this board yet"
	for row: Variant in rows:
		if not row is Dictionary:
			continue
		var r: Dictionary = row
		var line: String = "%2d   %s   %d   ·   %d rooms   ·   %d kills   ·   %s%s" % [
			int(r.get("rank", 0)), str(r.get("username", "?")), int(r.get("score", 0)), int(r.get("level", 0)),
			int(r.get("enemies_killed", 0)), UiKit.format_time(float(r.get("duration", 0))),
			("   ·   " + str(r.get("mode", "")).replace("_", " ")) if mode.is_empty() else ""]
		var mine: bool = str(r.get("username", "")) == LeaderboardClient.clean_name(settings.leaderboard_name)
		_list.add_child(UiKit.label(line, 18, UiKit.ACCENT if mine else UiKit.TEXT))


## every upgrade and mutation a run can offer, to read before meeting them.
func _build_codex() -> void:
	_list.add_child(UiKit.label("%d upgrades can turn up in a run. a weapon's own upgrades only appear while you carry it." % UpgradeDefinitions.CATALOG.size(), 16, UiKit.TEXT_DIM))
	# narrows the list as you type: name, description or weapon
	var search: LineEdit = LineEdit.new()
	search.placeholder_text = "search: a name, a word, a weapon..."
	search.custom_minimum_size = Vector2(0, 38)
	search.add_theme_font_size_override("font_size", 16)
	search.text_changed.connect(_filter_codex)
	_list.add_child(search)
	for rarity: StringName in CODEX_ORDER:
		var color: Color = UpgradeDefinitions.RARITY_COLOR[rarity]
		var entries: Array[Dictionary] = []
		for u: Dictionary in UpgradeDefinitions.CATALOG:
			if u.get("rarity", UpgradeDefinitions.RARITY_COMMON) == rarity:
				entries.append(u)
		_list.add_child(UiKit.label("%s  ·  %d" % [rarity, entries.size()], 18, color, true))
		for u: Dictionary in entries:
			var notes: PackedStringArray = PackedStringArray()
			var weapon: StringName = u.get("weapon", &"")
			if weapon != &"":
				notes.append(WeaponDefs.display_name(weapon))
			var most: int = UpgradeDefinitions.max_stacks(u)
			if most > 1:
				notes.append("stacks up to %d" % most)
			_list.add_child(_codex_card(u.name, u.description, color, "  ·  ".join(notes)))

	_list.add_child(UiKit.label("mutations  ·  %d" % MutationDefinitions.CATALOG.size(), 18, UiKit.WARN, true))
	for m: Dictionary in MutationDefinitions.CATALOG:
		_list.add_child(_codex_card(m.name, "%s, but %s" % [m.upside, m.downside], UiKit.WARN, ""))


## a card that is only there to be read.
func _codex_card(title: String, body: String, edge: Color, footer: String) -> Button:
	var card: Button = UiKit.card(title, body, edge, footer)
	card.set_meta("search", ("%s %s %s" % [title, body, footer]).to_lower())
	card.custom_minimum_size = Vector2(0, 74 if footer.is_empty() else 92)
	card.focus_mode = Control.FOCUS_NONE
	return card


## shows only the codex cards that hold every word typed; headings stay.
func _filter_codex(text: String) -> void:
	var words: PackedStringArray = text.to_lower().split(" ", false)
	for child: Node in _list.get_children():
		if not child.has_meta("search"):
			continue
		var hay: String = String(child.get_meta("search"))
		var show: bool = true
		for w: String in words:
			if not hay.contains(w):
				show = false
				break
		(child as Control).visible = show
