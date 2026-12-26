class_name Hazards
extends Node3D

# what burns, sweeps and explodes in a room, and the warnings that come before.

func add_pool(at: Vector3, radius: float, tick_damage: int, seconds: float, color: Color) -> void:
	var zone: HazardZone = HazardZone.create(radius, tick_damage, color, seconds)
	zone.position = Vector3(at.x, 0.1, at.z)
	add_child(zone)


## plays a world effect on every peer. enemy and boss attack warnings go
## through this so clients see what the host's ai is about to do.
func show_all(kind: StringName, a: Vector3, b: Vector3 = Vector3.ZERO, f1: float = 0.0, f2: float = 0.0, color: Color = Color.WHITE) -> void:
	_show(kind, a, b, f1, f2, color)
	if Game.is_online() and multiplayer.is_server():
		_rpc_show.rpc(String(kind), a, b, f1, f2, color)


@rpc("authority", "call_remote", "unreliable")
func _rpc_show(kind: String, a: Vector3, b: Vector3, f1: float, f2: float, color: Color) -> void:
	_show(StringName(kind), a, b, f1, f2, color)


func _show(kind: StringName, a: Vector3, b: Vector3, f1: float, f2: float, color: Color) -> void:
	match kind:
		&"circle":
			Vfx.telegraph_circle(a, f1, f2, color)
		&"line":
			Vfx.telegraph_line(a, b, f1, f2, color)
		&"blast":
			Vfx.blast(a, f1, color)
		&"ring":
			Vfx.ring(a, f1, color, f2)
		&"bolt":
			Vfx.lightning(a + Vector3(0, 26.0, 0), a, color, 0.22, 1.4, 0.07)
			Vfx.blast(a + Vector3(0, 0.4, 0), f1, color)
		&"wave":
			Shockwave.spawn(self, a, f1, f2, int(b.x), color, b.z, b.y > 0.5)
