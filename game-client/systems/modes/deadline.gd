class_name Deadline
extends Node

# the clock of deadline mode. it only runs while there is something to fight,
# and kills and cleared rooms put time back on it. online the host keeps it,
# and tells the others what it reads.

signal ran_out

const START: float = 80.0
const PER_KILL: float = 1.5
const PER_ROOM: float = 12.0
const SEND_EVERY: float = 0.5

## seconds left, or -1 when this run has no clock
var left: float = -1.0
var _send_in: float = 0.0

@onready var _run: RunManager = $"../RunManager"
@onready var _rooms: RoomController = $"../RoomController"


func _ready() -> void:
	_run.run_started.connect(func(data: RunData) -> void:
		left = START if data.mode == RunData.MODE_DEADLINE else -1.0)
	_run.room_cleared.connect(func(room: RunData.RoomData) -> void:
		if not room.is_peaceful():
			_put_back(PER_ROOM))
	_rooms.enemy_killed.connect(func(enemy: Node3D, _info: DamageInfo) -> void:
		if enemy.get("counts_for_room") == true:
			_put_back(PER_KILL))


func _put_back(seconds: float) -> void:
	if left >= 0.0 and Game.is_host_or_solo():
		left += seconds


func _process(delta: float) -> void:
	if left < 0.0 or not _run.is_active or not _rooms.room_active or not Game.is_host_or_solo():
		return
	left = maxf(0.0, left - delta)
	if Game.is_online():
		_send_in -= delta
		if _send_in <= 0.0:
			_send_in = SEND_EVERY
			_rpc_reads.rpc(left)
	if left <= 0.0:
		left = -1.0
		ran_out.emit()


@rpc("authority", "call_remote", "unreliable")
func _rpc_reads(seconds: float) -> void:
	left = seconds
