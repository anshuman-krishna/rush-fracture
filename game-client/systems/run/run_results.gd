class_name RunResults
extends Node

# what a run comes to. it is settled once, at the end: shards, achievements and
# records go into the profile, and the summary gets the numbers to show.

## the only two things an achievement asks for that the run's data does not say
var _bosses_killed: Array[StringName] = []
var _flawless_boss: bool = false
var _room_flawless: bool = true

@onready var _run: RunManager = $"../RunManager"
@onready var _combo: ComboTracker = $"../ComboTracker"
@onready var _combat: Combat = $"../Combat"


func _ready() -> void:
	_run.run_started.connect(func(_data: RunData) -> void:
		_bosses_killed.clear()
		_flawless_boss = false)
	_run.room_entered.connect(func(_room: RunData.RoomData) -> void: _room_flawless = true)
	_run.room_cleared.connect(func(room: RunData.RoomData) -> void:
		if room.is_boss() and _room_flawless:
			_flawless_boss = true)
	var rooms: RoomController = $"../RoomController"
	rooms.enemy_killed.connect(func(enemy: Node3D, _info: DamageInfo) -> void:
		if enemy is BossBase:
			_bosses_killed.append((enemy as BossBase).boss_id))


func bind(player: PlayerController) -> void:
	player.damaged.connect(func(amount: int, _info: DamageInfo) -> void:
		if amount > 0:
			_room_flawless = false)


func settle(profile: PlayerProfile, won_duel: bool) -> Dictionary:
	var data: RunData = _run.data
	var combo: int = _combo.best_combo
	var out: Dictionary = {
		"prev_best_kills": profile.best_kills_single_run,
		"prev_best_combo": profile.best_combo,
		"best_combo": combo,
		"damage_dealt": _combat.total_damage,
		"crits": _combat.crit_hits,
		"weak_hits": _combat.weak_hits,
		"mode_name": GameModeManager.run_mode_name(data.mode) + _round_name(data),
	}
	var was_unlocked: int = profile.ascension_unlocked
	profile.update_from_run(data, combo, won_duel)

	var shards: Dictionary = MetaProgression.calculate_shards(data, combo, won_duel)
	var earned: int = int(shards.total * MetaProgression.get_shard_multiplier(profile) * Difficulty.value(data.difficulty, "shards"))
	profile.fracture_shards += earned
	data.metadata["shards_earned"] = earned
	out["shards_earned"] = earned
	out["shard_breakdown"] = shards
	out["achievements"] = MetaProgression.check_achievements(profile, data, combo,
		{"bosses_killed": _bosses_killed, "flawless_boss": _flawless_boss})
	out["ascension_unlocked"] = profile.ascension_unlocked if profile.ascension_unlocked > was_unlocked else -1
	profile.save()
	return out


## a boss rush says how many times round it went.
static func _round_name(data: RunData) -> String:
	var level: int = int(data.metadata.get("rush_level", 1))
	if data.mode != RunData.MODE_BOSS_RUSH or level <= 1:
		return ""
	return "  ·  %s" % Words.of(RoomGenerator.RUSH_LEVEL_NAMES[clampi(level, 1, RoomGenerator.RUSH_LEVELS) - 1])
