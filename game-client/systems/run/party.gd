class_name Party
extends Node

# keeps everyone in an online run together.
#
# the host decides: when the run starts, that a room is clear, which door is
# taken and how it ends. each of those goes out with the host's reading of the
# clock, since the others' drift by as long as a message takes to reach them.
# the other way go the things only a player's own game knows: it has loaded, it
# is done choosing, its player is down or took a curse.
#
# alone there is nobody to ask, and everything happens at once.

## host or alone: start the run now
signal start_due
## this game is ready, and somebody else's is still loading
signal kept_waiting
## the others: the host started this one
signal run_received(cfg: Dictionary)
## host: a door is picked, and waits for whoever is still choosing
signal held_up
## host: the curses everybody took add up to something else
signal curse_changed

const LOADING_PATIENCE: float = 20.0
const CHOOSING_PATIENCE: float = 20.0

var _net: NetworkManager
var _cfg: Dictionary = {}
var _loading_left: float = -1.0
## the door the host picked, until everyone is through it (-1 = none)
var _door: int = -1
var _choosing_left: float = 0.0
## the doors taken so far, for whoever is still loading
var _way: Array[int] = []

# all by peer id
var _loaded: Dictionary = {}
var _done_choosing: Dictionary = {}
var _down: Dictionary = {}
## how much faster each player's curses make the enemies
var _curses: Dictionary = {}

@onready var _run: RunManager = $"../RunManager"


func _ready() -> void:
	_run.run_started.connect(func(_data: RunData) -> void:
		_way.clear()
		_curses.clear()
		curse_changed.emit())
	_run.room_entered.connect(func(_room: RunData.RoomData) -> void:
		_door = -1
		_done_choosing.clear()
		everyone_is_up())


func bind(net: NetworkManager) -> void:
	_net = net
	_net.player_disconnected.connect(_on_player_left)


func _process(delta: float) -> void:
	if _loading_left >= 0.0:
		_loading_left -= delta
		if _loading_left < 0.0:
			start_due.emit()
	if _door >= 0 and _run.is_active:
		_choosing_left -= delta
		if _choosing_left <= 0.0:
			_go_through(_door)


func _on_player_left(id: int) -> void:
	for list: Dictionary in [_loaded, _done_choosing, _down, _curses]:
		list.erase(id)
	if not Game.is_host_or_solo():
		return
	curse_changed.emit()
	# they may have been the one everybody waited for, or the last one standing.
	# in a cleared room that is no loss: the next one gets everybody back up
	_go_once_all_have_chosen.call_deferred()
	if _loading_left >= 0.0:
		_start_once_all_have_loaded()
	elif _run.is_active and _run.data.current_room().status != RoomDefinitions.RoomStatus.CLEARED:
		_fail_once_all_are_down()


# --- starting ---------------------------------------------------------------------

## this game has the run scene loaded.
func i_am_ready() -> void:
	if not Game.is_online():
		start_due.emit()
		return
	if Game.is_host_or_solo():
		_loaded[Game.peer_id()] = true
		_loading_left = LOADING_PATIENCE
		_start_once_all_have_loaded()
	else:
		_rpc_loaded.rpc_id(1)
	if not _run.is_active:
		kept_waiting.emit()


## host: gives the run to everyone who has loaded. the rest ask for it once they are ready.
func send_run(cfg: Dictionary) -> void:
	_cfg = cfg
	for id: int in _loaded:
		if id != Game.peer_id():
			_rpc_run.rpc_id(id, cfg)


func _start_once_all_have_loaded() -> void:
	if _loaded.has_all(_net.connected_peers):
		_loading_left = -1.0
		start_due.emit()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_loaded() -> void:
	if not Game.is_host_or_solo():
		return
	var id: int = multiplayer.get_remote_sender_id()
	_loaded[id] = true
	if _loading_left >= 0.0:
		_start_once_all_have_loaded()
	elif _run.is_active:
		_rpc_run.rpc_id(id, _cfg.merged({"elapsed": _run.data.elapsed_time, "doors": _way}))
		if _run.data.current_room().status == RoomDefinitions.RoomStatus.CLEARED:
			_rpc_room_cleared.rpc_id(id, _run.data.elapsed_time)


@rpc("authority", "call_remote", "reliable")
func _rpc_run(cfg: Dictionary) -> void:
	run_received.emit(cfg)


# --- from room to room ------------------------------------------------------------

func clear_room() -> void:
	if not Game.is_host_or_solo():
		return
	if Game.is_online():
		_rpc_room_cleared.rpc(_run.data.elapsed_time)
	_run.on_room_enemies_cleared()


