class_name RunSummaryUI
extends UiModal

# the end-of-run screen: outcome, the numbers, the build that got there,
# shards earned and where they came from, anything unlocked, and what to do next.

signal restart_requested
signal menu_requested
signal race_requested(seed_value: int)

## what MetaProgression.calculate_shards pays for, and what it is called
const SHARDS_FOR: Dictionary[String, String] = {
	"kills": "kills", "rooms": "rooms", "bosses": "bosses", "elites": "elites", "completed": "completed",
	"combo_bonus": "combo", "essence": "essence", "ascension": "ascension", "pvp_win": "duel won",
}

var restart_button: Button
var menu_button: Button
## the run on the server's board, and the line about it. null: no server
var _report: RunReporter.Report
var _report_line: Label
var _over_line: Label


func _ready() -> void:
	panel_width = 860.0
	backdrop_alpha = 0.74
	super._ready()
	process_mode = Node.PROCESS_MODE_ALWAYS


## extras: shards_earned, shard_breakdown, achievements, best_combo,
## prev_best_kills, prev_best_combo, damage_dealt, crits, weak_hits,
## mode_name, ascension_unlocked (-1 if none), report (RunReporter.Report),
## session_over (why the others are gone, if they are), ghost (how the race
## against it went) and race_seed (0 when there is no ghost to go back to).
func show_summary(data: RunData, extras: Dictionary = {}) -> void:
	_clear_content()
	var won: bool = data.status == RunData.RunStatus.COMPLETED
	var cut_short: String = extras.get("session_over", "")
	var heading: String = "run complete" if won else ("you fell" if cut_short.is_empty() else "cut short")
	if data.is_endless():
		heading = tr("depth %d") % data.rooms_cleared
	var sub: String = String(extras.get("mode_name", ""))
	if data.difficulty != Difficulty.DEFAULT:
		sub += "  ·  %s" % Difficulty.display_name(data.difficulty)
	if data.ascension > 0:
		sub += "  ·  " + tr("ascension %d") % data.ascension
	if data.seed_value != 0:
		sub += "  ·  " + tr("seed %d") % data.seed_value
	_heading(heading, UiKit.GOOD if won else UiKit.DANGER, sub)

	# the four numbers people look for first, large
	var best_combo: int = int(extras.get("best_combo", 0))
	var prev_kills: int = int(extras.get("prev_best_kills", 0))
	var prev_combo: int = int(extras.get("prev_best_combo", 0))
	var big: HBoxContainer = HBoxContainer.new()
	big.alignment = BoxContainer.ALIGNMENT_CENTER
	big.add_theme_constant_override("separation", 54)
	_content.add_child(big)
	_big(big, UiKit.format_time(data.elapsed_time), "time")
	_big(big, "%d" % data.total_enemies_killed, "kills", prev_kills > 0 and data.total_enemies_killed > prev_kills)
	_big(big, "%d" % best_combo, "best combo", prev_combo > 0 and best_combo > prev_combo)
	_big(big, "%d / %d" % [data.rooms_cleared, data.total_rooms()] if not data.is_endless() else "%d" % data.rooms_cleared, "rooms")

	_rule()
	var grid: GridContainer = GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 4)
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_content.add_child(grid)
	_stat(grid, "bosses", "%d" % data.bosses_defeated)
	_stat(grid, "elites", "%d" % data.elites_killed)
	_stat(grid, "critical hits", "%d" % int(extras.get("crits", 0)))
	_stat(grid, "damage dealt", "%d" % int(extras.get("damage_dealt", 0)))
	_stat(grid, "damage taken", "%d" % data.damage_taken)
	_stat(grid, "weak-point hits", "%d" % int(extras.get("weak_hits", 0)))

	var strip: BuildStrip = BuildStrip.new()
	strip.set_build(data.chosen_upgrades, data.chosen_mutations)
	if not strip.is_empty():
		_note("what you were by the end", UiKit.TEXT_DIM, 14)
		_content.add_child(strip)
	else:
		strip.free()

	if data.run_tags.size() > 0:
		_note("  ·  ".join(data.run_tags), UiKit.WARN, 15)

	if not String(extras.get("ghost", "")).is_empty():
		_note(extras.ghost, Ghost.TINT, 16)

	var shards: int = int(extras.get("shards_earned", 0))
	if shards > 0:
		_rule()
		_title(tr_n("+%d shard", "+%d shards", shards) % shards, UiKit.ACCENT, 30)
		var parts: PackedStringArray = PackedStringArray()
		var breakdown: Dictionary = extras.get("shard_breakdown", {})
		for key: String in SHARDS_FOR:
			if int(breakdown.get(key, 0)) > 0:
				parts.append("%s %d" % [tr(SHARDS_FOR[key]), breakdown[key]])
		if not parts.is_empty():
			_note("  ·  ".join(parts), UiKit.TEXT_DIM, 14)

	if _report:
		_report.changed.disconnect(_show_report)
	_report = extras.get("report")
	if _report:
		_report_line = _note("", UiKit.TEXT_DIM, 16)
		_report.changed.connect(_show_report)
		_show_report()

	for a: Dictionary in extras.get("achievements", []):
		_note(tr("achievement: %s (+%d shards)") % [tr(a.name), a.reward], UiKit.WARN, 17)
	if int(extras.get("ascension_unlocked", -1)) > 0:
		_note(tr("ascension %d unlocked") % int(extras.ascension_unlocked), Color(1.0, 0.4, 0.9), 18)

	_over_line = _note("", UiKit.WARN, 16)
	_over_line.visible = false

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	_content.add_child(row)
	restart_button = UiKit.button("run it back", 19, Vector2(220, 50))
	restart_button.pressed.connect(func() -> void:
		hide_panel()
		restart_requested.emit())
	row.add_child(restart_button)
	var race_seed: int = int(extras.get("race_seed", 0))
	if race_seed != 0:
		var race: Button = UiKit.button("race your ghost", 19, Vector2(220, 50))
		race.pressed.connect(func() -> void:
			hide_panel()
			race_requested.emit(race_seed))
		row.add_child(race)
	if data.seed_value != 0:
		var copy_seed: Button = UiKit.button("copy seed", 19, Vector2(180, 50))
		var seed_text: String = str(data.seed_value)
		copy_seed.pressed.connect(func() -> void:
			DisplayServer.clipboard_set(seed_text)
			copy_seed.text = "copied")
		row.add_child(copy_seed)
	menu_button = UiKit.button("main menu", 19, Vector2(220, 50))
	menu_button.pressed.connect(func() -> void:
		hide_panel()
		menu_requested.emit())
	row.add_child(menu_button)

	_open()
	restart_button.grab_focus.call_deferred()
	if not cut_short.is_empty():
		session_over(cut_short)


