class_name Brood
extends Node3D

# every enemy in the room, one child node each. the host decides what is born
# and what dies; the others mirror each birth it announces, and get the
# enemies' places and health from it from then on.

signal boss_born(boss: BossBase)
## on every peer. only the host has the whole story in info
signal died(enemy: EnemyBase, info: DamageInfo)

const BOSS_RISE_TIME: float = 1.0
const SYNC_INTERVAL: float = 0.05

## health multiplier for everything that is born, from the run's difficulty
var health_scale: float = 1.0
var player_count: int = 1

var _room: RunData.RoomData
var _condition: StringName = &""
var _born: int = 0
var _speed_mods: Dictionary = {}


## what is born from here on belongs to this room. null for none.
func settle(room: RunData.RoomData) -> void:
	_room = room
	_condition = RoomConditions.of(room) if room else &""
	_born = 0


func living() -> Array[EnemyBase]:
	var out: Array[EnemyBase] = []
	for node: Node in get_children():
		var e: EnemyBase = node as EnemyBase
		if e and not e.is_dying and e.health and e.health.is_alive():
			out.append(e)
	return out


## scales every enemy's speed under a named key (fracture events, cursed
## upgrades), now and for those still to come. 1.0 removes it.
func set_speed_mod(key: StringName, mult: float) -> void:
	if is_equal_approx(mult, 1.0):
		_speed_mods.erase(key)
	else:
		_speed_mods[key] = mult
	for e: Node in get_children():
		if e is EnemyBase:
			(e as EnemyBase).stats.set_mul(&"move_speed", StringName("room:%s" % key), mult)


# --- births -----------------------------------------------------------------------

## host only. `counts` decides whether the room waits for it to die.
func spawn(type_id: StringName, affix: Variant, at: Vector3, counts: bool) -> EnemyBase:
	_born += 1
	var node_name: String = "E%d" % _born
	var enemy: EnemyBase = _bear(type_id, node_name, at, affix, _room.difficulty, counts)
	if enemy and Game.is_online():
		_rpc_spawn.rpc(String(type_id), node_name, at, String(affix) if affix != null else "", _room.difficulty, counts)
	return enemy


@rpc("authority", "call_remote", "reliable")
func _rpc_spawn(type_id: String, node_name: String, at: Vector3, affix: String, difficulty: float, counts: bool) -> void:
	_bear(StringName(type_id), node_name, at, StringName(affix) if not affix.is_empty() else null, difficulty, counts)


func _bear(type_id: StringName, node_name: String, at: Vector3, affix: Variant, difficulty: float, counts: bool) -> EnemyBase:
	if not _room:
		return null
	var enemy: EnemyBase = EnemyTypes.create(type_id, difficulty, affix, Biome.strain(_room.biome))
	if not enemy:
		return null
	if not is_equal_approx(health_scale, 1.0):
		var hc: HealthComponent = enemy.get_node("HealthComponent")
		hc.set_max(maxi(1, int(round(hc.max_health * health_scale))))
	enemy.name = node_name
	enemy.counts_for_room = counts
	for key: Variant in _speed_mods:
		enemy.stats.set_mul(&"move_speed", StringName("room:%s" % key), _speed_mods[key])
	RoomConditions.apply_to_enemy(_condition, enemy.stats)
	enemy.position = at
	add_child(enemy)
	enemy.begin_spawn()
	if _condition == &"brittle" and Game.is_host_or_solo():
		enemy.apply_status(&"brittle", 100000.0, RoomConditions.BRITTLE_BONUS)
	enemy.health.died.connect(_on_died.bind(enemy))
	_replicate(enemy)
	return enemy


## host only: this room's boss, made for as many players as there are.
func spawn_boss(at: Vector3) -> void:
	var id: StringName = _room.boss_id if _room.boss_id != &"" else &"titan"
	var harder: float = maxf(0.0, _room.difficulty - 1.0)
	var health: float = (1.0 + harder * 0.5) * (1.0 + 0.7 * float(maxi(0, player_count - 1))) * health_scale
	var damage: float = 1.0 + harder * 0.2
	_bear_boss(id, at, health, damage, _room.boss_tier())
	if Game.is_online():
		_rpc_spawn_boss.rpc(String(id), at, health, damage, _room.boss_tier())


@rpc("authority", "call_remote", "reliable")
func _rpc_spawn_boss(id: String, at: Vector3, health: float, damage: float, tier: int) -> void:
	_bear_boss(StringName(id), at, health, damage, tier)


func _bear_boss(id: StringName, at: Vector3, health: float, damage: float, tier: int) -> void:
	if not _room:
		return
	var boss: BossBase = BossDefs.create(id, health, damage, Biome.strain(_room.biome))
	if not boss:
		return
	boss.name = "Boss"
	boss.position = at
	add_child(boss)
	boss.set_tier(tier)
	boss.begin_spawn(BOSS_RISE_TIME)
	boss.health.died.connect(_on_died.bind(boss))
	_replicate(boss)
	Vfx.ring(at, 12.0, Biome.glow(_room.biome), 0.9, 1.0, 0.2)
	Game.shake(6.0)
	boss_born.emit(boss)


