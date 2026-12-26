class_name BossArenas
extends RefCounted

# where each boss is fought: always the same for the same boss, since the
# room is part of the fight.

const DECK: float = ArenaParts.DECK_HEIGHT

var _arena: Arena
var _parts: ArenaParts
var _cover: ArenaCover


func _init(parts: ArenaParts, cover: ArenaCover) -> void:
	_arena = parts.arena
	_parts = parts
	_cover = cover


func lay_out(boss_id: StringName) -> void:
	match boss_id:
		&"warden": _warden()
		&"matriarch": _matriarch()
		&"stalker": _stalker()
		&"core": _core()
		&"harrower": _harrower()
		&"choir": _choir()
		_: _titan()


func _warden() -> void:
	_arena.shape = ArenaShape.disc(32.0)
	_arena.player_spawn = Vector3(0, 2, 18.0)
	_arena.boss_spawn = Vector3(0, 0.2, -12.0)
	_arena.claim(_arena.player_spawn, 4.0, 4.0)
	_arena.claim(_arena.boss_spawn, 5.0, 5.0)
	for i: int in 8:
		var a: float = TAU * float(i) / 8.0 + PI / 8.0
		_cover.low_wall(Vector3(cos(a), 0, sin(a)) * 15.0, -a)
	for i: int in 4:
		var a: float = TAU * float(i) / 4.0
		_cover.tall_pillar(Vector3(cos(a), 0, sin(a)) * 23.0)
		var b: float = a + PI * 0.25
		_parts.jump_pad(Vector3(cos(b), 0, sin(b)) * 26.0, Vector3(-cos(b), 0, -sin(b)) * 10.0 + Vector3(0, 18, 0))


func _matriarch() -> void:
	_arena.shape = ArenaShape.disc(36.0)
	_arena.player_spawn = Vector3(0, 2, 22.0)
	_arena.boss_spawn = Vector3(0, 0.2, -14.0)
	_arena.claim(_arena.player_spawn, 4.0, 4.0)
	_arena.claim(_arena.boss_spawn, 8.0, 8.0)
	for i: int in 6:
		var a: float = TAU * float(i) / 6.0 + PI / 6.0
		_cover.breakable_wall(Vector3(cos(a), 0, sin(a)) * 19.0, -a)
	for i: int in 3:
		var a: float = TAU * float(i) / 3.0 + PI * 0.5
		_parts.deck(Vector3(cos(a), 0, sin(a)) * 28.0, Vector3(7.0, DECK, 7.0), [0, 1, 2, 3])
		var b: float = a + PI / 3.0
		_parts.jump_pad(Vector3(cos(b), 0, sin(b)) * 29.0, Vector3(-cos(b), 0, -sin(b)) * 11.0 + Vector3(0, 19, 0))


func _stalker() -> void:
	_arena.shape = ArenaShape.rect(28.0, 22.0)
	_arena.player_spawn = Vector3(0, 2, 14.0)
	_arena.boss_spawn = Vector3(0, 0.2, -12.0)
	_arena.claim(_arena.player_spawn, 4.0, 4.0)
	_arena.claim(_arena.boss_spawn, 4.0, 4.0)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_cover.tall_pillar(Vector3(sx * 13.0, 0, sz * 10.0))
			_parts.jump_pad(Vector3(sx * 23.0, 0, sz * 17.0), Vector3(-sx * 9.0, 18, -sz * 7.0))


func _titan() -> void:
	_arena.shape = ArenaShape.disc(36.0)
	_arena.player_spawn = Vector3(0, 2, 22.0)
	_arena.boss_spawn = Vector3(0, 0.2, -14.0)
	_arena.claim(_arena.player_spawn, 4.0, 4.0)
	_arena.claim(_arena.boss_spawn, 7.0, 7.0)
	for i: int in 6:
		var a: float = TAU * float(i) / 6.0
		_cover.trunk(Vector3(cos(a), 0, sin(a)) * 24.0, 1.6)
	for i: int in 4:
		var a: float = TAU * float(i) / 4.0 + PI * 0.25
		_parts.jump_pad(Vector3(cos(a), 0, sin(a)) * 30.0, Vector3(-cos(a), 0, -sin(a)) * 12.0 + Vector3(0, 20, 0))


func _core() -> void:
	_arena.shape = ArenaShape.disc(34.0)
	_arena.player_spawn = Vector3(0, 2, 24.0)
	_arena.boss_spawn = Vector3(0, 0.2, 0)
	_arena.claim(_arena.player_spawn, 4.0, 4.0)
	_arena.claim(_arena.boss_spawn, 6.0, 6.0)
	for i: int in 6:
		var a: float = TAU * float(i) / 6.0 + PI / 6.0
		_cover.barrier_arc(Vector3(cos(a), 0, sin(a)) * 17.0, atan2(-cos(a), -sin(a)))
	for i: int in 4:
		var a: float = TAU * float(i) / 4.0
		_parts.jump_pad(Vector3(cos(a), 0, sin(a)) * 28.0, Vector3(-sin(a), 0, cos(a)) * 12.0 + Vector3(0, 19, 0))


func _harrower() -> void:
	# wide and nearly bare: room to run, and a few trunks to put between you and it
	_arena.shape = ArenaShape.disc(38.0)
	_arena.player_spawn = Vector3(0, 2, 24.0)
	_arena.boss_spawn = Vector3(0, 0.2, -16.0)
	_arena.claim(_arena.player_spawn, 4.0, 4.0)
	_arena.claim(_arena.boss_spawn, 7.0, 7.0)
	for i: int in 5:
		var a: float = TAU * float(i) / 5.0 + PI * 0.1
		_cover.trunk(Vector3(cos(a), 0, sin(a)) * 19.0, 1.5)
	for i: int in 4:
		var a: float = TAU * float(i) / 4.0 + PI * 0.25
		_parts.jump_pad(Vector3(cos(a), 0, sin(a)) * 31.0, Vector3(-cos(a), 0, -sin(a)) * 13.0 + Vector3(0, 19, 0))


func _choir() -> void:
	# cover in rings: the patterns come from the middle, so what matters is what you can stand behind
	_arena.shape = ArenaShape.disc(36.0)
	_arena.player_spawn = Vector3(0, 2, 24.0)
	_arena.boss_spawn = Vector3(0, 0.2, -8.0)
	_arena.claim(_arena.player_spawn, 4.0, 4.0)
	_arena.claim(_arena.boss_spawn, 7.0, 7.0)
	for i: int in 5:
		var a: float = TAU * float(i) / 5.0 + PI * 0.3
		_cover.barrier_arc(Vector3(cos(a), 0, sin(a)) * 21.0, atan2(-cos(a), -sin(a)))
	for i: int in 3:
		var a: float = TAU * float(i) / 3.0 + PI * 0.5
		_parts.deck(Vector3(cos(a), 0, sin(a)) * 29.0, Vector3(6.0, DECK * 0.8, 6.0), [0, 1, 2, 3])
	for i: int in 4:
		var a: float = TAU * float(i) / 4.0 + PI * 0.25
		_parts.jump_pad(Vector3(cos(a), 0, sin(a)) * 13.0, Vector3(cos(a), 0, sin(a)) * 11.0 + Vector3(0, 18, 0))
