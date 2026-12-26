class_name BenchUI
extends UiModal

# the training room's bench: which weapons, which upgrades and mutations, and
# what stands on the range.

enum Page { WEAPONS, UPGRADES, MUTATIONS, TARGETS }

const PAGE_NAMES: Array[String] = ["weapons", "upgrades", "mutations", "targets"]
const COLUMNS: int = 4
const LIST_HEIGHT: float = 520.0
const COLOR: Color = Color(0.62, 1.0, 0.36)

var _training: Training
var _page: Page = Page.WEAPONS
## the hand a picked weapon goes to
var _slot: int = 0
var _tabs: Array[Button] = []
var _list: VBoxContainer
var _about: Label
var _off_button: Button


func _init(training: Training) -> void:
	_training = training
	panel_width = 1240.0
	process_mode = Node.PROCESS_MODE_ALWAYS


func open() -> void:
	_clear_content()
	_heading("the bench", COLOR, "nothing in here is kept")
	_build_tabs()
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, LIST_HEIGHT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_content.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 10)
	scroll.add_child(_list)
	_about = _note("", UiKit.TEXT, 17)
	_about.custom_minimum_size = Vector2(0, 50)
	_build_footer()
	get_tree().paused = true
	_open()
	_show_page(_page)
	_tabs[_page].grab_focus.call_deferred()


func _build_tabs() -> void:
	var row: HBoxContainer = _card_row(10)
	_tabs.clear()
	for page: Page in Page.values():
		var tab: Button = UiKit.button(PAGE_NAMES[page], 18, Vector2(200, 44))
		tab.toggle_mode = true
		tab.pressed.connect(_show_page.bind(page))
		row.add_child(tab)
		_tabs.append(tab)


func _build_footer() -> void:
	var row: HBoxContainer = _card_row(12)
	_off_button = UiKit.button("", 16, Vector2(240, 42))
	_off_button.pressed.connect(func() -> void:
		if _page == Page.TARGETS:
			_training.clear_the_range()
		else:
			_training.take_everything_off()
		_show_page(_page))
	row.add_child(_off_button)
	var lesson: Button = UiKit.button("the lesson", 16, Vector2(200, 42))
	lesson.pressed.connect(func() -> void:
		_close()
		_training.lesson.begin())
	row.add_child(lesson)
	var back: Button = UiKit.button("back to the range", 16, Vector2(240, 42))
	back.pressed.connect(_close)
	row.add_child(back)


func _show_page(page: Page) -> void:
	_page = page
	for i: int in _tabs.size():
		_tabs[i].set_pressed_no_signal(i == page)
	_off_button.text = "clear the range" if page == Page.TARGETS else "take everything off"
	_about.text = ""
	for child: Node in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	match page:
		Page.WEAPONS: _list_weapons()
		Page.UPGRADES: _list_upgrades()
		Page.MUTATIONS: _list_mutations()
		Page.TARGETS: _list_targets()


func _grid() -> GridContainer:
	var grid: GridContainer = GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 8)
	_list.add_child(grid)
	return grid


func _tile(grid: Container, title: String, about: String, glyph: StringName, tint: Color) -> BenchTile:
	var tile: BenchTile = BenchTile.new(title, about, glyph, tint)
	tile.mouse_entered.connect(func() -> void: _about.text = about)
	tile.focus_entered.connect(func() -> void: _about.text = about)
	grid.add_child(tile)
	return tile


# --- pages ------------------------------------------------------------------------

func _list_weapons() -> void:
	_list.add_child(UiKit.label("pick a hand, then a weapon for it", 15, UiKit.TEXT_DIM))
	var hands: GridContainer = _grid()
	for i: int in _training.weapons.size():
		var id: StringName = _training.weapons[i]
		var hand: BenchTile = _tile(hands, "%d   %s" % [i + 1, WeaponDefs.display_name(id)], "", UiGlyphs.WEAPON_GLYPHS[id], UiKit.WARN)
		hand.lit = i == _slot
		hand.picked.connect(func() -> void:
			_slot = i
			_show_page(Page.WEAPONS))
	_list.add_child(HSeparator.new())
	var grid: GridContainer = _grid()
	for id: StringName in WeaponDefs.ORDER:
		var def: Dictionary = WeaponDefs.CATALOG[id]
		var tile: BenchTile = _tile(grid, def.name, tr(def.description) + "\n" + Words.about(tr(def.special), tr(def.special_text)),
				UiGlyphs.WEAPON_GLYPHS[id], COLOR)
		tile.lit = _training.weapons.has(id)
		tile.picked.connect(func() -> void:
			_training.carry(_slot, id)
			_show_page(Page.WEAPONS))


func _list_upgrades() -> void:
	var grid: GridContainer = _grid()
	for upgrade: Dictionary in UpgradeDefinitions.CATALOG:
		var weapon: StringName = upgrade.get("weapon", &"")
		if weapon != &"" and not _training.weapons.has(weapon):
			continue
		var tile: BenchTile = _tile(grid, upgrade.name, upgrade.description, UiGlyphs.for_upgrade(upgrade), UpgradeDefinitions.rarity_color(upgrade))
		tile.counts(_training.upgrades.get(upgrade.id, 0), UpgradeDefinitions.max_stacks(upgrade))
		tile.count_changed.connect(_training.set_upgrade.bind(upgrade.id))


func _list_mutations() -> void:
	var grid: GridContainer = _grid()
	for mutation: Dictionary in MutationDefinitions.CATALOG:
		var tile: BenchTile = _tile(grid, mutation.name, MutationDefinitions.description(mutation), &"helix", BuildStrip.MUTATION_COLOR)
		tile.counts(int(_training.mutations.has(mutation.type)), 1)
		tile.count_changed.connect(func(_count: int) -> void: _training.toggle_mutation(mutation.type))


func _list_targets() -> void:
	_list.add_child(UiKit.label("husks take everything and do nothing", 15, UiKit.TEXT_DIM))
	var husks: GridContainer = _grid()
	for kind: StringName in Dummy.KINDS:
		_target(husks, kind, Dummy.NAMES[kind], &"crosshair", UiKit.BONE)
	_list.add_child(HSeparator.new())
	_list.add_child(UiKit.label("the brood fights back", 15, UiKit.TEXT_DIM))
	var brood: GridContainer = _grid()
	for id: StringName in EnemyTypes.all_ids():
		_target(brood, id, EnemyTypes.display_name(id), &"skull", UiKit.DANGER)
	var elite: BenchTile = _tile(brood, "all of them elites", "bigger, tougher, and each with something of its own", &"crown", UiKit.GOLD)
	elite.counts(int(_training.elites), 1)
	elite.count_changed.connect(func(count: int) -> void: _training.set_elites(count > 0))


func _target(grid: GridContainer, id: StringName, title: String, glyph: StringName, tint: Color) -> void:
	var tile: BenchTile = _tile(grid, title, "", glyph, tint)
	tile.counts(_training.targets.get(id, 0), Training.MOST_OF_A_KIND)
	tile.count_changed.connect(func(count: int) -> void: _training.set_target(id, count))


# --- closing ----------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if _active and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause") or event.is_action_pressed("interact")):
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	get_tree().paused = false
	hide_panel()
