class_name Rewards
extends Node

# pays this player for a cleared room: one reward after the other, each with
# its own panel, until there is nothing left to take. what the others pick is
# their own business, so none of this goes over the network.

signal all_taken

enum Offer { NONE, UPGRADE, MUTATION, ALTAR, BARGAIN }

const HEAL_ROOM_RATIO: float = 0.4
const BOSS_HEAL_RATIO: float = 0.3
## fresh hands of upgrade cards a player may ask for in one run
const REROLLS_PER_RUN: int = 3
const PACT_COLOR: Color = Color(0.85, 0.45, 1.0)

## the one waiting for an answer
var offer: Offer = Offer.NONE
var altar: Altar

var _player: PlayerController
var _queue: Array[StringName] = []
## the kind of upgrade on offer, so a reroll deals the same kind
var _kind: StringName = &""
var _rerolls: int = 0

@onready var _run: RunManager = $"../RunManager"
@onready var _rooms: RoomController = $"../RoomController"
@onready var _upgrades: UpgradeManager = $"../UpgradeManager"
@onready var _mutations: MutationManager = $"../MutationManager"
@onready var _announce: RoomAnnounce = $"../UI/RoomAnnounce"
@onready var _upgrade_ui: UpgradeSelectionUI = $"../UI/UpgradeSelection"
@onready var _mutation_ui: MutationSelectionUI = $"../UI/MutationSelection"
@onready var _altar_ui: ShopUI = $"../UI/Shop"


func _ready() -> void:
	_run.run_started.connect(func(_data: RunData) -> void: _rerolls = REROLLS_PER_RUN)
	_upgrade_ui.upgrade_selected.connect(_on_upgrade_selected)
	_upgrade_ui.reroll_requested.connect(_on_reroll)
	_mutation_ui.mutation_selected.connect(_on_mutation_selected)
	_mutation_ui.mutation_skipped.connect(_on_mutation_skipped)
	_altar_ui.buy_requested.connect(_on_buy)
	_altar_ui.closed.connect(_on_altar_closed)


func bind(player: PlayerController) -> void:
	_player = player
	altar = Altar.new(player, _run, _upgrades, _mutations)


func pay_for(room: RunData.RoomData) -> void:
	_queue = owed_for(room)
	_next()


## forgets whatever is still owed and closes the panels.
func drop() -> void:
	offer = Offer.NONE
	_queue.clear()
	_upgrade_ui.hide_panel()
	_mutation_ui.hide_panel()
	_altar_ui.hide_panel()


static func owed_for(room: RunData.RoomData) -> Array[StringName]:
	var q: Array[StringName] = []
	# draft mode's armory: the whole build, one pick after another
	var draft: int = int(room.metadata.get("draft", 0))
	if draft > 0:
		for i: int in draft:
			q.append(&"rare" if i >= draft - 2 else &"upgrade")
		return q
	match room.reward:
		RoomDefinitions.REWARD_UPGRADE:
			q = [&"upgrade"]
		RoomDefinitions.REWARD_RARE:
			q = [&"rare"]
		RoomDefinitions.REWARD_MUTATION:
			q = [&"upgrade", &"mutation"]
		RoomDefinitions.REWARD_HEAL:
			q = [&"heal"]
		RoomDefinitions.REWARD_ESSENCE:
			q = [&"essence"]
		RoomDefinitions.REWARD_SHOP:
			q = [&"altar"]
		RoomDefinitions.REWARD_EVENT:
			q = [&"bargain"]
		RoomDefinitions.REWARD_BOSS:
			q = [&"boss_heal", &"rare", &"mutation"]
	if room.metadata.get("double_reward", false) and not q.is_empty():
		q.append(q[0])
	return q


func _next() -> void:
	offer = Offer.NONE
	while _run.is_active:
		if _queue.is_empty():
			all_taken.emit()
			return
		_pay(_queue.pop_front())
		if offer != Offer.NONE:
			return


