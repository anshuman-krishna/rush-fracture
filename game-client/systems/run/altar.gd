class_name Altar
extends RefCounted

# what a player can buy between fights. the tithe altar sells healing, grafts
# and upgrades for essence, for as long as the essence lasts. the bargain asks
# more, takes one pact, and pays with a better reward than a room would.

const PRICES: Dictionary = {
	UpgradeDefinitions.RARITY_COMMON: 35,
	UpgradeDefinitions.RARITY_RARE: 55,
	UpgradeDefinitions.RARITY_EPIC: 85,
	UpgradeDefinitions.RARITY_CURSED: 30,
}
const MEND_RATIO: float = 0.35
const GRAFT_HEALTH: int = 15
## how much dearer the next one gets
const GRAFT_STEP: int = 20
const REROLL_STEP: int = 10

const PACT_BLOOD_HEALTH: int = 15
const PACT_HOLLOW_RATIO: float = 0.3
const PACT_TITHE_ESSENCE: int = 45

var items: Array[Dictionary] = []

var _player: PlayerController
var _run: RunManager
var _upgrades: UpgradeManager
var _mutations: MutationManager


func _init(player: PlayerController, run: RunManager, upgrades: UpgradeManager, mutations: MutationManager) -> void:
	_player = player
	_run = run
	_upgrades = upgrades
	_mutations = mutations


func stock() -> void:
	items = [
		{"kind": "heal", "name": "mend", "description": "restore 35% of your health", "cost": 25, "sold": false},
		{"kind": "graft", "name": "graft", "description": "+15 max health for this run", "cost": 40, "sold": false},
	]
	for u: Dictionary in _upgrades.deal(false):
		items.append(_for_sale(u))
	items.append({"kind": "reroll", "name": "reroll", "description": "replace the upgrades on offer", "cost": 15, "sold": false})


## false if it is sold or too dear.
func buy(index: int) -> bool:
	var item: Dictionary = items[index]
	if item.sold or _run.data.essence < int(item.cost):
		return false
	_run.add_essence(-int(item.cost))
	match item.kind:
		"heal":
			_player.heal(int(_player.max_health * MEND_RATIO))
			item.sold = true
		"graft":
			_player.stats.stack_add(&"max_health", &"shop:graft", float(GRAFT_HEALTH))
			_player.heal(GRAFT_HEALTH)
			item.cost += GRAFT_STEP
		"upgrade":
			_upgrades.apply(item.upgrade)
			_run.apply_upgrade(item.upgrade)
			item.sold = true
		"reroll":
			_restock_upgrades()
			item.cost += REROLL_STEP
	return true


func _restock_upgrades() -> void:
	var fresh: Array[Dictionary] = _upgrades.deal(false)
	for i: int in items.size():
		if items[i].kind == "upgrade" and not fresh.is_empty():
			items[i] = _for_sale(fresh.pop_front())


func _for_sale(upgrade: Dictionary) -> Dictionary:
	return {
		"kind": "upgrade", "name": upgrade.name, "description": upgrade.description, "upgrade": upgrade,
		"cost": PRICES[upgrade.rarity], "sold": false,
	}


## the pacts this player can be offered right now. each names its price, and
## one whose reward has nothing left to offer is not shown at all.
func offer_pacts() -> void:
	items = []
	var rares: bool = not _upgrades.deal(true).is_empty()
	var mutations: bool = not _mutations.deal().is_empty()
	if rares:
		items.append({"kind": "blood", "name": "blood price", "cost": 0,
			"description": tr("lose %d max health for the rest of the run. choose a rare upgrade.") % PACT_BLOOD_HEALTH,
			"price_text": tr("%d max hp") % PACT_BLOOD_HEALTH, "can_afford": _player.max_health > PACT_BLOOD_HEALTH + 25, "sold": false})
	if mutations:
		var cost: int = maxi(1, int(_player.health * PACT_HOLLOW_RATIO))
		items.append({"kind": "hollow", "name": "hollow offer", "cost": 0,
			"description": tr("give up %d%% of the health you have now. take a mutation.") % int(PACT_HOLLOW_RATIO * 100.0),
			"price_text": tr("%d hp") % cost, "can_afford": _player.health > 20, "sold": false, "health": cost})
	if rares:
		items.append({"kind": "tithe", "name": "tithe of essence", "cost": PACT_TITHE_ESSENCE,
			"description": "pay essence instead of flesh. choose a rare upgrade.",
			"can_afford": _run.data.essence >= PACT_TITHE_ESSENCE, "sold": false})


## pays the price of a pact. returns the reward it is worth (see Rewards), or
## nothing if this player cannot pay.
func take_pact(index: int) -> StringName:
	var pact: Dictionary = items[index]
	if not pact.can_afford:
		return &""
	match pact.kind:
		"blood":
			_player.stats.stack_add(&"max_health", &"pact:blood", -float(PACT_BLOOD_HEALTH))
			return &"rare"
		"hollow":
			_player.pay_health(int(pact.health))
			return &"mutation"
		"tithe":
			_run.add_essence(-int(pact.cost))
			return &"rare"
	return &""
