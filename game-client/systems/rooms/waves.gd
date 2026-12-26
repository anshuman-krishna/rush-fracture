class_name Waves
extends RefCounted

# a fight cut into waves. the next one comes when the last is nearly dead, or
# after a while regardless, so nobody can stall a room by running in circles.

const PAUSE: float = 0.9
const PATIENCE: float = 16.0
## the next wave is called once this much of the last is left
const NEARLY_DEAD: float = 0.25

var index: int = 0
var total: int:
	get:
		return _waves.size()

var _waves: Array = []
var _size: int = 0
var _waited: float = 0.0
var _due_in: float = -1.0


static func for_room(room: RunData.RoomData, rng: RandomNumberGenerator) -> Waves:
	var entries: Array[Dictionary] = EnemyComposition.build(room, rng)
	var count: int = 1
	if room.type == RoomDefinitions.RoomType.GAUNTLET or entries.size() > 12:
		count = 3
	elif entries.size() > 5:
		count = 2
	var out: Waves = Waves.new()
	out._waves = EnemyComposition.split_waves(entries, count)
	return out


func is_last() -> bool:
	return index >= total


func next() -> Array:
	var wave: Array = _waves[index]
	index += 1
	_size = wave.size()
	_waited = 0.0
	return wave


## the last wave is dead: the next one is called now.
func call_next() -> void:
	_due_in = PAUSE


## true when the next wave is to be sent in.
func tick(delta: float, alive: int) -> bool:
	if _due_in >= 0.0:
		_due_in -= delta
		return _due_in < 0.0
	if not is_last():
		_waited += delta
		if alive <= maxi(1, ceili(_size * NEARLY_DEAD)) or _waited >= PATIENCE:
			call_next()
	return false
