extends "res://tests/unit/run_case.gd"

# a fight in an online run. only the host's enemies think, and the others have
# to see and hear what comes of it.

## what every machine does by itself, because the death or the birth is known to all
const EVERYWHERE: Array[String] = ["_on_health_died", "begin_spawn", "_bear_boss", "show_flare", "_tick_visual", "modify_incoming", "_shatter"]


func _init() -> void:
	online = true


## what the other player was sent meanwhile: the method and the first thing it was given.
func _sent_during(what: Callable) -> Array[String]:
	var before: int = _company.told.size()
	what.call()
	var out: Array[String] = []
	for message: Array in _company.told.slice(before):
		out.append("%s %s" % [message[0], message[1][0]])
	return out


func _enemy(type: StringName) -> EnemyBase:
	game.room_controller.room_active = true
	var enemy: EnemyBase = game.room_controller.summon(type, Vector3(0, 0, -14))
	enemy.target = game.player
	return enemy


## moves every animation on by so much, however long a frame takes here.
func _animate(seconds: float) -> void:
	for tween: Tween in tree().get_processed_tweens():
		tween.custom_step(seconds)


func test_a_slam_reaches_everybody() -> void:
	await start()
	var tank: EnemyBase = _enemy(&"tank")
	var sent: Array[String] = _sent_during(func() -> void:
		tank.call("_flare", 0.5)
		tank.call("_do_slam"))
	eq(sent, ["_rpc_flare %s" % tank.name, "_rpc_show ring", "_rpc_show ring", "_rpc_sound boss_slam"] as Array[String])


func test_the_others_see_where_a_sniper_aims() -> void:
	await start()
	var sniper: EnemyBase = _enemy(&"sniper")
	sniper.set("_track", 1.0)
	var sent: Array[String] = _sent_during(func() -> void:
		for frame: int in 84:
			sniper.call("_ai", 1.0 / 60.0, 14.0))
	var beams: int = sent.count("_rpc_show beam")
	check(beams >= 10 and beams <= 14, "ten times a second while it follows them, then locked, then the shot: %d" % beams)
	check(sent.has("_rpc_sound sniper_lock") and sent.has("_rpc_sound sniper_fire"), "with both sounds: %s" % [sent])


func test_twenty_at_once_make_one_sound() -> void:
	await start()
	var hazards: Hazards = game.room_controller.hazards
	var sent: Array[String] = _sent_during(func() -> void:
		for i: int in 20:
			hazards.sound_all(&"enemy_swing", Vector3.ZERO)
		hazards.sound_all(&"boss_slam", Vector3.ZERO, 0.0, 0.0, 8.0)
		hazards.sound_all(&"boss_slam", Vector3.ZERO, 0.0, 0.0, 8.0))
	eq(sent, ["_rpc_sound enemy_swing", "_rpc_sound boss_slam", "_rpc_sound boss_slam"] as Array[String], "but the ground shakes every time")


func test_what_arrives_is_shown_and_felt() -> void:
	await start()
	var rooms: RoomController = game.room_controller
	var tank: EnemyBase = _enemy(&"tank")
	_animate(EnemyBase.SPAWN_TIME)
	rooms.brood.call("_rpc_flare", "nobody", 1.0)
	_animate(0.5)
	check(is_equal_approx(tank.model.scale.x, 1.0), "nobody by that name")
	rooms.brood.call("_rpc_flare", String(tank.name), 1.0)
	_animate(0.5)
	check(tank.model.scale.x > 1.05, "it swells before it strikes: %.2f" % tank.model.scale.x)
	var camera: Camera3D = Game.local_camera()
	camera.set("shake_intensity", 0.0)
	rooms.hazards.call("_rpc_show", "beam", tank.aim_point(), game.player.global_position, 0.05, 0.2, Color.RED)
	rooms.hazards.call("_rpc_sound", "boss_slam", game.player.global_position, 0.0, 0.0, 8.0, 24.0)
	check(float(camera.get("shake_intensity")) > 0.0, "the ground shakes under who stands next to it")
	var announced: Array = []
	rooms.wave_started.connect(func(index: int, total: int) -> void: announced.append_array([index, total]))
	rooms.call("_rpc_wave", 2, 3)
	eq(announced, [2, 3], "and the next wave is announced")


func test_no_attack_is_seen_by_the_host_alone() -> void:
	var alone: RegEx = RegEx.create_from_string("\\b(Game\\.(sfx|sfx_at|shake)|Vfx\\.(ring|blast|tracer))\\(")
	for folder: String in ["res://systems/enemy", "res://systems/enemy/types", "res://systems/enemy/bosses"]:
		for file: String in DirAccess.get_files_at(folder):
			if not file.ends_with(".gd"):
				continue
			var inside: String = ""
			for line: String in FileAccess.get_file_as_string(folder.path_join(file)).split("\n"):
				if line.begins_with("func "):
					inside = line.get_slice("(", 0).substr(5)
				if not line.strip_edges().begins_with("#") and alone.search(line):
					check(inside in EVERYWHERE, "%s, %s: %s" % [file, inside, line.strip_edges()])