## pays one reward. one that has to be chosen opens its panel, and is done
## when that is answered.
func _pay(kind: StringName) -> void:
	match kind:
		&"upgrade", &"rare":
			var cards: Array[Dictionary] = _upgrades.deal(kind == &"rare")
			if not cards.is_empty():
				offer = Offer.UPGRADE
				_kind = kind
				_show_cards(cards)
		&"mutation":
			var options: Array[Dictionary] = _mutations.deal()
			if not options.is_empty():
				offer = Offer.MUTATION
				_mutation_ui.show_choices(options)
		&"heal":
			var healed: int = _player.heal(int(_player.max_health * HEAL_ROOM_RATIO))
			_announce.show_text(tr("restored %d health") % healed, Color(0.4, 1.0, 0.5))
			Game.sfx(&"heal", -4.0)
		&"boss_heal":
			_player.heal(int(_player.max_health * BOSS_HEAL_RATIO))
		&"essence":
			_drop_essence()
		&"altar":
			altar.stock()
			offer = Offer.ALTAR
			_altar_ui.show_shop(altar.items, _run.data.essence)
		&"bargain":
			altar.offer_pacts()
			if altar.items.is_empty():
				_announce.show_text("nothing here wants to deal", PACT_COLOR)
				return
			offer = Offer.BARGAIN
			_altar_ui.show_shop(altar.items, _run.data.essence, true)


func _drop_essence() -> void:
	var room: RunData.RoomData = _run.data.current_room()
	var amount: int = 18 + (room.act if room else 0) * 8 + randi() % 10
	var at: Vector3 = _player.global_position + Vector3(0, 1.0, 0) - _player.global_transform.basis.z * 3.0
	for i: int in 6:
		_rooms.drops.drop(Pickup.KIND_ESSENCE, maxi(1, amount / 6), at)
	_announce.show_text("essence cache", Color(0.62, 1.0, 0.36))


func _show_cards(cards: Array[Dictionary]) -> void:
	_upgrade_ui.show_choices(cards, "rare upgrade" if _kind == &"rare" else "choose an upgrade", _upgrades.owned, _rerolls)


func _on_upgrade_selected(upgrade: Dictionary) -> void:
	if offer != Offer.UPGRADE:
		return
	_upgrades.apply(upgrade)
	_run.apply_upgrade(upgrade)
	Game.sfx(&"upgrade_pick", -3.0)
	_next()


func _on_reroll() -> void:
	if offer != Offer.UPGRADE or _rerolls <= 0:
		return
	var shown: Array = _upgrade_ui.choices.map(func(u: Dictionary) -> StringName: return u.id)
	var fresh: Array[Dictionary] = _upgrades.deal(_kind == &"rare", shown)
	if fresh.is_empty():
		Game.sfx(&"ui_deny", -8.0)
		return
	_rerolls -= 1
	Game.sfx(&"ui_select", -6.0)
	_show_cards(fresh)


func _on_mutation_selected(mutation: Dictionary) -> void:
	if offer != Offer.MUTATION:
		return
	_mutations.apply(mutation)
	_run.data.chosen_mutations.append(mutation)
	Game.sfx(&"mutation_pick", -3.0)
	_next()


func _on_mutation_skipped() -> void:
	if offer == Offer.MUTATION:
		_next()


func _on_buy(index: int) -> void:
	if index < 0 or index >= altar.items.size():
		return
	if offer == Offer.BARGAIN:
		_take_pact(index)
	elif offer == Offer.ALTAR:
		if altar.buy(index):
			Game.sfx(&"upgrade_pick", -5.0)
			_altar_ui.show_shop(altar.items, _run.data.essence)
		else:
			Game.sfx(&"ui_deny", -8.0)


func _take_pact(index: int) -> void:
	var worth: StringName = altar.take_pact(index)
	if worth == &"":
		Game.sfx(&"ui_deny", -8.0)
		return
	_queue.push_front(worth)
	Game.sfx(&"upgrade_pick", -5.0)
	_announce.show_text(tr("the pact is made: %s") % tr(altar.items[index].name), PACT_COLOR)
	# one pact per bargain: the screen closes and the reward follows
	_altar_ui.hide_panel()
	_next()


func _on_altar_closed() -> void:
	if offer == Offer.ALTAR or offer == Offer.BARGAIN:
		_next()
