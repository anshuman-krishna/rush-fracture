class_name Reactions
extends Node

# what follows from a hit, a kill, a dash or a wound: upgrades, mutations and
# perks get their turn, the score counts it, and the player sees, hears and
# feels it.

const HIT_SOUND_GAP: float = 0.05
## the slam shoves nearby enemies back, upgrade or not
const SLAM_RADIUS: float = 4.0

var _player: PlayerController
var _modes: GameModeManager
var _hit_sound_in: float = 0.0

@onready var _run: RunManager = $"../RunManager"
@onready var _rooms: RoomController = $"../RoomController"
@onready var _combat: Combat = $"../Combat"
@onready var _upgrades: UpgradeManager = $"../UpgradeManager"
@onready var _mutations: MutationManager = $"../MutationManager"
@onready var _fractures: FractureManager = $"../FractureManager"
@onready var _combo: ComboTracker = $"../ComboTracker"
@onready var _difficulty: DifficultyTracker = $"../DifficultyTracker"
@onready var _perks: Perks = $"../Perks"
@onready var _feel: GameFeel = $"../GameFeel"
@onready var _vignette: DamageVignette = $"../UI/DamageVignette"
@onready var _announce: RoomAnnounce = $"../UI/RoomAnnounce"
@onready var _hud: Hud = $"../UI/Hud"


func _ready() -> void:
	_combat.enemy_hit.connect(_on_enemy_hit)
	_combat.enemy_killed.connect(_on_enemy_killed)
	_rooms.boss_spawned.connect(_on_boss_spawned)
	_rooms.boss_defeated.connect(_on_boss_defeated)
	_rooms.drops.collected.connect(_on_pickup_collected)
	_rooms.wave_started.connect(_on_wave_started)
	_fractures.fracture_started.connect(_on_fracture_started)
	_fractures.fracture_ended.connect(func(_type: int) -> void: _mutations.on_fracture_ended())
	_combo.combo_changed.connect(func(multiplier: int, _kills: int) -> void: _upgrades.on_combo_changed(multiplier))
	_combo.combo_reset.connect(_upgrades.on_combo_reset)


func bind(player: PlayerController, modes: GameModeManager) -> void:
	_player = player
	_modes = modes
	player.damaged.connect(_on_damaged)
	player.movement.dashed.connect(_on_dashed)
	player.movement.slammed.connect(_on_slammed)
	player.death_defied.connect(_on_death_defied)
	player.movement.jumped.connect(func() -> void: Game.sfx(&"jump", -14.0, 0.1))
	player.movement.landed.connect(func(speed: float) -> void:
		if speed > 8.0:
			Game.sfx(&"land", -12.0, 0.1))
	player.movement.slide_started.connect(func() -> void: Game.sfx(&"slide", -10.0, 0.08))


func _process(delta: float) -> void:
	_hit_sound_in = maxf(0.0, _hit_sound_in - delta)


# --- what the player does ---------------------------------------------------------

func _on_enemy_hit(enemy: Node3D, info: DamageInfo) -> void:
	_upgrades.on_enemy_hit(enemy, info)
	_mutations.on_enemy_hit(enemy, info)
	_modes.register_damage_dealt(Game.peer_id(), info.amount)
	_hud.show_hit(info.crit, info.weak)
	if _hit_sound_in <= 0.0 and info.kind != DamageInfo.KIND_DOT:
		_hit_sound_in = HIT_SOUND_GAP
		Game.sfx(&"enemy_hit_crit" if info.crit else &"enemy_hit", -5.0 if info.crit else -10.0, 0.15)
	if info.crit:
		_feel.hit_pause(0.03)


func _on_enemy_killed(enemy: Node3D, info: DamageInfo) -> void:
	_run.register_kill()
	if _run.data and enemy.get("is_elite") == true:
		_run.data.elites_killed += 1
	_upgrades.on_enemy_killed(enemy, info)
	_mutations.on_enemy_killed(enemy, info)
	_combo.register_kill()
	_modes.register_kill(Game.peer_id())
	_perks.on_kill(enemy)
	_feel.kill_freeze()
	_hud.show_kill()


func _on_dashed() -> void:
	_upgrades.on_player_dashed()
	Game.sfx(&"dash", -5.0, 0.1)
	_perks.on_dash()


func _on_slammed(at: Vector3, fall_speed: float) -> void:
	_upgrades.on_player_slammed(at, fall_speed)
	Vfx.ring(at, SLAM_RADIUS, _hud.accent, 0.3, 0.5, 0.25)
	Game.sfx(&"thud", -4.0, 0.08)
	Game.shake(clampf(fall_speed * 0.12, 2.0, 7.0))
	InputSetup.rumble(0.2, clampf(fall_speed * 0.04, 0.3, 0.8), 0.16)
	for e: Node3D in Combat.enemies_in_radius(get_tree(), at, SLAM_RADIUS):
		if e.has_method("apply_knockback"):
			e.apply_knockback(e.global_position - at, 7.0)


func _on_pickup_collected(kind: StringName, value: int) -> void:
	if not is_instance_valid(_player):
		return
	if kind == Pickup.KIND_ESSENCE:
		_run.add_essence(maxi(1, int(round(value * _player.stats.value(&"essence_gain")))))
		Game.sfx(&"pickup", -12.0, 0.2)
	elif kind == Pickup.KIND_HEALTH:
		_player.heal(maxi(1, int(round(value * _player.stats.value(&"orb_heal")))))
		Game.sfx(&"heal", -8.0, 0.1)


# --- what is done to the player ---------------------------------------------------

func _on_damaged(amount: int, info: DamageInfo) -> void:
	if amount <= 0:
		return
	if _run.data:
		_run.data.damage_taken += amount
	_upgrades.on_player_damaged(amount, info)
	_difficulty.on_player_damaged(amount)
	_mutations.on_player_damaged(amount, info)
	Game.sfx(&"player_damage", -2.0, 0.1)
	_vignette.flash(clampf(float(amount) / 25.0, 0.5, 2.0))
	Game.shake(clampf(amount * 0.3, 1.5, 8.0))
	InputSetup.rumble(0.35, clampf(float(amount) / 30.0, 0.25, 0.9), 0.2)
	if info and is_instance_valid(info.source) and info.source is Node3D and info.source != _player:
		_hud.show_damage_from((info.source as Node3D).global_position)
	elif info and info.position != Vector3.ZERO:
		_hud.show_damage_from(info.position)


func _on_death_defied() -> void:
	var color: Color = Color(1.0, 0.9, 0.4)
	_announce.show_text("second wind", color)
	Game.sfx(&"upgrade_pick", 0.0)
	_feel.request(&"defied", 0.3, 0.5, GameFeel.PRIORITY_DEATH, 0.15)
	Vfx.ring(_player.global_position, 8.0, color, 0.5)


# --- what the room does -----------------------------------------------------------

func _on_wave_started(index: int, total: int) -> void:
	if total > 1 and index > 1:
		_announce.show_text(tr("wave %d of %d") % [index, total], Color(1.0, 0.5, 0.2))


func _on_boss_spawned(boss: BossBase) -> void:
	_hud.set_boss(boss)
	boss.phase_changed.connect(func(_phase: int) -> void:
		_feel.boss_phase_slowmo()
		Game.shake(8.0))


func _on_boss_defeated() -> void:
	_announce.show_boss_defeated()
	_feel.boss_death_slowmo()


func _on_fracture_started(type: int) -> void:
	_announce.show_fracture(FractureDefinitions.get_event_name(type), FractureDefinitions.get_description(type))
	Game.sfx(&"fracture", -2.0)
	_mutations.on_fracture_started()
