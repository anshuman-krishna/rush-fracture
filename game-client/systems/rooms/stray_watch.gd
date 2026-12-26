class_name StrayWatch
extends Node

# an enemy that no player has been able to see for a while is somewhere it
# should not be, wedged in geometry or fallen behind a wall. it gets moved to
# open ground, because a room with an enemy nobody can reach never ends.
# host only.

const LOOK_EVERY: float = 0.5
const UNSEEN_LIMIT: float = 12.0

var _look_in: float = 0.0

@onready var _rooms: RoomController = get_parent()


## while the fight is on.
func tick(delta: float) -> void:
	_look_in -= delta
	if _look_in > 0.0:
		return
	_look_in = LOOK_EVERY
	var players: Array[PlayerController] = Game.players().get_living_players()
	if players.is_empty():
		return
	for enemy: EnemyBase in _rooms.brood.living():
		if enemy is BossBase:
			continue
		if _is_seen(enemy.aim_point(), players):
			enemy.unseen_time = 0.0
			continue
		enemy.unseen_time += LOOK_EVERY
		if enemy.unseen_time >= UNSEEN_LIMIT:
			enemy.unseen_time = 0.0
			_bring_back(enemy, players)


## somewhere open, and in view of a player if one can be found.
func _bring_back(enemy: EnemyBase, players: Array[PlayerController]) -> void:
	var to: Vector3 = _rooms.open_ground(enemy.type_id)
	for attempt: int in 8:
		if _is_seen(to + Vector3(0, 1.0, 0), players):
			break
		to = _rooms.open_ground(enemy.type_id)
	enemy.global_position = to
	enemy.velocity = Vector3.ZERO
	_rooms.hazards.show_all(&"ring", to, Vector3(0.3, 0.15, 0.0), 2.6, 0.45, Color(0.8, 0.5, 1.0))
	_rooms.hazards.sound_all(&"warp", to, -6.0, 0.08)


## the ray has to come from the player: one that starts inside a block does not
## notice that block, and an enemy stuck in there would count as seen.
func _is_seen(point: Vector3, players: Array[PlayerController]) -> bool:
	var space: PhysicsDirectSpaceState3D = _rooms.get_world_3d().direct_space_state
	for p: PlayerController in players:
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(p.global_position + Vector3(0, 0.5, 0), point)
		query.collision_mask = Layers.WORLD
		query.collide_with_areas = false
		if space.intersect_ray(query).is_empty():
			return true
	return false
