extends "res://tests/unit/test_case.gd"

# Game.clock is what "left alone for two seconds" is measured with. it has to
# follow the fight: not at all while paused, slowly in slow motion.

const FRAMES: int = 12

var _clock: GameClock
var _feel: GameFeel


func before_each() -> void:
	_clock = GameClock.new()
	_feel = GameFeel.new()
	tree().root.add_child(_feel)
	tree().root.add_child(_clock)


func after_each() -> void:
	tree().paused = false
	_clock.free()
	_feel.free()
	Game.clock = 0.0


## what the clock makes of a stretch of frames, as a share of real time
func _pace() -> float:
	await tree().process_frame # for the time scale to be applied
	await tree().physics_frame
	var before: float = Game.clock
	for i: int in FRAMES:
		await tree().physics_frame
	return (Game.clock - before) * Engine.physics_ticks_per_second / FRAMES


func test_it_keeps_time() -> void:
	near(await _pace(), 1.0, "a second is a second")


func test_a_pause_stops_it() -> void:
	tree().paused = true
	near(await _pace(), 0.0, "nothing goes by while paused")
	tree().paused = false
	near(await _pace(), 1.0, "and it goes on afterwards")


func test_hit_stop_slows_it() -> void:
	_feel.hit_pause(5.0)
	near(await _pace(), 0.05, "a frozen hit is a twentieth of the time")
	_feel.reset()
	near(await _pace(), 1.0, "back to normal")


func test_slow_motion_slows_it() -> void:
	_feel.boss_phase_slowmo(5.0)
	near(await _pace(), 0.15, "a boss changing phase")
	_feel.reset()
	_feel.boss_death_slowmo()
	near(await _pace(), 0.1, "a boss dying")


func test_an_elite_does_not_heal_through_a_pause() -> void:
	var enemy: EnemyBase = EnemyTypes.create(&"chaser", 1.0, &"regenerating")
	var hc: HealthComponent = enemy.get_node("HealthComponent")
	enemy.health = hc
	hc.set_max(100)
	hc.take_damage(40)
	Game.clock += EnemyBase.REGEN_QUIET - 0.1
	tree().paused = true
	for i: int in FRAMES:
		await tree().physics_frame
	enemy._tick_affix(1.0)
	eq(hc.current_health, 60, "a pause just before it would heal does not let it")
	tree().paused = false
	for i: int in FRAMES:
		await tree().physics_frame
	enemy._tick_affix(1.0)
	eq(hc.current_health, 66, "a moment of play does")
	enemy.free()
