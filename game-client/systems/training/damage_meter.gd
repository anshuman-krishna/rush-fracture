class_name DamageMeter
extends RefCounted

# adds up what the player deals. a bout begins with a hit and is over once
# nothing has landed for a while. its numbers stay up until the next one.
# times are readings of Game.clock.

const QUIET: float = 2.5

var total: int = 0
## the most that landed within any one second of the bout
var best_second: int = 0

var _began: float = 0.0
var _last: float = -INF
## how often something landed. the pellets of one blast are one time
var _times: int = 0
var _recent: Array[Vector2] = []


func add(amount: int, now: float) -> void:
	if now - _last > QUIET:
		reset()
		_began = now
	if now > _last:
		_times += 1
	_last = now
	total += amount
	_recent.append(Vector2(now, amount))
	best_second = maxi(best_second, last_second(now))


func reset() -> void:
	total = 0
	best_second = 0
	_times = 0
	_last = -INF
	_recent.clear()


## damage a second over the whole bout. from the first hit to the last there is
## one pause fewer than there are hits, and a slow weapon would look faster than
## it is, so the missing one is put back.
func per_second() -> float:
	if _times == 0:
		return 0.0
	var pauses: float = maxf(1.0, _times - 1)
	return total / maxf(1.0, (_last - _began) * _times / pauses)


func last_second(now: float) -> int:
	while not _recent.is_empty() and now - _recent[0].x >= 1.0:
		_recent.pop_front()
	var sum: float = 0.0
	for hit: Vector2 in _recent:
		sum += hit.y
	return int(sum)
