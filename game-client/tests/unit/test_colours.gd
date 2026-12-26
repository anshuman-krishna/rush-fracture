extends "res://tests/unit/run_case.gd"

# the colours somebody can choose who does not see all of them.

## the light of a screen as such eyes get it, at full strength. from machado,
## oliveira and fernandes, "a physiologically-based model for simulation of
## color vision deficiency", 2009. a column for each of red, green and blue
const EYES: Dictionary[String, Basis] = {
	"any": Basis.IDENTITY,
	"no red": Basis(Vector3(0.152286, 0.114503, -0.003882), Vector3(1.052583, 0.786281, -0.048116), Vector3(-0.204868, 0.099216, 1.051998)),
	"no green": Basis(Vector3(0.367322, 0.280085, -0.011820), Vector3(0.860646, 0.672501, 0.042940), Vector3(-0.227968, 0.047413, 0.968881)),
	"no blue": Basis(Vector3(1.255528, -0.078411, 0.004733), Vector3(-0.076749, 0.930809, 0.691367), Vector3(-0.178779, 0.147602, 0.303900)),
}
## whom each of SafeColors.DANGER is there for
const MADE_FOR: Array[Array] = [[], ["any", "no red", "no green"], ["any", "no blue"], ["any", "no red", "no green", "no blue"]]
const LMS: Basis = Basis(Vector3(0.4122214708, 0.2119034982, 0.0883024619), Vector3(0.5363325363, 0.6806995451, 0.2817188376), Vector3(0.0514459929, 0.1073969566, 0.6299787005))
const LAB: Basis = Basis(Vector3(0.2104542553, 1.9779984951, 0.0259040371), Vector3(0.7936177850, -2.4285922050, 0.7827717662), Vector3(-0.0040720468, 0.4505937099, -0.8086757660))


func after_each() -> void:
	SafeColors.danger = 0
	SafeColors.edge = 0
	super()


func _seen(color: Color, eye: String) -> Vector3:
	var light: Color = color.srgb_to_linear()
	return (EYES[eye] * Vector3(light.r, light.g, light.b)).clampf(0.0, 1.0)


## how different two colours look, as a distance in oklab. 0.02 is just noticeable.
func _apart(a: Color, b: Color, eye: String) -> float:
	var at: Array[Vector3] = []
	for color: Color in [a, b]:
		var cones: Vector3 = LMS * _seen(color, eye)
		at.append(LAB * Vector3(pow(cones.x, 1.0 / 3.0), pow(cones.y, 1.0 / 3.0), pow(cones.z, 1.0 / 3.0)))
	return at[0].distance_to(at[1])


## how much brighter one is than the other, as the web counts it: 4.5 is enough to read by.
func _contrast(a: Color, b: Color, eye: String) -> float:
	var weights: Vector3 = Vector3(0.2126, 0.7152, 0.0722)
	var bright: float = _seen(a, eye).dot(weights) + 0.05
	var dark: float = _seen(b, eye).dot(weights) + 0.05
	return maxf(bright, dark) / minf(bright, dark)


func test_danger_looks_like_nothing_else_on_the_floor() -> void:
	eq(MADE_FOR.size(), SafeColors.DANGER.size())
	for i: int in range(1, SafeColors.DANGER.size()):
		SafeColors.danger = i
		for place: StringName in Biome.DEFS:
			var biome: Dictionary = Biome.DEFS[place]
			var others: Dictionary[String, Color] = {
				"floor": biome.floor, "lines": SafeColors.for_lines(biome.floor_line), "pads": SafeColors.for_help(biome.glow)}
			for kind: StringName in FieldZone.KINDS:
				others[String(kind)] = FieldZone.color_of(kind)
			for eye: String in MADE_FOR[i]:
				for what: String in others:
					var apart: float = _apart(SafeColors.for_danger(biome.hazard), others[what], eye)
					check(apart > 0.25, "%s in %s, seen with %s eyes, against the %s: %.2f" % [SafeColors.DANGER_NAMES[i], place, eye, what, apart])


func test_an_edge_stands_out_wherever_an_enemy_can_stand() -> void:
	for i: int in range(1, SafeColors.EDGES.size()):
		for place: StringName in Biome.DEFS:
			for behind: String in ["floor", "wall", "fog", "sky_top", "sky_horizon", "ground"]:
				for eye: String in EYES:
					var contrast: float = _contrast(SafeColors.EDGES[i], Biome.DEFS[place][behind], eye)
					check(contrast > 4.5, "%s on the %s of %s, seen with %s eyes: %.1f" % [SafeColors.EDGE_NAMES[i], behind, place, eye, contrast])


