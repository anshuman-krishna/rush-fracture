extends "res://tests/unit/test_case.gd"

# the optional online board: the score, what is sent, and that nothing is
# sent until the player sets a server and a name.


func _run(status: RunData.RunStatus, rooms: int, kills: int, bosses: int, time: float) -> RunData:
	var d: RunData = RunData.new()
	d.mode = RunData.MODE_SPRINT
	d.status = status
	d.rooms_cleared = rooms
	d.total_enemies_killed = kills
	d.bosses_defeated = bosses
	d.elapsed_time = time
	return d


func test_score() -> void:
	var lost: RunData = _run(RunData.RunStatus.FAILED, 3, 20, 0, 200.0)
	eq(LeaderboardClient.score(lost, 4), 300 + 200 + 20, "rooms, kills and combo for a lost run")
	var won: RunData = _run(RunData.RunStatus.COMPLETED, 6, 40, 1, 400.0)
	eq(LeaderboardClient.score(won, 10), 600 + 400 + 500 + 50 + 1000 + 1000, "a finished run adds the bonus and the time bonus")
	var slow: RunData = _run(RunData.RunStatus.COMPLETED, 6, 40, 1, 2000.0)
	check(LeaderboardClient.score(slow, 10) < LeaderboardClient.score(won, 10), "faster scores more")
	var hard: RunData = _run(RunData.RunStatus.COMPLETED, 6, 40, 1, 400.0)
	hard.ascension = 5
	check(LeaderboardClient.score(hard, 10) > LeaderboardClient.score(won, 10), "ascension scores more")
	var brutal: RunData = _run(RunData.RunStatus.COMPLETED, 6, 40, 1, 400.0)
	brutal.difficulty = &"brutal"
	check(LeaderboardClient.score(brutal, 10) > LeaderboardClient.score(won, 10), "a harder dial scores more")
	eq(LeaderboardClient.score(null, 0), 0, "no run, no score")
	var silly: RunData = _run(RunData.RunStatus.COMPLETED, 1000000, 1000000000, 0, 1.0)
	check(LeaderboardClient.score(silly, 0) <= 1_000_000_000, "never above what the server takes")


func test_payload_fits_the_server() -> void:
	var d: RunData = _run(RunData.RunStatus.COMPLETED, 6, 40, 1, 400.7)
	d.mode = RunData.MODE_BOSS_RUSH
	d.run_tags = PackedStringArray(["x".repeat(400), "y".repeat(400)])
	var p: Dictionary = LeaderboardClient.run_payload(d, 12, "pulse_rifle")
	eq(p.mode, "boss_rush", "the mode goes as a lowercase slug")
	d.metadata["rush_full"] = false
	eq(LeaderboardClient.run_payload(d, 12).mode, "boss_rush_custom", "a hand-picked boss rush has its own board")
	d.metadata["rush_full"] = true
	eq(LeaderboardClient.run_payload(d, 12).mode, "boss_rush", "the full roster is the boss rush board")
	eq(p.duration, 400, "whole seconds")
	eq(p.level, 6, "level is the rooms cleared")
	check(String(p.run_tags).length() <= 512, "tags are cut to what the server allows")
	eq(p.weapon_used, "pulse_rifle", "the weapon")
	check(p.boss_defeated, "a boss was beaten")
	for key: String in ["score", "level", "enemies_killed", "duration", "best_combo", "weapon_used", "mutations", "run_tags", "mode", "boss_encountered", "boss_defeated"]:
		check(p.has(key), "the payload has %s" % key)


func test_address_and_name() -> void:
	eq(LeaderboardClient.base_url(""), "", "empty stays empty")
	eq(LeaderboardClient.base_url("   "), "", "blank is empty")
	eq(LeaderboardClient.base_url("10.0.0.5:8080"), "http://10.0.0.5:8080", "http is added")
	eq(LeaderboardClient.base_url("https://board.example/"), "https://board.example", "https is kept, the slash dropped")
	eq(LeaderboardClient.clean_name("  rook\n\t "), "rook", "trimmed, control characters gone")
	eq(LeaderboardClient.clean_name("x".repeat(40)).length(), 32, "32 letters at most")


func test_nothing_is_sent_until_set_up() -> void:
	var s: GameSettings = GameSettings.new()
	check(not LeaderboardClient.is_configured(s), "a fresh install sends nothing")
	s.leaderboard_url = "10.0.0.5:8080"
	check(not LeaderboardClient.is_configured(s), "an address without a name sends nothing")
	s.leaderboard_name = "rook"
	check(LeaderboardClient.is_configured(s), "an address and a name: the player asked for it")
	s.leaderboard_url = ""
	check(not LeaderboardClient.is_configured(s), "no address, nothing")


func test_settings_round_trip() -> void:
	var s: GameSettings = GameSettings.new()
	s.leaderboard_url = "10.0.0.5:8080"
	s.leaderboard_key = "secret"
	s.leaderboard_name = "rook"
	s.leaderboard_user_id = "abc123"
	s.leaderboard_user_for = "http://10.0.0.5:8080|rook"
	s.save()
	var back: GameSettings = GameSettings.load_settings()
	eq(back.leaderboard_url, "10.0.0.5:8080", "address")
	eq(back.leaderboard_key, "secret", "key")
	eq(back.leaderboard_name, "rook", "name")
	eq(back.leaderboard_user_id, "abc123", "the id the server gave")
	eq(back.leaderboard_user_for, "http://10.0.0.5:8080|rook", "and whose it is")
	var blank: GameSettings = GameSettings.new()
	blank.save()
