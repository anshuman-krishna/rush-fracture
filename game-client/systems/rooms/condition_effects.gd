class_name ConditionEffects
extends Node

# the part of a room's condition that happens over time: lightning, wounds
# that close, bodies that burst. what a condition does to stats is in
# RoomConditions. host only.

const REGROW_EVERY: float = 0.5

var _condition: StringName = &""
var _strike_in: float = 0.0
var _regrow_in: float = 0.0

@onready var _rooms: RoomController = get_parent()


func settle(room: RunData.RoomData) -> void:
	_condition = RoomConditions.of(room)
	_strike_in = RoomConditions.STORM_INTERVAL + 1.5
	_regrow_in = 0.0


## while the fight is on.
func tick(delta: float) -> void:
	match _condition:
		&"overgrowth":
			_regrow_in -= delta
			if _regrow_in <= 0.0:
				_regrow_in = REGROW_EVERY
				_regrow()
		&"storm":
			_strike_in -= delta
			if _strike_in <= 0.0:
				_strike_in = RoomConditions.STORM_INTERVAL * _rooms.dice.randf_range(0.7, 1.3)
				_strike()


func on_death(enemy: EnemyBase) -> void:
	if _condition == &"volatile" and not enemy is BossBase and enemy.affix != &"volatile":
		_burst(enemy)


func _regrow() -> void:
	for e: EnemyBase in _rooms.brood.living():
		if e.health.current_health < e.health.max_health and Game.clock - e.health.last_damage > RoomConditions.REGROW_QUIET:
			e.health.heal(maxi(1, int(e.health.max_health * RoomConditions.REGROW_PER_SECOND * REGROW_EVERY)))


## marks a spot, then hits whatever is still standing on it.
func _strike() -> void:
	var dice: RandomNumberGenerator = _rooms.dice
	var at: Vector3 = _rooms.arena.shape.random_point(dice, 3.0)
	var living: Array[PlayerController] = Game.players().get_living_players()
	if not living.is_empty() and dice.randf() < 0.6:
		# near someone, not on them: stand still and it finds you
		var who: PlayerController = living[dice.randi() % living.size()]
		var off: float = dice.randf() * TAU
		at = _rooms.clamp_to_arena(who.global_position + Vector3(cos(off), 0, sin(off)) * dice.randf_range(0.0, 4.0), 1.0)
	at.y = 0.0
	var tint: Color = RoomConditions.color(&"storm")
	var difficulty: float = _rooms.active_room.difficulty
	_rooms.hazards.show_all(&"circle", at, Vector3.ZERO, RoomConditions.STORM_RADIUS, RoomConditions.STORM_WARNING, tint)
	_hit_later(at, RoomConditions.STORM_RADIUS, RoomConditions.STORM_WARNING,
		int(14.0 + difficulty * 4.0), int(60.0 * difficulty), func() -> void:
			_rooms.hazards.show_all(&"bolt", at, Vector3.ZERO, RoomConditions.STORM_RADIUS, 0.0, tint))


## a body bursts a moment after it drops.
func _burst(enemy: EnemyBase) -> void:
	var at: Vector3 = enemy.global_position
	at.y = 0.0
	var tint: Color = RoomConditions.color(&"volatile")
	_rooms.hazards.show_all(&"circle", at, Vector3.ZERO, RoomConditions.BURST_RADIUS, RoomConditions.BURST_DELAY, tint)
	_hit_later(at, RoomConditions.BURST_RADIUS, RoomConditions.BURST_DELAY,
		enemy.damage(0.9), int(35.0 * enemy.difficulty), func() -> void:
			_rooms.hazards.show_all(&"blast", at + Vector3(0, 0.6, 0), Vector3.ZERO, RoomConditions.BURST_RADIUS, 0.0, tint))


## after `delay`, hurts every player and every enemy within `radius` of `at`,
## unless the room has changed or the fight is over by then.
func _hit_later(at: Vector3, radius: float, delay: float, player_damage: int, enemy_damage: int, flash: Callable) -> void:
	var token: int = _rooms.room_token
	get_tree().create_timer(delay).timeout.connect(func() -> void:
		if _rooms.room_token != token or not _rooms.room_active:
			return
		flash.call()
		_rooms.hazards.sound_all(&"explosion_small", at, -4.0, 0.15)
		for p: PlayerController in Game.players().get_living_players():
			if Vector2(p.global_position.x - at.x, p.global_position.z - at.z).length() <= radius + 0.4 and p.global_position.y < 3.5:
				var info: DamageInfo = DamageInfo.make(player_damage, DamageInfo.KIND_HAZARD)
				info.position = at
				p.take_damage(player_damage, info)
		for e: EnemyBase in _rooms.brood.living():
			if not e is BossBase and e.global_position.distance_to(at) <= radius + e.body_radius:
				e.health.take_damage(enemy_damage, DamageInfo.make(enemy_damage, DamageInfo.KIND_HAZARD))
	)