## the others are gone: say why, and there is no more running it back.
func session_over(why: String) -> void:
	restart_button.disabled = true
	menu_button.grab_focus.call_deferred()
	_over_line.text = tr("the game with the others is over: %s.") % why
	_over_line.visible = true


func _show_report() -> void:
	var color: Color = UiKit.TEXT_DIM
	if _report.state == RunReporter.Report.State.COUNTED:
		color = UiKit.GOOD
	elif _report.state == RunReporter.Report.State.NOT_COUNTED and not _report.is_by_choice():
		color = UiKit.WARN
	_report_line.text = _report.sentence()
	_report_line.add_theme_color_override("font_color", color)


## a large number with a small spaced label under it.
func _big(row: HBoxContainer, value: String, title: String, is_record: bool = false) -> void:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	row.add_child(col)
	var v: Label = UiKit.label(value, 46, UiKit.WARN if is_record else UiKit.TEXT)
	v.add_theme_font_override("font", UiKit.font_title())
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(v)
	var t: Label = UiKit.label("%s  ·  %s" % [tr(title), tr("new best")] if is_record else title, 13, UiKit.WARN if is_record else UiKit.TEXT_DIM)
	t.add_theme_font_override("font", UiKit.font_tag())
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(t)


func _stat(grid: GridContainer, title: String, value: String) -> void:
	var name_label: Label = UiKit.label(title, 15, UiKit.TEXT_DIM)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	grid.add_child(name_label)
	var v: Label = UiKit.label(value, 18, UiKit.TEXT, true)
	v.custom_minimum_size = Vector2(90, 0)
	grid.add_child(v)
