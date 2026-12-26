class_name PvPManager
extends Node

# the duel that ends a versus match. everybody gets a health pool of its own
# for it. the host decides every hit: the others ask for theirs, and hear what
# came of it.

signal player_eliminated(peer_id: int)
signal match_over(winner_peer_id: int)

const HEALTH: int = 200

var _modes: GameModeManager
var _players: PlayerManager
var _active: bool = false
var _health: Dictionary[int, int] = {}
var _out: Dictionary[int, bool] = {}


func setup(modes: GameModeManager, players: PlayerManager) -> void:
	_modes = modes
	_players = players


func start_pvp() -> void:
	_active = true
	_out.clear()
	_health.clear()
	for player: PlayerController in _players.get_all_players():
		_health[player.get_multiplayer_authority()] = HEALTH
		player.health = player.max_health


func stop_pvp() -> void:
	_active = false


func is_active() -> bool:
	return _active


func get_pvp_health(peer_id: int) -> int:
	return _health.get(peer_id, 0)


## `attacker` hit `target`, on the attacker's own machine.
func try_pvp_damage(attacker: PlayerController, target: PlayerController, base_damage: int) -> void:
	var from: int = attacker.get_multiplayer_authority()
	var to: int = target.get_multiplayer_authority()
	if not _active or from == to or _out.has(to):
		return
	var damage: int = _modes.get_pvp_damage(base_damage)
	if Game.is_host_or_solo():
		_hit(to, damage, from)
	else:
		_rpc_ask_for_hit.rpc_id(1, to, damage)


## a player who leaves in the middle of a duel loses it. every peer hears
## about the departure, so each one works this out for itself.
func forfeit(peer_id: int) -> void:
	if _active and _health.has(peer_id) and not _out.has(peer_id):
		_eliminate(peer_id)


## host: this one counts, for everybody.
func _hit(target: int, damage: int, attacker: int) -> void:
	_apply(target, damage, attacker)
	if Game.is_online():
		_rpc_hit.rpc(target, damage, attacker)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_ask_for_hit(target: int, damage: int) -> void:
	if not Game.is_host_or_solo() or not _active:
		return
	# whoever asks speaks only for themselves, and only about somebody else who
	# is still in it. no single hit is worth more than a whole health bar
	var sender: int = multiplayer.get_remote_sender_id()
	if target == sender or not _health.has(target) or _out.has(target) or not _health.has(sender) or _out.has(sender):
		return
	if damage > 0:
		_hit(target, mini(damage, HEALTH), sender)


@rpc("authority", "call_remote", "reliable")
func _rpc_hit(target: int, damage: int, attacker: int) -> void:
	if _active:
		_apply(target, damage, attacker)


func _apply(target: int, damage: int, attacker: int) -> void:
	_health[target] = maxi(get_pvp_health(target) - damage, 0)
	_modes.register_damage_dealt(attacker, damage)
	# the screen shakes and flashes for the one who was hit. this runs on every
	# machine, and only theirs may touch their player
	for player: PlayerController in _players.get_all_players():
		if player.get_multiplayer_authority() == target and player.is_multiplayer_authority():
			player.take_damage(damage / 3)
	if _health[target] == 0:
		_modes.register_pvp_kill(attacker)
		_eliminate(target)


func _eliminate(peer_id: int) -> void:
	_out[peer_id] = true
	player_eliminated.emit(peer_id)
	var standing: Array[int] = _health.keys().filter(func(id: int) -> bool: return not _out.has(id))
	if standing.size() <= 1:
		match_over.emit(standing[0] if standing.size() == 1 else -1)
