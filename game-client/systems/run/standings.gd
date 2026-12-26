class_name Standings
extends Node

# how everybody in an online run is doing. each player's own game counts their
# kills, damage and rooms, and tells the others every now and then.

const EVERY: float = 2.0

## how long a message takes to the host and back, by player
var pings: Dictionary[int, int] = {}

var _modes: GameModeManager
var _net: NetworkManager
var _next_in: float = EVERY

@onready var _run: RunManager = $"../RunManager"


func bind(modes: GameModeManager, net: NetworkManager) -> void:
	_modes = modes
	_net = net


func _process(delta: float) -> void:
	_next_in -= delta
	if _next_in <= 0.0 and _run.is_active:
		share()


func of(id: int) -> GameModeManager.MatchScore:
	_modes.ensure_score(id)
	return _modes.scores[id]


func share() -> void:
	_next_in = EVERY
	if not Game.is_online():
		return
	var mine: GameModeManager.MatchScore = of(Game.peer_id())
	pings[Game.peer_id()] = 0 if Game.is_host_or_solo() else int(_net.estimated_ping_ms)
	_rpc_standing.rpc(mine.enemy_kills, mine.damage_dealt, mine.rooms_cleared, pings[Game.peer_id()])


@rpc("any_peer", "call_remote", "reliable")
func _rpc_standing(kills: int, damage: int, rooms: int, ping: int) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	var theirs: GameModeManager.MatchScore = of(sender)
	theirs.enemy_kills = clampi(kills, 0, 100000)
	theirs.damage_dealt = clampi(damage, 0, 100000000)
	theirs.rooms_cleared = clampi(rooms, 0, 1000)
	pings[sender] = clampi(ping, 0, 9999)
