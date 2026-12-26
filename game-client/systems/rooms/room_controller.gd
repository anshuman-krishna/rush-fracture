class_name RoomController
extends Node3D

# runs one room at a time: puts it up, starts the fight, sends the waves in,
# knows when it is over and clears it away. the rest is up to its children:
# Brood has the enemies, Drops what they leave behind, Breakables the cover,
# Hazards what burns, ConditionEffects the storms, StrayWatch whoever got lost
# and RoomLook the world around it.
#
# in multiplayer every peer builds the same arena from the room's seed, but
# only the host decides what happens in it, and the others mirror that.

signal all_enemies_dead
signal enemy_killed(enemy: EnemyBase, info: DamageInfo)
signal boss_spawned(boss: BossBase)
signal boss_defeated
signal wave_started(index: int, total: int)

const SPAWN_DELAY: float = 0.7
const BOSS_SPAWN_DELAY: float = 1.6
## a room with nothing to fight is reported clear after this, so its reward
## comes the way every other does
const PEACE_DELAY: float = 0.6
## no enemy appears closer to a player than this. after a few tries it takes less
const ELBOW_ROOM: float = 9.0
const ELBOW_ROOM_AT_WORST: float = 5.0

var active_room: RunData.RoomData
var enemies_alive: int = 0
var room_active: bool = false
## goes up every time a room is torn down. anything that schedules damage
## for later remembers the value and does nothing if it has changed, so an
## explosion set off in one room can never land in the next.
var room_token: int = 0
var arena: Arena
var waves: Waves = Waves.new()
var look: RoomLook
## for everything that is not part of the room's own seed
var dice: RandomNumberGenerator = RandomNumberGenerator.new()

var _lib: ModelLibrary = ModelLibrary.new()
var _room_dice: RandomNumberGenerator = RandomNumberGenerator.new()
var _spawn_in: float = -1.0

@onready var arena_root: Node3D = $ArenaRoot
@onready var brood: Brood = $EnemyRoot
@onready var hazards: Hazards = $HazardRoot
@onready var drops: Drops = $Drops
@onready var breakables: Breakables = $Breakables
@onready var conditions: ConditionEffects = $ConditionEffects
@onready var _strays: StrayWatch = $StrayWatch


func _ready() -> void:
	dice.seed = randi()
	look = RoomLook.new($"../WorldEnvironment", $"../DirectionalLight3D")
	add_child(look)
	drops.dice = dice
	brood.died.connect(_on_enemy_died)
	brood.boss_born.connect(func(boss: BossBase) -> void:
		boss.boss_defeated.connect(boss_defeated.emit)
		boss_spawned.emit(boss))


func _exit_tree() -> void:
	_lib.free_all()


func _process(delta: float) -> void:
	if not active_room:
		return
	if _spawn_in >= 0.0:
		_spawn_in -= delta
		if _spawn_in < 0.0:
			_begin_encounter()
		return
	if not room_active or not Game.is_host_or_solo() or active_room.type == RoomDefinitions.RoomType.TRAINING:
		return
	_strays.tick(delta)
	conditions.tick(delta)
	if waves.tick(delta, enemies_alive):
		_send_next_wave()


# --- room lifecycle -------------------------------------------------------------

func enter_room(room: RunData.RoomData) -> void:
	clear_current_room()
	active_room = room
	_room_dice.seed = room.seed_value
	brood.settle(room)
	conditions.settle(room)
	drops.no_orbs = RoomConditions.of(room) == &"famine"

	arena = ArenaBuilder.build(room, _room_dice, arena_root, hazards, _lib)
	breakables.collect(arena_root, room.biome)
	look.wear(room.biome, room.is_boss())
	if room.is_peaceful() and room.type != RoomDefinitions.RoomType.TRAINING:
		_place_focus_prop(room)
	if RoomConditions.of(room) == &"haze":
		look.thicken_fog(RoomConditions.HAZE_FOG)
	_spawn_in = BOSS_SPAWN_DELAY if room.is_boss() else SPAWN_DELAY


func clear_current_room() -> void:
	room_token += 1
	_empty(arena_root)
	breakables.forget()
	clear_for_duel()
	active_room = null
	brood.settle(null)


## ends the fight but leaves the arena standing: the duel that closes a
## versus match is fought in the last room of the gauntlet.
func clear_for_duel() -> void:
	for root: Node3D in [hazards, brood, drops]:
		_empty(root)
	Game.projectiles().clear_all()
	waves = Waves.new()
	_spawn_in = -1.0
	enemies_alive = 0
	room_active = false


static func _empty(root: Node3D) -> void:
	for child: Node in root.get_children():
		root.remove_child(child)
		child.queue_free()


func _begin_encounter() -> void:
	room_active = true
	if not Game.is_host_or_solo():
		return
	if active_room.is_boss():
		enemies_alive = 1
		brood.spawn_boss(arena.boss_spawn)
		return
	if active_room.type == RoomDefinitions.RoomType.TRAINING:
		# it never ends, and Training decides what is in it
		return
	if active_room.is_peaceful():
		room_active = false
		var room: RunData.RoomData = active_room
		get_tree().create_timer(PEACE_DELAY).timeout.connect(func() -> void:
			if active_room == room:
				all_enemies_dead.emit()
		)
		return
	waves = Waves.for_room(active_room, _room_dice)
	if waves.total == 0:
		room_active = false
		all_enemies_dead.emit()
		return
	_send_next_wave()


