extends "res://tests/unit/test_case.gd"

# the server works out by itself whether a run can have happened, so it holds
# its own copy of the maps and the score. these are the numbers its tests use:
# if the game changes and this fails, change them there too, or every honest
# run will be turned away.

const MainMenu: Script = preload("res://systems/ui/main_menu.gd")
const RULES: String = "res://../backend/internal/play/testdata/rules.json"

var _rules: Dictionary = {}


func before_each() -> void:
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path(RULES)))
	if check(raw is Dictionary, "%s can be read" % RULES):
		_rules = raw


func _floor(room: RunData.RoomData) -> String:
	if room.type == RoomDefinitions.RoomType.BOSS:
		return "b"
	return "r" if room.is_peaceful() else "f"


func _config(map: Dictionary) -> Dictionary:
	var cfg: Dictionary = {"mode": StringName(map.mode), "ascension": int(map.ascension)}
	var fights: int = int(map.fights)
	if fights > 0:
		cfg.mode = RunData.MODE_BOSS_RUSH
		var bosses: int = RoomGenerator.RUSH_BOSSES.size()
		while fights % bosses != 0 or fights / bosses > RoomGenerator.RUSH_LEVELS:
			bosses -= 1
		cfg.rush_bosses = RoomGenerator.RUSH_BOSSES.slice(0, bosses)
		cfg.rush_level = fights / bosses
	return cfg


func test_the_maps_are_the_ones_the_server_expects() -> void:
	for map: Dictionary in _rules.get("maps", []):
		var cfg: Dictionary = _config(map)
		for seed_value: int in [1, 7, 20261224]:
			cfg.seed = seed_value
			var shape: String = ""
			for options: Array in RoomGenerator.generate(cfg):
				var kind: String = _floor(options[0])
				for room: RunData.RoomData in options:
					eq(_floor(room), kind, "%s: every choice on a floor is of one kind" % map.mode)
				shape += kind
			eq(shape, String(map.shape), "%s at ascension %d with %d fights" % [map.mode, map.ascension, map.fights])


func test_every_mode_has_a_map_there() -> void:
	var known: Dictionary = {}
	for map: Dictionary in _rules.get("maps", []):
		known[StringName(map.mode)] = true
	for mode: StringName in MainMenu.RUN_MODES:
		check(known.has(mode), "the server knows %s" % mode)


func test_rooms_have_the_names_the_server_knows() -> void:
	var known: Dictionary = _rules.get("rooms", {})
	for type_name: String in RoomDefinitions.RoomType:
		# nothing played in there is ever reported
		if type_name == "TRAINING":
			continue
		var room: RunData.RoomData = RunData.RoomData.new()
		room.type = RoomDefinitions.RoomType[type_name]
		eq(_floor(room), String(known.get(type_name.to_lower(), "missing")), type_name)


func test_scores_are_worked_out_the_same_way() -> void:
	for line: Dictionary in _rules.get("scores", []):
		var run: RunData = RunData.new()
		run.rooms_cleared = int(line.rooms)
		run.bosses_defeated = int(line.bosses)
		run.total_enemies_killed = int(line.kills)
		run.status = RunData.RunStatus.COMPLETED if line.completed else RunData.RunStatus.FAILED
		run.elapsed_time = float(line.time_ms) / 1000.0
		run.ascension = int(line.ascension)
		run.difficulty = StringName(line.difficulty)
		eq(run.score(int(line.best_combo)), int(line.score), str(line))


func test_limits() -> void:
	eq(MetaProgression.MAX_ASCENSION, int(_rules.get("max_ascension", 0)), "ascension")
	eq(NetworkManager.MAX_CLIENTS + 1, int(_rules.get("max_players", 0)), "players in a run")
