class_name Versus
extends Node

# what a versus match adds to a run: a scoreboard everyone shares, and the
# duel in the last room that decides it.

signal duel_began
signal decided(won: bool)

var in_duel: bool = false
var pvp: PvPManager

var _modes: GameModeManager
var _net: NetworkManager

@onready var _run: RunManager = $"../RunManager"
@onready var _rooms: RoomController = $"../RoomController"
@onready var _party: Party = $"../Party"
@onready var _players: PlayerManager = $"../PlayerManager"
@onready var _fractures: FractureManager = $"../FractureManager"
@onready var _audio: AudioManager = $"../AudioManager"
@onready var _announce: RoomAnnounce = $"../UI/RoomAnnounce"


func _init() -> void:
	pvp = PvPManager.new()
	pvp.name = "PvPManager"
	add_child(pvp)


func bind(modes: GameModeManager, net: NetworkManager) -> void:
	_modes = modes
	_net = net
	pvp.player_eliminated.connect(_on_eliminated)
	pvp.match_over.connect(_on_match_over)
	if not Game.is_online():
		return
	pvp.setup(modes, _players, net)
	net.player_disconnected.connect(pvp.forfeit)
	for id: int in net.connected_peers:
		modes.ensure_score(id)
		if modes.is_race():
			modes.register_race_peer(id)


func stop() -> void:
	in_duel = false
	pvp.stop_pvp()


## true when the duel comes next, and no reward.
func on_room_cleared() -> bool:
	if not _modes.is_versus():
		return false
	_modes.on_race_room_cleared(Game.peer_id())
	_share_score.call_deferred()
	if not _modes.should_start_encounter() and not _run.data.is_final_room():
		return false
	# the host opens the duel for everyone; a client just waits for it
	if Game.is_host_or_solo():
		_open_duel()
	return true


# --- the scoreboard ---------------------------------------------------------------

# each player's own game counts their kills, damage and rooms, so it tells the others.

func _share_score() -> void:
	if not Game.is_online() or not _modes.is_versus():
		return
	_modes.ensure_score(Game.peer_id())
	var mine: GameModeManager.MatchScore = _modes.scores[Game.peer_id()]
	_rpc_score.rpc(mine.enemy_kills, mine.damage_dealt, mine.rooms_cleared)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_score(kills: int, damage: int, rooms: int) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	_modes.ensure_score(sender)
	var theirs: GameModeManager.MatchScore = _modes.scores[sender]
	theirs.enemy_kills = clampi(kills, 0, 100000)
	theirs.damage_dealt = clampi(damage, 0, 100000000)
	theirs.rooms_cleared = clampi(rooms, 0, 1000)


# --- the duel ---------------------------------------------------------------------

func _open_duel() -> void:
	if not Game.is_online():
		# nobody to fight: the gauntlet was all of it
		_fractures.end_fracture()
		_rooms.clear_current_room()
		_announce.show_text("run complete", Color(0.4, 1.0, 0.5))
		_party.complete_run()
		return
	_begin_duel()
	_rpc_begin_duel.rpc()


@rpc("authority", "call_remote", "reliable")
func _rpc_begin_duel() -> void:
	_begin_duel()


func _begin_duel() -> void:
	in_duel = true
	_fractures.end_fracture()
	_rooms.clear_for_duel()
	# deferred: the kill that ended the room is still being counted
	_share_score.call_deferred()
	duel_began.emit()
	_announce.show_fracture("pvp encounter", "last one standing")
	_audio.set_music_state(AudioManager.MusicState.BOSS)
	Game.sfx(&"boss_warning", 0.0)
	# everyone starts evenly spaced on a circle. the slot comes from the peer
	# ids in order, which is the one list every peer agrees on.
	var peers: Array[int] = _net.connected_peers.duplicate()
	peers.sort()
	var slot: int = maxi(0, peers.find(Game.peer_id()))
	var player: PlayerController = Game.local_player()
	player.is_dead = false
	player.health = player.max_health
	player.teleport(_rooms.duel_spawn_point(slot, peers.size()))
	_party.everyone_is_up()
	pvp.start_pvp()
	_modes.start_pvp()


func _on_eliminated(peer_id: int) -> void:
	if peer_id == Game.peer_id():
		_announce.show_text("eliminated", Color(1.0, 0.2, 0.15))
	else:
		_announce.show_text("opponent down", Color(0.4, 1.0, 0.5))


func _on_match_over(winner_peer_id: int) -> void:
	stop()
	_modes.end_pvp(winner_peer_id)
	var won: bool = winner_peer_id == Game.peer_id()
	_announce.show_text("victory" if won else "defeated", Color(0.4, 1.0, 0.5) if won else Color(1.0, 0.2, 0.15))
	Game.sfx(&"boss_death" if won else &"player_damage", 0.0)

	var data: RunData = _run.data
	if not data:
		return
	data.status = RunData.RunStatus.COMPLETED if won else RunData.RunStatus.FAILED
	_run.is_active = false
	data.run_tags = PackedStringArray([tr("mode: %s") % _modes.get_mode_name(), tr("victory") if won else tr("defeat")])
	var scores: Dictionary = _modes.get_score_summary()
	for peer_id: int in scores:
		data.run_tags.append(tr("%s: %d pts") % [tr("you") if peer_id == Game.peer_id() else _net.name_of(peer_id), scores[peer_id].total])
	decided.emit(won)