## the host owns every enemy; the others get its place and health.
func _replicate(enemy: EnemyBase) -> void:
	if not Game.is_online():
		return
	enemy.set_multiplayer_authority(1)

	var interp: NetworkInterpolator = NetworkInterpolator.new()
	interp.name = "NetInterp"
	enemy.add_child(interp)

	var sync: MultiplayerSynchronizer = MultiplayerSynchronizer.new()
	sync.name = "EnemySync"
	sync.set_multiplayer_authority(1)
	sync.replication_interval = SYNC_INTERVAL
	var config: SceneReplicationConfig = SceneReplicationConfig.new()
	# paths are relative to the synchronizer's root, which is the enemy
	for prop: String in ["NetInterp:sync_position", "NetInterp:sync_rotation", "HealthComponent:current_health",
			"HealthComponent:shield", "HealthComponent:invulnerable"]:
		config.add_property(NodePath(prop))
	sync.replication_config = config
	enemy.add_child(sync)


# --- deaths -----------------------------------------------------------------------

func _on_died(info: DamageInfo, enemy: EnemyBase) -> void:
	died.emit(enemy, info)


## host: the others see a death by the health that is sent along, but those
## updates may get lost. this may not, and it says who gets the credit.
func announce_death(enemy: EnemyBase, info: DamageInfo) -> void:
	# 0 = nobody in particular (a hazard, a fall, another enemy)
	var killer: int = 0
	if info and info.peer != 0:
		killer = info.peer
	elif info and info.source != null and info.source == Game.local_player():
		killer = multiplayer.get_unique_id()
	_rpc_died.rpc(String(enemy.name), killer)


@rpc("authority", "call_remote", "reliable")
func _rpc_died(node_name: String, killer: int) -> void:
	var enemy: EnemyBase = get_node_or_null(NodePath(node_name)) as EnemyBase
	if not enemy:
		return
	if enemy.health.is_alive():
		enemy.health.kill()
	if killer == multiplayer.get_unique_id():
		Game.combat().credit_kill(enemy)


# --- what an enemy is about to do --------------------------------------------------

func flare_elsewhere(enemy: EnemyBase, seconds: float) -> void:
	if Game.is_online() and multiplayer.is_server():
		_rpc_flare.rpc(String(enemy.name), seconds)


@rpc("authority", "call_remote", "unreliable")
func _rpc_flare(node_name: String, seconds: float) -> void:
	var enemy: EnemyBase = get_node_or_null(NodePath(node_name)) as EnemyBase
	if enemy and not enemy.is_dying:
		enemy.show_flare(seconds)


# --- what a client does to an enemy ------------------------------------------------

# these go here, not to the enemy's own node: the host may have removed that
# enemy a moment before the message lands. a message for a node that no longer
# exists is an engine error, a name nobody answers to is simply dropped.

## the statuses a client's weapons and upgrades can apply, and the most each
## may be worth. anything else, or anything stronger, did not come from the game.
const CLIENT_STATUSES: Dictionary = {&"slow": 0.6, &"burn": 80.0, &"mark": 0.5}


func report_hit(enemy: Node, amount: int, crit: bool) -> void:
	_rpc_hit.rpc_id(1, String(enemy.name), amount, crit)


func report_status(enemy: Node, id: StringName, seconds: float, power: float) -> void:
	_rpc_status.rpc_id(1, String(enemy.name), String(id), seconds, power)


func report_shove(enemy: Node, dir: Vector3, force: float) -> void:
	_rpc_shove.rpc_id(1, String(enemy.name), dir, force)


func report_stun(enemy: Node, seconds: float) -> void:
	_rpc_stun.rpc_id(1, String(enemy.name), seconds)


func _reported(node_name: String) -> EnemyBase:
	if not multiplayer.is_server() or node_name.contains("/") or node_name.contains(":"):
		return null
	var enemy: EnemyBase = get_node_or_null(NodePath(node_name)) as EnemyBase
	return enemy if enemy and not enemy.is_dying else null


@rpc("any_peer", "call_remote", "reliable")
func _rpc_hit(node_name: String, amount: int, crit: bool) -> void:
	var enemy: EnemyBase = _reported(node_name)
	if enemy:
		enemy.health.apply_reported_damage(multiplayer.get_remote_sender_id(), amount, crit)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_status(node_name: String, id: String, seconds: float, power: float) -> void:
	var enemy: EnemyBase = _reported(node_name)
	var most: float = CLIENT_STATUSES.get(StringName(id), 0.0)
	if enemy and most > 0.0 and is_finite(seconds) and is_finite(power):
		enemy.apply_status(StringName(id), clampf(seconds, 0.0, 10.0), clampf(power, 0.0, most), null, multiplayer.get_remote_sender_id())


@rpc("any_peer", "call_remote", "unreliable")
func _rpc_shove(node_name: String, dir: Vector3, force: float) -> void:
	var enemy: EnemyBase = _reported(node_name)
	if enemy and dir.is_finite() and is_finite(force):
		enemy.apply_knockback(dir, clampf(force, 0.0, 20.0))


@rpc("any_peer", "call_remote", "reliable")
func _rpc_stun(node_name: String, seconds: float) -> void:
	var enemy: EnemyBase = _reported(node_name)
	if enemy and is_finite(seconds):
		enemy.stun(clampf(seconds, 0.0, 3.0))
