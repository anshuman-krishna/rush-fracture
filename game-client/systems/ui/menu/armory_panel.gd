class_name ArmoryPanel
extends MenuPanel

# the armory: choose the three weapons you carry and the skin you wear.
# weapons and skins you don't own yet can be bought here with shards once
# their requirement is met.

signal preview_requested(model_path: String, skin: StringName)
signal profile_changed

var _profile: PlayerProfile
var _selected_slot: int = 0
var _slots_row: HBoxContainer
var _weapon_list: VBoxContainer
var _skin_row: HFlowContainer
var _shards_label: Label
var _detail: Label


func _ready() -> void:
	_build_frame("armory", 820.0)
	_shards_label = UiKit.label("", 20, UiKit.ACCENT, true)
	_head.add_child(_shards_label)
	_column.add_child(UiKit.label("loadout: pick a slot, then pick a weapon for it", 15, UiKit.TEXT_DIM))
	_slots_row = HBoxContainer.new()
	_slots_row.add_theme_constant_override("separation", 10)
	_column.add_child(_slots_row)
	_weapon_list = _add_list()
	_column.add_child(UiKit.label("skin", 15, UiKit.TEXT_DIM))
	_skin_row = HFlowContainer.new()
	_skin_row.add_theme_constant_override("h_separation", 8)
	_skin_row.add_theme_constant_override("v_separation", 8)
	_column.add_child(_skin_row)
	_detail = UiKit.label("", 15, UiKit.TEXT_DIM)
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_column.add_child(_detail)
	_add_way_out()


func open(profile: PlayerProfile) -> void:
	_profile = profile
	_selected_slot = 0
	_appear()
	_rebuild()
	_preview(_profile.loadout[_selected_slot])


func _rebuild() -> void:
	_shards_label.text = tr_n("%d shard", "%d shards", _profile.fracture_shards) % _profile.fracture_shards
	for row: Container in [_slots_row, _weapon_list, _skin_row]:
		UiKit.empty(row)

	for i: int in WeaponDefs.LOADOUT_SIZE:
		var id: StringName = _profile.loadout[i]
		var b: Button = UiKit.button("%d   %s" % [i + 1, WeaponDefs.display_name(id)], 18, Vector2(250, 50))
		if i == _selected_slot:
			b.add_theme_stylebox_override("normal", UiKit.box(Color(0.14, 0.2, 0.15), UiKit.ACCENT, 2, 6))
		var slot: int = i
		b.pressed.connect(func() -> void:
			_selected_slot = slot
			_rebuild()
			_preview(_profile.loadout[slot]))
		_slots_row.add_child(b)

	for id: StringName in WeaponDefs.ORDER:
		_weapon_list.add_child(_weapon_card(id))
	for id: StringName in Skins.PLAYER_SKINS:
		_skin_row.add_child(_skin_button(id))


func _weapon_card(id: StringName) -> Control:
	var def: Dictionary = WeaponDefs.CATALOG[id]
	var owned: bool = _profile.owns_weapon(id)
	var equipped_at: int = _profile.loadout.find(id)
	var footer: PackedStringArray = [tr(def.role)]
	var edge: Color = UiKit.ACCENT if owned else UiKit.TEXT_DIM
	if equipped_at >= 0:
		footer.append(tr("in slot %d") % (equipped_at + 1))
		edge = UiKit.WARN
	elif owned:
		footer.append(tr("click to equip in slot %d") % (_selected_slot + 1))
	else:
		footer.append(tr_n("%d shard", "%d shards", def.cost) % def.cost)
		footer.append_array(MetaProgression.still_needed(_profile, String(id)))
	var body: String = tr(def.description) + "\n" + Words.about(tr(def.special), tr(def.special_text))
	var card: Button = UiKit.card(def.name, body, edge, "   ·   ".join(footer))
	card.mouse_entered.connect(func() -> void: _preview(id))
	card.focus_entered.connect(func() -> void: _preview(id))
	if owned:
		card.pressed.connect(func() -> void:
			_profile.set_loadout_slot(_selected_slot, id)
			_profile.save()
			Game.sfx(&"ui_select", -6.0)
			profile_changed.emit()
			_rebuild())
	else:
		card.disabled = not MetaProgression.can_unlock(_profile, String(id))
		card.pressed.connect(func() -> void:
			if MetaProgression.purchase_unlock(_profile, String(id)):
				Game.sfx(&"upgrade_pick", -4.0)
				profile_changed.emit()
				_rebuild())
	return card


func _skin_button(id: StringName) -> Control:
	var owned: bool = _profile.owns_skin(id)
	var entry: Dictionary = MetaProgression.unlock_entry("skin:%s" % String(id))
	var text: String = Skins.display_name(id)
	if not owned:
		text += "  (%d)" % int(entry.get("cost", 0))
	var b: Button = UiKit.button(text, 16, Vector2(170, 42))
	var swatch: Color = Skins.accent(id)
	b.add_theme_color_override("font_color", swatch if owned else UiKit.TEXT_DIM)
	if _profile.skin == id:
		b.add_theme_stylebox_override("normal", UiKit.box(Color(0.12, 0.14, 0.14), swatch, 2, 6))
	var show: Callable = func() -> void:
		_preview(_profile.loadout[_selected_slot], id)
		if not owned:
			var about: PackedStringArray = [tr(entry.description)]
			about.append_array(MetaProgression.still_needed(_profile, entry.id))
			_detail.text = Words.about(Skins.display_name(id), "   ·   ".join(about))
		else:
			_detail.text = ""
	b.mouse_entered.connect(show)
	b.focus_entered.connect(show)
	if owned:
		b.pressed.connect(func() -> void:
			_profile.skin = id
			_profile.save()
			Game.sfx(&"ui_select", -6.0)
			profile_changed.emit()
			_rebuild()
			_preview(_profile.loadout[_selected_slot]))
	else:
		b.disabled = not MetaProgression.can_unlock(_profile, "skin:%s" % String(id))
		b.pressed.connect(func() -> void:
			if MetaProgression.purchase_unlock(_profile, "skin:%s" % String(id)):
				_profile.skin = id
				_profile.save()
				Game.sfx(&"upgrade_pick", -4.0)
				profile_changed.emit()
				_rebuild())
	return b


func _preview(weapon_id: StringName, skin: Variant = null) -> void:
	var use_skin: StringName = _profile.skin if skin == null else StringName(String(skin))
	preview_requested.emit("res://assets/models/grafted-brood-%s.glb" % String(weapon_id), use_skin)
