class_name Hazards
extends Node3D

# what burns, sweeps and explodes in a room, and the warnings that come before.
#
# only the host's enemies think, so whatever they do has to be shown to the
# others and played to them: show_all() and sound_all() do both.

## the same sound twice within this many seconds is sent once
const ONE_SOUND: float = 0.05

var _sent: Dictionary[StringName, float] = {}


func add_pool(at: Vector3, radius: float, tick_damage: int, seconds: float, color: Color) -> void:
	var zone: HazardZone = HazardZone.create(radius, tick_damage, color, seconds)
	zone.position = Vector3(at.x, 0.1, at.z)
	add_child(zone)


func show_all(kind: StringName, a: Vector3, b: Vector3 = Vector3.ZERO, f1: float = 0.0, f2: float = 0.0, color: Color = Color.WHITE) -> void:
	_show(kind, a, b, f1, f2, color)
	show_others(kind, a, b, f1, f2, color)


## for what the host draws on its own, frame by frame.
func show_others(kind: StringName, a: Vector3, b: Vector3, f1: float, f2: float, color: Color) -> void:
	if Game.is_online() and multiplayer.is_server():
		_rpc_show.rpc(String(kind), a, b, f1, f2, color)


@rpc("authority", "call_remote", "unreliable")
func _rpc_show(kind: String, a: Vector3, b: Vector3, f1: float, f2: float, color: Color) -> void:
	_show(StringName(kind), a, b, f1, f2, color)


func _show(kind: StringName, a: Vector3, b: Vector3, f1: float, f2: float, color: Color) -> void:
	if kind != &"ring":
		color = SafeColors.for_danger(color)
	match kind:
		&"circle":
			Vfx.telegraph_circle(a, f1, f2, color)
		&"line":
			Vfx.telegraph_line(a, b, f1, f2, color)
		&"blast":
			Vfx.blast(a, f1, color)
		&"ring":
			Vfx.ring(a, f1, color, f2, b.x, b.y)
		&"beam":
			Vfx.tracer(a, b, color, f2, f1, f1)
		&"bolt":
			Vfx.lightning(a + Vector3(0, 26.0, 0), a, color, 0.22, 1.4, 0.07)
			Vfx.blast(a + Vector3(0, 0.4, 0), f1, color)
		&"wave":
			Shockwave.spawn(self, a, f1, f2, int(b.x), color, b.z, b.y > 0.5)


## heard by everybody, and felt by whoever is within `reach`.
func sound_all(sound: StringName, at: Vector3, volume_db: float = 0.0, variance: float = 0.0, quake: float = 0.0, reach: float = INF) -> void:
	_play(sound, at, volume_db, variance, quake, reach)
	if not Game.is_online() or not multiplayer.is_server():
		return
	if Game.clock - float(_sent.get(sound, -INF)) < ONE_SOUND and quake <= 0.0:
		return
	_sent[sound] = Game.clock
	_rpc_sound.rpc(String(sound), at, volume_db, variance, quake, reach)


@rpc("authority", "call_remote", "unreliable")
func _rpc_sound(sound: String, at: Vector3, volume_db: float, variance: float, quake: float, reach: float) -> void:
	_play(StringName(sound), at, volume_db, variance, quake, reach)


func _play(sound: StringName, at: Vector3, volume_db: float, variance: float, quake: float, reach: float) -> void:
	Game.sfx_at(sound, at, volume_db, variance)
	if quake > 0.0:
		Game.shake(quake, at, reach)
