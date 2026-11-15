extends "res://tests/unit/test_case.gd"

# boss rush: the player picks who to fight and how many times round. the
# lineup arrives from a menu, a save file or another peer, so whatever it
# holds has to come out as a playable run.

const T: Dictionary = RoomDefinitions.RoomType
const ALL: int = 7


func before_each() -> void:
	if FileAccess.file_exists(PlayerProfile.save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PlayerProfile.save_path))


func _gen(bosses: Variant, level: Variant, seed_value: int = 77) -> Array:
	return RoomGenerator.generate({"mode": RunData.MODE_BOSS_RUSH, "seed": seed_value, "rush_bosses": bosses, "rush_level": level})


func _boss_rooms(floors: Array) -> Array:
	var out: Array = []
	for options: Array in floors:
		var room: RunData.RoomData = options[0]
		if room.type == T.BOSS:
			out.append(room)
	return out


func _ids(floors: Array) -> Array:
	var out: Array = []
	for room: RunData.RoomData in _boss_rooms(floors):
		out.append(room.boss_id)
	return out


func _run_with(bosses: Variant, level: int, won: bool) -> RunData:
	var cfg: Dictionary = {"mode": RunData.MODE_BOSS_RUSH, "seed": 5, "rush_bosses": bosses, "rush_level": level}
	var manager: RunManager = RunManager.new()
	manager.start_run(cfg)
	var data: RunData = manager.data
	data.status = RunData.RunStatus.COMPLETED if won else RunData.RunStatus.FAILED
	manager.free()
	return data


func test_roster_is_complete() -> void:
	eq(RoomGenerator.RUSH_BOSSES.size(), ALL, "seven bosses")
	eq(RoomGenerator.RUSH_LEVEL_NAMES.size(), RoomGenerator.RUSH_LEVELS, "a name for every level")
	eq(RoomGenerator.RUSH_LEVEL_TEXT.size(), RoomGenerator.RUSH_LEVELS, "a line for every level")


func test_lineup_is_cleaned_up() -> void:
	var full: Array[StringName] = RoomGenerator.rush_lineup([])
	eq(full.size(), ALL, "nothing chosen means everyone")
	eq(RoomGenerator.rush_lineup(null).size(), ALL, "null means everyone")
	eq(RoomGenerator.rush_lineup("titan").size(), ALL, "a bare string is not a list")
	eq(RoomGenerator.rush_lineup(42).size(), ALL, "a number is not a list")
	eq(RoomGenerator.rush_lineup(["nobody", "", 7, null]).size(), ALL, "a list of rubbish means everyone")
	eq(Array(RoomGenerator.rush_lineup(["titan", "warden"])), [&"warden", &"titan"], "always the rush's own order")
	eq(Array(RoomGenerator.rush_lineup(["choir", "choir", "choir"])), [&"choir"], "each boss once")
	eq(Array(RoomGenerator.rush_lineup(["core", "dragon", " stalker "])), [&"stalker", &"core"], "unknown names dropped, spaces trimmed")
	eq(Array(RoomGenerator.rush_lineup(PackedStringArray(["harrower"]))), [&"harrower"], "a packed array works")
	eq(Array(RoomGenerator.rush_lineup([&"matriarch"])), [&"matriarch"], "string names work")
	for id: StringName in full:
		check(BossDefs.exists(id), "%s is a real boss" % id)


func test_level_is_clamped() -> void:
	eq(RoomGenerator.rush_level(1), 1, "one")
	eq(RoomGenerator.rush_level(3), 3, "three")
	eq(RoomGenerator.rush_level(0), 1, "zero is one")
	eq(RoomGenerator.rush_level(-4), 1, "negative is one")
	eq(RoomGenerator.rush_level(99), 3, "too many is three")
	eq(RoomGenerator.rush_level(2.0), 2, "a float")
	eq(RoomGenerator.rush_level("2"), 2, "a string")
	eq(RoomGenerator.rush_level("lots"), 1, "rubbish is one")
	eq(RoomGenerator.rush_level(null), 1, "null is one")
	eq(RoomGenerator.rush_fights(7, 3), 21, "the longest rush is 21 fights")
	eq(RoomGenerator.rush_fights(0, 0), 1, "never fewer than one fight")


func test_default_rush_is_unchanged() -> void:
	var plain: Array = RoomGenerator.generate({"mode": RunData.MODE_BOSS_RUSH, "seed": 77})
	eq(plain.size(), ALL * 2, "a prep room and a fight for each")
	eq(_ids(plain), Array(RoomGenerator.RUSH_BOSSES), "everyone, in order")
	for room: RunData.RoomData in _boss_rooms(plain):
		eq(room.boss_tier(), 1, "first time round is the ordinary boss")
		check(not room.metadata.has("boss_tier"), "and carries no tier mark")


