class_name PlayerManager
extends Node

# registry of the players in the scene, with the queries other systems need
# (nearest player, the local player's weapon and camera).

signal player_registered(player: PlayerController)
signal player_unregistered(player: PlayerController)

var _players: Array[PlayerController] = []


func register_player(player: PlayerController) -> void:
	if player in _players:
		return
	_players.append(player)
	player_registered.emit(player)


func unregister_player(player: PlayerController) -> void:
	var idx: int = _players.find(player)
	if idx < 0:
		return
	_players.remove_at(idx)
	player_unregistered.emit(player)


## the player this peer controls. in a solo game that is the only player.
func get_primary_player() -> PlayerController:
	for p: PlayerController in _players:
		if not is_instance_valid(p):
			continue
		if not Game.is_online() or p.is_multiplayer_authority():
			return p
	return _players[0] if not _players.is_empty() and is_instance_valid(_players[0]) else null


func get_all_players() -> Array[PlayerController]:
	return _players


func get_player_count() -> int:
	return _players.size()


## players who are still up.
func get_living_players() -> Array[PlayerController]:
	var out: Array[PlayerController] = []
	for p: PlayerController in _players:
		if is_instance_valid(p) and p.get("is_dead") != true:
			out.append(p)
	return out


func get_nearest_player(position: Vector3) -> PlayerController:
	var nearest: PlayerController = null
	var best: float = INF
	for p: PlayerController in _players:
		if not is_instance_valid(p) or p.get("is_dead") == true:
			continue
		var d: float = p.global_position.distance_squared_to(position)
		if d < best:
			best = d
			nearest = p
	return nearest


func get_weapon_manager(player: PlayerController) -> WeaponManager:
	if not is_instance_valid(player):
		return null
	return player.get_node_or_null("Head/WeaponManager") as WeaponManager


func get_primary_weapon_manager() -> WeaponManager:
	return get_weapon_manager(get_primary_player())


func get_primary_camera() -> Camera3D:
	var player: PlayerController = get_primary_player()
	if not is_instance_valid(player):
		return null
	return player.get_node_or_null("Head/Camera3D") as Camera3D


func reset() -> void:
	_players.clear()