func test_whatever_hurts_takes_the_colour() -> void:
	await start()
	var rooms: RoomController = game.room_controller
	SafeColors.danger = 1
	var wanted: Color = SafeColors.DANGER[1]
	rooms.hazards.add_pool(Vector3(0, 0, -9), 2.0, 5, 9.0, Color.GREEN)
	var pool: HazardZone = rooms.hazards.get_child(-1)
	eq(pool.get("_shown"), wanted, "a pool")
	rooms.hazards.show_all(&"wave", Vector3.ZERO, Vector3(1.0, 1.0, 0.5), 5.0, 5.0, Color.GREEN)
	eq((rooms.hazards.get_child(-1) as Shockwave).color, wanted, "a wave")
	Game.projectiles().fire_enemy(&"bolt", Vector3(0, 2, -9), Vector3(0, 0, -1), 1, Color.GREEN)
	eq((Game.projectiles().get("_shots") as Array).back().color, wanted, "a shot")
	SafeColors.danger = 0
	tree().call_group(SafeColors.PAINTED, &"repaint")
	eq(pool.get("_shown"), Color.GREEN, "and gives it back when the player has changed their mind")


func test_whatever_helps_takes_another() -> void:
	await start()
	var rooms: RoomController = game.room_controller
	var parts: ArenaParts = ArenaParts.new(rooms.arena, rooms.arena_root, RandomNumberGenerator.new(), rooms.get("_lib"), Biome.get_def(&"fracture"))
	for x: int in range(-20, 21, 4):
		parts.jump_pad(Vector3(x, 0, 12.0), Vector3.UP)
	var pad: MeshInstance3D = rooms.arena_root.get_child(-1).find_child("pad_ring", true, false)
	var drop: Pickup = Pickup.create(Pickup.KIND_HEALTH, 1)
	var field: FieldZone = FieldZone.create(&"mend", 3.0)
	var trap: FieldZone = FieldZone.create(&"frail", 3.0)
	for node: Node3D in [drop, field, trap]:
		rooms.arena_root.add_child(node)
	var shown: Callable = func() -> Array[Color]:
		return [(pad.get_active_material(0) as BaseMaterial3D).emission, (drop.get("_material") as BaseMaterial3D).emission,
				(field.get("_light") as Light3D).light_color, (trap.get("_light") as Light3D).light_color]
	var own: Array[Color] = shown.call()
	eq(own[0], Skins.glow(&"strain_fracture"), "a pad is lit like its biome")
	SafeColors.danger = 2
	tree().call_group(SafeColors.PAINTED, &"repaint")
	eq(shown.call(), [SafeColors.HELP, SafeColors.HELP, SafeColors.HELP, SafeColors.BURDEN], "until that could be danger")
	SafeColors.danger = 0
	tree().call_group(SafeColors.PAINTED, &"repaint")
	eq(shown.call(), own, "and as before when the player has changed their mind")


func test_an_enemy_keeps_its_edge() -> void:
	await start()
	SafeColors.edge = 1
	game.room_controller.room_active = true
	var enemy: EnemyBase = game.room_controller.summon(&"tank", Vector3(0, 0, -14))
	var body: GeometryInstance3D = (enemy.get("_meshes") as Array)[0]
	var edge: Material = SafeColors.edge_material(false)
	eq(body.material_overlay, edge, "it is born with one")
	enemy.health.invulnerable = false
	enemy.health.take_damage(1, DamageInfo.make(1, DamageInfo.KIND_BULLET))
	check(body.material_overlay != edge, "it flashes when it is hit")
	enemy.call("_tick_flash", EnemyBase.FLASH_TIME + 0.01)
	eq(body.material_overlay, edge, "and has its edge again")
	SafeColors.edge = 0
	tree().call_group(SafeColors.PAINTED, &"repaint")
	eq(body.material_overlay, null, "until the player wants none")


func test_the_choice_is_remembered() -> void:
	var settings: GameSettings = GameSettings.new()
	settings.danger_color = 2
	settings.enemy_edge = 3
	settings.save()
	var later: GameSettings = GameSettings.load_settings()
	eq([later.danger_color, later.enemy_edge], [2, 3])
	later.apply()
	eq([SafeColors.danger, SafeColors.edge], [2, 3])
