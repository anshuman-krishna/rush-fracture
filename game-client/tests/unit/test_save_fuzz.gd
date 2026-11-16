extends "res://tests/unit/test_case.gd"

# a save file can be hand-edited, half-written by another tool, or damaged.
# whatever is in it, loading must give back a usable profile and settings,
# never a script error. every key both files write is replaced in turn with
# values of the wrong type, then loaded.

var JUNK: Array = [[1, 2], {"a": 1}, "nonsense", 3.5, -999999999, true, null, Vector2(1, 2), PackedStringArray(["x"])]


func _fuzz(path: String, load_it: Callable) -> int:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.load(path)
	var tried: int = 0
	for section: String in cfg.get_sections():
		for key: String in cfg.get_section_keys(section):
			var original: Variant = cfg.get_value(section, key)
			for junk: Variant in JUNK:
				cfg.set_value(section, key, junk)
				cfg.save(path)
				var loaded: Variant = load_it.call()
				check(loaded != null, "%s/%s = %s still loads" % [section, key, str(junk)])
				tried += 1
			cfg.set_value(section, key, original)
	cfg.save(path)
	return tried


func test_profile_survives_junk() -> void:
	var p: PlayerProfile = PlayerProfile.new()
	p.fracture_shards = 50
	p.unlocks["x"] = true
	p.run_history.append(PlayerProfile._clean_history_entry({"mode": "sprint", "won": true}))
	p.save()
	var tried: int = _fuzz(PlayerProfile.save_path, func() -> Variant:
		var back: PlayerProfile = PlayerProfile.load_profile()
		# things the game does with a profile straight after loading it
		back.get_stat_summary()
		WeaponDefs.sanitize_loadout(back.loadout)
		return back)
	check(tried > 100, "every profile key was tried (%d loads)" % tried)


func test_settings_survive_junk() -> void:
	var s: GameSettings = GameSettings.new()
	s.leaderboard_url = "10.0.0.1:8080"
	s.key_bindings["jump"] = KEY_F
	s.save()
	var tried: int = _fuzz(GameSettings.save_path, func() -> Variant:
		var back: GameSettings = GameSettings.load_settings()
		back.online_server()
		return back)
	check(tried > 100, "every settings key was tried (%d loads)" % tried)
	GameSettings.new().save()
