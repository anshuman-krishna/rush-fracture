class_name ArenaLayouts
extends RefCounted

# the shapes a fight can have, and the quiet one between fights.

const DECK: float = ArenaParts.DECK_HEIGHT

var _room: RunData.RoomData
var _rng: RandomNumberGenerator
var _arena: Arena
var _parts: ArenaParts
var _cover: ArenaCover


func _init(room: RunData.RoomData, rng: RandomNumberGenerator, parts: ArenaParts, cover: ArenaCover) -> void:
	_room = room
	_rng = rng
	_arena = parts.arena
	_parts = parts
	_cover = cover


static func exists(layout: StringName) -> bool:
	return layout in [&"open", &"tiers", &"hall", &"junction", &"orbit", &"lanes", &"grove", &"bridges", &"colosseum",
			&"warren", &"spires"]


func lay_out(layout: StringName) -> void:
	match layout:
		&"open": _open()
		&"tiers": _tiers()
		&"hall": _hall()
		&"junction": _junction()
		&"orbit": _orbit()
		&"lanes": _lanes()
		&"grove": _grove()
		&"bridges": _bridges()
		&"colosseum": _colosseum()
		&"warren": _warren()
		&"spires": _spires()
		&"sanctum": _sanctum()


func _open() -> void:
	_arena.shape = ArenaShape.disc(34.0)
	_arena.player_spawn = Vector3(0, 2, 0)
	_arena.claim(Vector3.ZERO, 4.0, 4.0)
	var pads: int = 3
	for i: int in pads:
		var a: float = TAU * float(i) / float(pads) + _rng.randf() * 0.6
		_parts.jump_pad(Vector3(cos(a), 0, sin(a)) * 26.0, Vector3(-cos(a), 0, -sin(a)) * 9.0 + Vector3(0, 19, 0))
	# two strips running round the middle
	for i: int in 2:
		var a: float = PI * float(i) + _rng.randf_range(0.6, 1.2)
		_parts.speed_strip(Vector3(cos(a), 0, sin(a)) * 15.0, Vector3(-sin(a), 0, cos(a)), 9.0)
	_cover.scatter(_cover_count(8, 14))
	if _room.difficulty >= 1.5:
		for i: int in 2:
			var p: Vector3 = _arena.free_point(_rng, 8.0, 5.0)
			if p != Vector3.INF:
				_parts.deck(p, Vector3(_rng.randf_range(4.0, 6.0), DECK * 0.7, _rng.randf_range(4.0, 6.0)), [0, 2])


func _tiers() -> void:
	# a raised dais in the middle with ramps on all four sides
	_arena.shape = ArenaShape.disc(33.0)
	_parts.deck(Vector3.ZERO, Vector3(13.0, DECK, 13.0), [0, 1, 2, 3])
	_arena.player_spawn = Vector3(0, DECK + 2.0, 0)
	for i: int in 4:
		var a: float = TAU * float(i) / 4.0 + PI * 0.25
		var at: Vector3 = Vector3(cos(a), 0, sin(a)) * 25.0
		_parts.jump_pad(at, Vector3(-cos(a), 0, -sin(a)) * 12.0 + Vector3(0, 18, 0))
		_cover.tall_pillar(Vector3(cos(a), 0, sin(a)) * 16.0)
	_cover.scatter(_cover_count(6, 10))


func _hall() -> void:
	# a long hall with raised galleries down both sides
	_arena.shape = ArenaShape.rect(32.0, 19.0)
	_arena.player_spawn = Vector3(-24.0, 2, 0)
	_arena.claim(_arena.player_spawn, 4.0, 4.0)
	for s: float in [-1.0, 1.0]:
		_parts.deck(Vector3(0, 0, s * 15.0), Vector3(40.0, DECK, 6.0), [0, 1])
		_parts.jump_pad(Vector3(0, 0, s * 9.5), Vector3(0, 17, s * 6.0))
		# one strip each way down the hall
		_parts.speed_strip(Vector3(0, 0, s * 5.0), Vector3(-s, 0, 0), 11.0)
	for i: int in 5:
		_cover.trunk(Vector3(-20.0 + float(i) * 10.0, 0, _rng.randf_range(-2.0, 2.0)))
	_cover.scatter(_cover_count(5, 9))