@rpc("authority", "call_remote", "reliable")
func _rpc_room_cleared(at: float) -> void:
	_run.set_clock(at)
	_run.on_room_enemies_cleared()


## this player has taken everything the room pays.
func done_choosing() -> void:
	if not Game.is_online():
		return
	if Game.is_host_or_solo():
		_note_done(Game.peer_id())
	else:
		_rpc_done_choosing.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_done_choosing() -> void:
	if Game.is_host_or_solo():
		_note_done(multiplayer.get_remote_sender_id())


func _note_done(id: int) -> void:
	_done_choosing[id] = true
	_go_once_all_have_chosen()


## leaving a room closes everyone's panels, so going early would cost the
## slower players their pick. the host waits for them, but not forever.
func take_door(option: int) -> void:
	if not Game.is_host_or_solo():
		_rpc_ask_for_door.rpc_id(1)
		return
	if _all_have_chosen():
		_go_through(option)
		return
	if _door < 0:
		_choosing_left = CHOOSING_PATIENCE
	_door = option
	held_up.emit()


## everybody who is in the run, that is. some may still be loading.
func _all_have_chosen() -> bool:
	return _done_choosing.has_all(_loaded.keys())


func _go_once_all_have_chosen() -> void:
	if _door >= 0 and _all_have_chosen():
		_go_through(_door)


func _go_through(option: int) -> void:
	_door = -1
	_way.append(option)
	if Game.is_online():
		_rpc_door_taken.rpc(option, _run.data.elapsed_time)
	_run.advance_to_next_room(option)


@rpc("authority", "call_remote", "reliable")
func _rpc_door_taken(option: int, at: float) -> void:
	_run.set_clock(at)
	_run.advance_to_next_room(option)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_ask_for_door() -> void:
	# only when there is exactly one way forward; a real choice is the host's
	if Game.is_host_or_solo() and _run.data and _run.data.next_options().size() <= 1:
		var room: RunData.RoomData = _run.data.current_room()
		if room and room.status == RoomDefinitions.RoomStatus.CLEARED:
			take_door(0)


# --- the end ----------------------------------------------------------------------

func complete_run() -> void:
	if not Game.is_host_or_solo():
		_rpc_ask_to_complete.rpc_id(1)
		return
	if Game.is_online():
		_rpc_run_completed.rpc(_run.data.elapsed_time)
	_run.complete_run()


@rpc("authority", "call_remote", "reliable")
func _rpc_run_completed(at: float) -> void:
	_run.set_clock(at)
	_run.complete_run()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_ask_to_complete() -> void:
	# a versus match ends with the duel, never because somebody asked
	if Game.is_host_or_solo() and _run.data and _run.data.is_final_room() and _run.data.mode != RunData.MODE_VERSUS:
		complete_run()


func fail_run() -> void:
	if Game.is_online():
		_rpc_run_failed.rpc(_run.data.elapsed_time)
	_run.fail_run()


@rpc("authority", "call_remote", "reliable")
func _rpc_run_failed(at: float) -> void:
	_run.set_clock(at)
	_run.fail_run()


## this player is down. together the run goes on until nobody is left standing.
func report_down() -> void:
	if not Game.is_online():
		_run.fail_run()
	elif Game.is_host_or_solo():
		_note_down(Game.peer_id())
	else:
		_rpc_down.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_down() -> void:
	if Game.is_host_or_solo():
		_note_down(multiplayer.get_remote_sender_id())


func _note_down(id: int) -> void:
	_down[id] = true
	_fail_once_all_are_down()


func _fail_once_all_are_down() -> void:
	if _run.is_active and not _down.is_empty() and _down.has_all(_loaded.keys()):
		fail_run()


func everyone_is_up() -> void:
	_down.clear()


# --- curses -----------------------------------------------------------------------

# a cursed pick makes the enemies faster for everyone. only the host moves
# them, so the others tell it about theirs.

func set_curse(amount: float) -> void:
	if Game.is_host_or_solo():
		_curses[Game.peer_id()] = amount
		curse_changed.emit()
	else:
		_rpc_curse.rpc_id(1, amount)


func curse() -> float:
	var sum: float = 0.0
	for id: int in _curses:
		sum += _curses[id]
	return sum


@rpc("any_peer", "call_remote", "reliable")
func _rpc_curse(amount: float) -> void:
	if Game.is_host_or_solo() and is_finite(amount):
		_curses[multiplayer.get_remote_sender_id()] = clampf(amount, 0.0, 2.0)
		curse_changed.emit()
