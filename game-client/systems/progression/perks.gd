class_name Perks
extends Node

# what the lasting upgrades and unlocks from the menu do during a run.

const LAST_STAND_BELOW: float = 0.2
const HEAD_START_SECONDS: float = 30.0
const MOMENTUM_SECONDS: float = 3.0
const SCAVENGER_HEAL: int = 10

## flags on the weapon itself: unlock id -> [weapon, flag]
const WEAPON_VARIANTS: Dictionary = {
	"rapid_beam": [&"beam_emitter", &"rapid"],
	"charged_beam": [&"beam_emitter", &"capacity"],
	"wide_scatter": [&"scatter_cannon", &"wide"],
	"incendiary_scatter": [&"scatter_cannon", &"incendiary"],
	"marksman_rifle": [&"pulse_rifle", &"marksman"],
	"ricochet_rifle": [&"pulse_rifle", &"ricochet"],
}

var _profile: PlayerProfile
var _player: PlayerController
var _weapons: WeaponManager
var _head_start: float = 0.0
var _scavenged: bool = false
var _momentum_used: bool = false

@onready var _run: RunManager = $"../RunManager"
@onready var _combo: ComboTracker = $"../ComboTracker"
@onready var _announce: RoomAnnounce = $"../UI/RoomAnnounce"


func _ready() -> void:
	_run.room_entered.connect(func(_room: RunData.RoomData) -> void:
		_scavenged = false
		_momentum_used = false)


func bind(player: PlayerController, weapons: WeaponManager) -> void:
	_player = player
	_weapons = weapons


## call it once the last run's modifiers and weapon flags are gone.
func begin_run(profile: PlayerProfile) -> void:
	_profile = profile
	var stats: StatBlock = _player.stats
	MetaProgression.apply_to_stats(profile, stats)

	_combo.combo_window = ComboTracker.COMBO_WINDOW + (1.0 if profile.has_unlock("adrenaline_junkie") else 0.0)
	_head_start = 0.0
	if profile.has_unlock("head_start"):
		stats.set_mul(&"move_speed", &"perk:head_start", 1.15)
		_head_start = HEAD_START_SECONDS
	if profile.has_unlock("glass_cannon"):
		stats.set_mul(&"damage", &"perk:sharpened", 1.2)
		stats.set_add(&"max_health", &"perk:sharpened", -20.0)
	if profile.has_unlock("shard_hunger"):
		stats.set_add(&"max_health", &"perk:shard_hunger", -10.0)
	for unlock: String in WEAPON_VARIANTS:
		if profile.has_unlock(unlock):
			_weapons.set_weapon_flag(WEAPON_VARIANTS[unlock][0], WEAPON_VARIANTS[unlock][1], true)


func _process(delta: float) -> void:
	if not _run.is_active or not is_instance_valid(_player):
		return
	if _head_start > 0.0:
		_head_start -= delta
		if _head_start <= 0.0:
			_player.stats.set_mul(&"move_speed", &"perk:head_start", 1.0)
	if _profile.has_unlock("last_stand"):
		var low: bool = float(_player.health) / float(_player.max_health) <= LAST_STAND_BELOW and not _player.is_dead
		_player.stats.set_mul(&"damage", &"perk:last_stand", 1.4 if low else 1.0)
		_player.stats.set_mul(&"move_speed", &"perk:last_stand", 1.2 if low else 1.0)


func on_kill(enemy: Node3D) -> void:
	var heal: int = MetaProgression.get_kill_heal_bonus(_profile)
	if heal > 0:
		_player.heal(heal)
	if not _scavenged and _profile.has_unlock("scavenger"):
		_scavenged = true
		_player.heal(SCAVENGER_HEAL)
	if _profile.has_unlock("kill_pulse") and is_instance_valid(enemy):
		Vfx.ring(enemy.global_position, 3.5, Skins.accent(_profile.skin), 0.35, 0.4, 0.2)


func on_dash() -> void:
	var color: Color = Skins.accent(_profile.skin)
	if not _momentum_used and _profile.has_unlock("momentum_start"):
		_momentum_used = true
		_player.grant_invulnerability(MOMENTUM_SECONDS)
		_announce.show_text("untouchable", color)
	if _profile.has_unlock("trail_fracture"):
		var from: Vector3 = _player.global_position
		get_tree().create_timer(0.16).timeout.connect(func() -> void:
			if is_instance_valid(_player):
				Vfx.tracer(from, _player.global_position, color, 0.45, 0.12, 0.02)
		)