func _junction() -> void:
	# four arms meeting at a hub
	_arena.shape = ArenaShape.cross(9.5, 31.0)
	_arena.player_spawn = Vector3(0, 2, 0)
	_arena.claim(Vector3.ZERO, 4.0, 4.0)
	for i: int in 4:
		var dir: Vector3 = Vector3(1, 0, 0).rotated(Vector3.UP, PI * 0.5 * float(i))
		# a deck at the end of each arm, ramp facing the hub
		_parts.deck(dir * 25.0, Vector3(9.0, DECK * 0.8, 9.0), [ArenaParts.side_toward(-dir)])
		_cover.low_wall(dir * 12.0 + dir.cross(Vector3.UP) * _rng.randf_range(-3.0, 3.0), atan2(dir.x, dir.z) + PI * 0.5)
		_parts.jump_pad(dir * 16.5 + dir.cross(Vector3.UP) * 6.0, dir * 10.0 + Vector3(0, 17, 0))
	_cover.scatter(_cover_count(4, 8))


func _orbit() -> void:
	# a ring around a mass that blocks every sightline through the middle
	_arena.shape = ArenaShape.ring(34.0, 9.0)
	_arena.player_spawn = Vector3(0, 2, 21.0)
	_arena.claim(_arena.player_spawn, 4.0, 4.0)
	_parts.central_mass(9.0)
	for i: int in 4:
		var a: float = TAU * float(i) / 4.0 + PI * 0.25
		_parts.jump_pad(Vector3(cos(a), 0, sin(a)) * 27.0, Vector3(-sin(a), 0, cos(a)) * 13.0 + Vector3(0, 17, 0))
	for i: int in 3:
		var a: float = TAU * float(i) / 3.0 + _rng.randf()
		_parts.deck(Vector3(cos(a), 0, sin(a)) * 20.0, Vector3(6.0, DECK * 0.75, 6.0), [0, 2])
	# strips that run you round the ring, all the same way
	for i: int in 4:
		var a: float = TAU * float(i) / 4.0
		_parts.speed_strip(Vector3(cos(a), 0, sin(a)) * 14.5, Vector3(-sin(a), 0, cos(a)), 8.0)
	_cover.scatter(_cover_count(6, 11))


func _lanes() -> void:
	# gauntlet: a long room of staggered barriers
	_arena.shape = ArenaShape.rect(34.0, 14.0)
	_arena.player_spawn = Vector3(-28.0, 2, 0)
	_arena.claim(_arena.player_spawn, 4.0, 4.0)
	for i: int in 6:
		var x: float = -20.0 + float(i) * 8.0
		var z: float = (-5.5 if i % 2 == 0 else 5.5) + _rng.randf_range(-1.5, 1.5)
		if i % 3 == 2:
			_cover.breakable_wall(Vector3(x, 0, z), PI * 0.5)
		else:
			_cover.half_cover(Vector3(x, 0, z), PI * 0.5)
	for i: int in 3:
		_cover.tall_pillar(Vector3(-12.0 + float(i) * 12.0, 0, 0))
	# down the middle between the pillars, toward the far end
	for x: float in [-6.0, 6.0]:
		_parts.speed_strip(Vector3(x, 0, 0), Vector3(1, 0, 0), 5.0)
	_parts.jump_pad(Vector3(0, 0, -10.5), Vector3(0, 17, 7.0))
	_parts.jump_pad(Vector3(0, 0, 10.5), Vector3(0, 17, -7.0))


func _grove() -> void:
	# a forest of trunks and spires: nothing has a long sightline, and everything is cover
	_arena.shape = ArenaShape.disc(33.0)
	_arena.player_spawn = Vector3(0, 2, 0)
	_arena.claim(Vector3.ZERO, 4.0, 4.0)
	for ring: Array in [[9.5, 5], [17.0, 8], [25.5, 11]]:
		var turn: float = _rng.randf() * TAU
		var count: int = ring[1]
		for i: int in count:
			var a: float = turn + TAU * float(i) / float(count) + _rng.randf_range(-0.12, 0.12)
			var at: Vector3 = Vector3(cos(a), 0, sin(a)) * (float(ring[0]) + _rng.randf_range(-1.2, 1.2))
			if i % 3 == 0:
				_cover.trunk(at, _rng.randf_range(1.0, 1.4))
			else:
				_cover.tall_pillar(at)
	for i: int in 2:
		var a: float = PI * float(i) + _rng.randf() * 0.8
		_parts.jump_pad(Vector3(cos(a), 0, sin(a)) * 29.5, Vector3(-cos(a), 0, -sin(a)) * 12.0 + Vector3(0, 19, 0))
	_cover.scatter(_cover_count(2, 5))


func _bridges() -> void:
	# two galleries and a crossing between them: the floor is two pits with high ground on three sides
	_arena.shape = ArenaShape.rect(31.0, 21.0)
	_arena.player_spawn = Vector3(-25.0, 2, 0)
	_arena.claim(_arena.player_spawn, 4.0, 4.0)
	for s: float in [-1.0, 1.0]:
		_parts.deck(Vector3(0, 0, s * 16.5), Vector3(38.0, DECK, 6.0), [0, 1])
		_parts.jump_pad(Vector3(s * 14.0, 0, s * 9.0), Vector3(0, 17, s * 6.5))
	_parts.deck(Vector3(4.0, 0, 0), Vector3(9.0, DECK, 11.0), [0, 1])
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_cover.tall_pillar(Vector3(4.0 + sx * 13.0, 0, sz * 6.0))
	_cover.scatter(_cover_count(4, 8))