func test_chosen_lineup_is_what_you_fight() -> void:
	var floors: Array = _gen(["titan", "warden", "choir"], 1)
	eq(floors.size(), 6, "three bosses is six rooms")
	eq(_ids(floors), [&"warden", &"choir", &"titan"], "the three chosen, in the rush's order")
	var one: Array = _gen(["core"], 1)
	eq(one.size(), 2, "one boss is two rooms")
	eq(_ids(one), [&"core"], "just the core")
	for i: int in floors.size():
		var room: RunData.RoomData = floors[i][0]
		eq(floors[i].size(), 1, "boss rush has no choices")
		eq(room.floor_index, i, "floor indices run in order")
		eq(room.type, T.RECOVERY if i % 2 == 0 else T.BOSS, "prep room then boss")
		if room.type == T.RECOVERY:
			eq(room.reward, RoomDefinitions.REWARD_RARE, "the prep room pays a rare upgrade")
			check(room.metadata.get("double_reward", false), "twice")


func test_later_rounds_bring_harder_bosses() -> void:
	for level: int in [2, 3]:
		var floors: Array = _gen(["warden", "stalker"], level)
		var bosses: Array = _boss_rooms(floors)
		eq(bosses.size(), 2 * level, "level %d: every boss %d times" % [level, level])
		for i: int in bosses.size():
			var room: RunData.RoomData = bosses[i]
			eq(room.boss_tier(), i / 2 + 1, "round %d is tier %d" % [i / 2 + 1, i / 2 + 1])
			eq(room.boss_id, [&"warden", &"stalker"][i % 2], "the same lineup each round")
		# the same boss is harder each time it returns
		for i: int in range(2, bosses.size()):
			check((bosses[i] as RunData.RoomData).difficulty > (bosses[i - 2] as RunData.RoomData).difficulty,
				"level %d: fight %d is harder than the same boss a round earlier" % [level, i])
	var full: Array = _gen([], 3)
	eq(_boss_rooms(full).size(), 21, "everyone, three times")
	eq(full.size(), 42, "42 rooms")


func test_titles_name_the_tier() -> void:
	var bosses: Array = _boss_rooms(_gen(["warden"], 3))
	eq((bosses[0] as RunData.RoomData).title(), "brood warden", "first round")
	eq((bosses[1] as RunData.RoomData).title(), "risen brood warden", "second round")
	eq((bosses[2] as RunData.RoomData).title(), "apex brood warden", "third round")
	eq(BossBase.tier_title("the choir", 1), "the choir", "tier 1 has no prefix")
	eq(BossBase.tier_title("the choir", 2), "the risen choir", "the article stays in front")
	eq(BossBase.tier_title("the harrower", 3), "the apex harrower", "for apex too")
	eq(BossBase.tier_title("the choir", 9), "the choir", "an unknown tier has no prefix")
	var room: RunData.RoomData = RunData.RoomData.new()
	room.metadata["boss_tier"] = 40
	eq(room.boss_tier(), 3, "a tier from elsewhere is clamped")
	room.metadata["boss_tier"] = -2
	eq(room.boss_tier(), 1, "from below too")


func test_same_setup_same_run_on_every_peer() -> void:
	var a: Array = _gen(["titan", "harrower"], 2, 31)
	# the host sends strings in any order; the client must build the same thing
	var b: Array = _gen(PackedStringArray(["harrower", "titan"]), 2.0, 31)
	eq(a.size(), b.size(), "same length")
	for i: int in a.size():
		var ra: RunData.RoomData = a[i][0]
		var rb: RunData.RoomData = b[i][0]
		eq(ra.id, rb.id, "room %d id" % i)
		eq(ra.boss_id, rb.boss_id, "room %d boss" % i)
		eq(ra.seed_value, rb.seed_value, "room %d seed" % i)
		eq(ra.biome, rb.biome, "room %d biome" % i)
		near(ra.difficulty, rb.difficulty, "room %d difficulty" % i)


