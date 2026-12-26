class_name Drops
extends Node3D

# what lies on the floor to be picked up: essence and health.

signal collected(kind: StringName, value: int)

const HEALTH_ORB_VALUE: int = 15
const ORB_CHANCE: float = 0.06
const BOSS_ORBS: int = 3
## what an enemy that was only summoned pays now and then, so that nobody
## farms whoever summons them
const SUMMONED_CHANCE: float = 0.3

var dice: RandomNumberGenerator
## barren ground: this room gives no health
var no_orbs: bool = false


## what a dead enemy leaves behind. the host decides and tells the others.
func from_enemy(enemy: EnemyBase) -> void:
	var essence: int = maxi(0, int(round(enemy.essence_value * dice.randf_range(0.8, 1.25))))
	var orbs: int = 0
	if enemy is BossBase:
		orbs = BOSS_ORBS
	elif enemy.is_elite or dice.randf() < ORB_CHANCE:
		orbs = 1
	if not enemy.counts_for_room:
		essence = 1 if dice.randf() < SUMMONED_CHANCE else 0
		orbs = 0
	if no_orbs:
		orbs = 0
	if essence <= 0 and orbs <= 0:
		return
	var at: Vector3 = enemy.aim_point()
	_scatter(at, essence, orbs)
	if Game.is_online():
		_rpc_scatter.rpc(at, essence, orbs)


@rpc("authority", "call_remote", "reliable")
func _rpc_scatter(at: Vector3, essence: int, orbs: int) -> void:
	_scatter(at, essence, orbs)


func _scatter(at: Vector3, essence: int, orbs: int) -> void:
	var gems: int = clampi(ceili(essence / 3.0), 1, 5) if essence > 0 else 0
	var remaining: int = essence
	for i: int in gems:
		var v: int = remaining if i == gems - 1 else maxi(1, essence / gems)
		remaining -= v
		drop(Pickup.KIND_ESSENCE, maxi(1, v), at)
	for i: int in orbs:
		drop(Pickup.KIND_HEALTH, HEALTH_ORB_VALUE, at)


func drop(kind: StringName, value: int, at: Vector3) -> void:
	var p: Pickup = Pickup.create(kind, value)
	p.position = Vector3(at.x, maxf(at.y, 0.6), at.z)
	add_child(p)
	p.collected.connect(collected.emit)


## everything flies to the players: the fight is over.
func attract() -> void:
	for p: Node in get_children():
		(p as Pickup).attract()


## banks what is still on the floor as the player leaves a room, so nothing
## earned is lost to a quick exit.
func bank() -> void:
	for p: Node in get_children():
		collected.emit((p as Pickup).kind, (p as Pickup).value)
		p.queue_free()