func _colosseum() -> void:
	# a pit ringed with stands: fight in the open, or take a stand and hold its ramp
	_arena.shape = ArenaShape.disc(35.0)
	_arena.player_spawn = Vector3(0, 2, 0)
	_arena.claim(Vector3.ZERO, 4.0, 4.0)
	var stands: int = 6
	var turn: float = _rng.randf() * TAU
	for i: int in stands:
		var a: float = turn + TAU * float(i) / float(stands)
		var dir: Vector3 = Vector3(cos(a), 0, sin(a))
		_parts.deck(dir * 25.5, Vector3(7.0, DECK * (0.8 if i % 2 == 0 else 1.2), 7.0), [ArenaParts.side_toward(-dir)])
		var b: float = a + PI / float(stands)
		if i % 2 == 0:
			_parts.jump_pad(Vector3(cos(b), 0, sin(b)) * 12.0, Vector3(cos(b), 0, sin(b)) * 12.0 + Vector3(0, 18, 0))
		else:
			_cover.low_wall(Vector3(cos(b), 0, sin(b)) * 14.0, -b)
	_cover.scatter(_cover_count(3, 6))


func _warren() -> void:
	# a grid of low walls: lanes to run, corners to break line of sight, nothing tall
	_arena.shape = ArenaShape.rect(31.0, 21.0)
	_arena.player_spawn = Vector3(-26.0, 2, 0)
	_arena.claim(_arena.player_spawn, 4.0, 4.0)
	for gx: int in range(-2, 3):
		for gz: int in range(-1, 2):
			var at: Vector3 = Vector3(float(gx) * 10.5 + _rng.randf_range(-1.5, 1.5), 0, float(gz) * 12.0 + _rng.randf_range(-1.5, 1.5))
			var yaw: float = PI * 0.5 if (gx + gz) % 2 == 0 else 0.0
			match _rng.randi() % 5:
				0: _cover.breakable_wall(at, yaw)
				1: _cover.half_cover(at, yaw)
				2: _cover.barrier_arc(at, yaw)
				_: _cover.low_wall(at, yaw)
	_parts.jump_pad(Vector3(0, 0, -16.5), Vector3(0, 17, 8.0))
	_parts.jump_pad(Vector3(0, 0, 16.5), Vector3(0, 17, -8.0))
	_cover.scatter(_cover_count(2, 4))


func _spires() -> void:
	# five platforms climbing in a circle, each a step higher than the last
	_arena.shape = ArenaShape.disc(34.0)
	_arena.player_spawn = Vector3(0, 2, 0)
	_arena.claim(Vector3.ZERO, 4.0, 4.0)
	var steps: int = 5
	var turn: float = _rng.randf() * TAU
	for i: int in steps:
		var a: float = turn + TAU * float(i) / float(steps)
		var dir: Vector3 = Vector3(cos(a), 0, sin(a))
		var tangent: Vector3 = Vector3(-sin(a), 0, cos(a))
		var height: float = DECK * (0.6 + 0.3 * float(i))
		# one ramp back toward the lower step, one toward the middle
		_parts.deck(dir * 17.0, Vector3(7.0, height, 7.0), [ArenaParts.side_toward(-tangent), ArenaParts.side_toward(-dir)])
		var b: float = a + PI / float(steps)
		_parts.jump_pad(Vector3(cos(b), 0, sin(b)) * 28.0, Vector3(-cos(b), 0, -sin(b)) * 11.0 + Vector3(0, 20, 0))
	_cover.scatter(_cover_count(3, 6))


func _sanctum() -> void:
	# small, quiet, nothing to hide behind
	_arena.shape = ArenaShape.disc(17.0)
	_arena.player_spawn = Vector3(0, 2, 9.0)
	_arena.focus_point = Vector3(0, 0, -6.0)
	_arena.claim(_arena.focus_point, 3.0, 3.0)
	_arena.claim(_arena.player_spawn, 3.0, 3.0)
	for i: int in 6:
		var a: float = TAU * float(i) / 6.0 + PI / 6.0
		_cover.tall_pillar(Vector3(cos(a), 0, sin(a)) * 13.0)


func _cover_count(lo: int, hi: int) -> int:
	if _room.type == RoomDefinitions.RoomType.SWARM:
		return lo - 2
	return clampi(lo + int((_room.difficulty - 1.0) * 3.0), lo, hi)