func _send_next_wave() -> void:
	var wave: Array = waves.next()
	_announce_wave(waves.index, waves.total)
	if Game.is_online():
		_rpc_wave.rpc(waves.index, waves.total)
	for entry: Dictionary in wave:
		_spawn(entry.type, entry.affix)


func _announce_wave(index: int, total: int) -> void:
	wave_started.emit(index, total)
	if index > 1:
		Game.sfx(&"wave_incoming", -6.0)


@rpc("authority", "call_remote", "reliable")
func _rpc_wave(index: int, total: int) -> void:
	_announce_wave(index, total)


## one the room waits for.
func _spawn(type_id: StringName, affix: Variant) -> void:
	if brood.spawn(type_id, affix, open_ground(type_id), true):
		enemies_alive += 1


## summons an enemy mid-fight (boss adds, brood mothers). it dies with the room.
func summon(type_id: StringName, at: Vector3) -> EnemyBase:
	if not room_active or not Game.is_host_or_solo():
		return null
	var pos: Vector3 = clamp_to_arena(at, 1.0)
	if not EnemyTypes.is_flying(type_id):
		pos.y = 0.15
	return brood.spawn(type_id, null, pos, false)


## fracture event: one more of whatever this room spawns.
func spawn_duplicate_enemy() -> void:
	if not room_active or enemies_alive <= 0 or not Game.is_host_or_solo():
		return
	var entries: Array[Dictionary] = EnemyComposition.build(active_room, dice)
	if not entries.is_empty():
		_spawn(entries[dice.randi() % entries.size()].type, null)


func _on_enemy_died(enemy: EnemyBase, info: DamageInfo) -> void:
	enemy_killed.emit(enemy, info)
	if not Game.is_host_or_solo():
		return
	if Game.is_online():
		brood.announce_death(enemy, info)
	conditions.on_death(enemy)
	if not enemy.counts_for_room:
		return
	enemies_alive = maxi(0, enemies_alive - 1)
	if enemies_alive > 0 or not room_active:
		return
	if waves.is_last():
		_finish_room()
	else:
		waves.call_next()


func _finish_room() -> void:
	room_active = false
	# whatever was only summoned dies with the room
	for enemy: EnemyBase in brood.living():
		enemy.health.kill()
	Game.projectiles().clear_all()
	drops.attract()
	all_enemies_dead.emit()


# --- places -----------------------------------------------------------------------

func clamp_to_arena(pos: Vector3, margin: float = 0.5) -> Vector3:
	return arena.shape.clamp_point(pos, margin + 0.6) if arena else pos


func player_spawn_point(index: int) -> Vector3:
	if index <= 0:
		return arena.player_spawn
	var a: float = TAU * float(index) / 4.0
	return arena.player_spawn + Vector3(cos(a), 0, sin(a)) * 2.5


## where duellist number `slot` of `count` starts: spread evenly around the
## arena, on open floor.
func duel_spawn_point(slot: int, count: int) -> Vector3:
	var angle: float = TAU * float(slot) / float(maxi(count, 1))
	var dir: Vector3 = Vector3(cos(angle), 0.0, sin(angle))
	for distance: float in [14.0, 11.0, 17.0, 8.0, 20.0, 5.0]:
		var p: Vector3 = dir * distance
		if arena.shape.contains(p.x, p.z, 1.5) and not arena.is_blocked(p.x, p.z, 1.0):
			return p + Vector3(0, 2.0, 0)
	return clamp_to_arena(dir * 10.0, 1.0) + Vector3(0, 2.0, 0)


## somewhere an enemy of this kind can stand, away from the players.
func open_ground(type_id: StringName) -> Vector3:
	var players: Array[PlayerController] = Game.players().get_all_players()
	var best: Vector3 = Vector3.ZERO
	for attempt: int in 16:
		var p: Vector3 = arena.shape.random_point(dice, 3.0)
		if arena.is_blocked(p.x, p.z, 1.0):
			continue
		best = p
		var far_enough: float = ELBOW_ROOM if attempt < 10 else ELBOW_ROOM_AT_WORST
		if players.all(func(pl: PlayerController) -> bool:
				return Vector2(pl.global_position.x - p.x, pl.global_position.z - p.z).length() >= far_enough):
			break
	best.y = 4.5 if EnemyTypes.is_flying(type_id) else 0.15
	return best


## the altar or font of a room with nothing to fight.
func _place_focus_prop(room: RunData.RoomData) -> void:
	var prop: Node3D = _lib.part("props", "shop_altar" if room.type == RoomDefinitions.RoomType.SHOP else "totem")
	if not prop:
		return
	Skins.apply(prop, Biome.get_def(room.biome).obstacle_skin)
	prop.position = arena.focus_point + Vector3(0, 0.1, 0)
	prop.scale = Vector3.ONE * 1.4
	arena_root.add_child(prop)
	var light: OmniLight3D = OmniLight3D.new()
	match room.type:
		RoomDefinitions.RoomType.SHOP: light.light_color = Color(1.0, 0.85, 0.45)
		RoomDefinitions.RoomType.EVENT: light.light_color = Color(0.85, 0.35, 1.0)
		_: light.light_color = Color(0.4, 1.0, 0.5)
	light.light_energy = 4.0
	light.omni_range = 14.0
	light.shadow_enabled = false
	light.position = arena.focus_point + Vector3(0, 3.0, 0)
	arena_root.add_child(light)