func test_tier_changes_how_a_boss_fights() -> void:
	for id: StringName in RoomGenerator.RUSH_BOSSES:
		var plain: BossBase = BossDefs.create(id)
		var risen: BossBase = BossDefs.create(id)
		var apex: BossBase = BossDefs.create(id)
		if not check(plain != null and risen != null and apex != null, "%s can be built" % id):
			continue
		var base_cooldown: float = plain.attack_cooldown
		plain.set_tier(1)
		risen.set_tier(2)
		apex.set_tier(3)
		eq(plain.title, BossDefs.display_name(id), "%s: tier 1 keeps its name" % id)
		near(plain.attack_cooldown, base_cooldown, "%s: tier 1 keeps its pace" % id)
		check(risen.title.contains("risen "), "%s: risen is named so" % id)
		check(apex.title.contains("apex "), "%s: apex is named so" % id)
		check(risen.attack_cooldown < base_cooldown, "%s: risen attacks more often" % id)
		check(apex.attack_cooldown < risen.attack_cooldown, "%s: apex more often still" % id)
		check(risen.phase_thresholds[0] > 0.66, "%s: risen turns sooner" % id)
		near(apex.phase_thresholds[0], 1.0, "%s: apex opens in its second phase" % id)
		check(apex.phase_thresholds[1] < apex.phase_thresholds[0], "%s: apex still has a last phase to reach" % id)
		plain.free()
		risen.free()
		apex.free()


func test_shards_are_paid_by_the_fight() -> void:
	var full: int = MetaProgression.calculate_shards(_run_with([], 1, true), 0, false).completed
	eq(full, 50, "the whole roster once pays what it always did")
	eq(MetaProgression.calculate_shards(_run_with(["warden"], 1, true), 0, false).completed, 7, "one boss pays a seventh")
	eq(MetaProgression.calculate_shards(_run_with([], 2, true), 0, false).completed, 100, "twice round pays double")
	eq(MetaProgression.calculate_shards(_run_with([], 3, true), 0, false).completed, 150, "three times round pays triple")
	check(not MetaProgression.calculate_shards(_run_with([], 3, false), 0, false).has("completed"), "losing pays no completion bonus")


func test_only_the_whole_roster_counts_as_a_win() -> void:
	var profile: PlayerProfile = PlayerProfile.new()
	var short_run: RunData = _run_with(["warden"], 1, true)
	eq(short_run.metadata.get("rush_full"), false, "one boss is not the full roster")
	profile.update_from_run(short_run, 0, false)
	eq(profile.boss_rush_wins, 0, "a one-boss rush is not a boss rush win")
	eq(profile.runs_completed, 1, "it is still a completed run")
	var earned: Array[Dictionary] = MetaProgression.check_achievements(profile, short_run, 0, {})
	for a: Dictionary in earned:
		ne(a.id, "rush_hour", "and does not earn the boss rush achievement")

	var long_run: RunData = _run_with([], 2, true)
	eq(long_run.metadata.get("rush_full"), true, "everyone is the full roster")
	eq(long_run.metadata.get("rush_level"), 2, "the level is recorded")
	profile.update_from_run(long_run, 0, false)
	eq(profile.boss_rush_wins, 1, "the full roster counts")
	var ids: Array = []
	for a: Dictionary in MetaProgression.check_achievements(profile, long_run, 0, {}):
		ids.append(a.id)
	check(ids.has("rush_hour"), "and earns the achievement")


func test_setup_is_saved_with_the_profile() -> void:
	var p: PlayerProfile = PlayerProfile.new()
	p.loadout = WeaponDefs.sanitize_loadout([])
	p.rush_lineup = PackedStringArray(["titan", "choir"])
	p.rush_level = 3
	p.save()
	var l: PlayerProfile = PlayerProfile.load_profile()
	eq(Array(RoomGenerator.rush_lineup(l.rush_lineup)), [&"choir", &"titan"], "the lineup comes back")
	eq(l.rush_level, 3, "the level comes back")

	# a save with rubbish in it falls back to everyone, once round
	var config: ConfigFile = ConfigFile.new()
	config.load(PlayerProfile.save_path)
	config.set_value("boss_rush", "lineup", ["dragon", 5])
	config.set_value("boss_rush", "level", 80)
	config.save(PlayerProfile.save_path)
	var bad: PlayerProfile = PlayerProfile.load_profile()
	eq(bad.rush_lineup.size(), 0, "rubbish means everyone (stored as nothing)")
	eq(RoomGenerator.rush_lineup(bad.rush_lineup).size(), ALL, "which is the whole roster")
	eq(bad.rush_level, 3, "the level is clamped")
	eq(PlayerProfile.new().rush_level, 1, "a fresh profile plays once round")


func test_summary_line() -> void:
	eq(BossRushPanel.summary_text(7, 1), "7 bosses  ·  the cull  ·  7 fights", "the default")
	check(BossRushPanel.summary_text(1, 2).begins_with("1 boss  ·  the return  ·  2 fights"), "one boss, twice")
	check(BossRushPanel.summary_text(3, 1).contains("does not count"), "a short lineup says so")
	check(not BossRushPanel.summary_text(7, 3).contains("does not count"), "the full roster does not")
