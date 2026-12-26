extends "res://tests/unit/run_case.gd"

# what a cleared room pays, and what the altar and the bargain ask for.


func _room(type: RoomDefinitions.RoomType) -> RunData.RoomData:
	var room: RunData.RoomData = RunData.RoomData.new()
	room.type = type
	room.reward = RoomDefinitions.INFO[type].reward
	return room


func test_what_a_room_owes() -> void:
	eq(Rewards.owed_for(_room(RoomDefinitions.RoomType.COMBAT)), [&"upgrade"] as Array[StringName], "a fight")
	eq(Rewards.owed_for(_room(RoomDefinitions.RoomType.BOSS)), [&"boss_heal", &"rare", &"mutation"] as Array[StringName], "a boss")
	var twice: RunData.RoomData = _room(RoomDefinitions.RoomType.COMBAT)
	twice.metadata["double_reward"] = true
	eq(Rewards.owed_for(twice).size(), 2, "a double reward")
	var armory: RunData.RoomData = _room(RoomDefinitions.RoomType.SHOP)
	armory.metadata["draft"] = 5
	eq(Rewards.owed_for(armory), [&"upgrade", &"upgrade", &"upgrade", &"rare", &"rare"] as Array[StringName], "the armory ends with its best")


func test_one_panel_after_the_other() -> void:
	await start()
	var done: Array = []
	game.rewards.all_taken.connect(func() -> void: done.append(true))
	var before: int = run.data.chosen_upgrades.size()
	game.rewards.pay_for(_room(RoomDefinitions.RoomType.BOSS))
	eq(game.rewards.offer, Rewards.Offer.UPGRADE, "the rare upgrade")
	var cards: UpgradeSelectionUI = game.get_node("../UI/UpgradeSelection")
	for u: Dictionary in cards.choices:
		ne(u.rarity, UpgradeDefinitions.RARITY_COMMON, "%s is not a common one" % u.id)
	cards.upgrade_selected.emit(cards.choices[0])
	eq(run.data.chosen_upgrades.size(), before + 1, "is taken")
	eq(game.rewards.offer, Rewards.Offer.MUTATION, "the mutation is next")
	cards.upgrade_selected.emit(cards.choices[0])
	eq(run.data.chosen_upgrades.size(), before + 1, "a second click on the old panel takes nothing")
	check(done.is_empty(), "something is still owed")
	choose_everything()
	eq(done.size(), 1, "and now nothing is")


func test_three_fresh_hands_a_run() -> void:
	await start()
	game.rewards.pay_for(_room(RoomDefinitions.RoomType.COMBAT))
	var cards: UpgradeSelectionUI = game.get_node("../UI/UpgradeSelection")
	for i: int in Rewards.REROLLS_PER_RUN:
		var shown: Array = cards.choices.map(func(u: Dictionary) -> StringName: return u.id)
		cards.reroll_requested.emit()
		for u: Dictionary in cards.choices:
			check(not u.id in shown, "%s was not on the table before" % u.id)
	var last: Array = cards.choices
	cards.reroll_requested.emit()
	eq(cards.choices, last, "the fourth deals nothing")


func test_the_altar_sells_what_can_be_paid() -> void:
	await start()
	var altar: Altar = game.rewards.altar
	altar.stock()
	var kinds: Array = altar.items.map(func(i: Dictionary) -> String: return i.kind)
	eq(kinds.count("upgrade"), 3, "three upgrades")
	for i: int in altar.items.size():
		check(not altar.buy(i), "nothing is free")
	run.add_essence(500)
	var mend: int = kinds.find("mend") if kinds.has("mend") else kinds.find("heal")
	check(altar.buy(mend), "mend is bought")
	eq(run.data.essence, 500 - int(altar.items[mend].cost), "and paid")
	check(not altar.buy(mend), "once")
	var graft: int = kinds.find("graft")
	var was: int = game.player.max_health
	check(altar.buy(graft) and altar.buy(graft), "a graft can be had again")
	eq(game.player.max_health, was + 2 * Altar.GRAFT_HEALTH, "for more health")
	eq(int(altar.items[graft].cost), 40 + 2 * Altar.GRAFT_STEP, "and more essence each time")


func test_a_pact_is_paid_in_full() -> void:
	await start()
	var altar: Altar = game.rewards.altar
	altar.offer_pacts()
	var kinds: Array = altar.items.map(func(i: Dictionary) -> String: return i.kind)
	eq(kinds, ["blood", "hollow", "tithe"], "all three are on offer")
	eq(altar.take_pact(2), &"", "no essence, no tithe")
	var most: int = game.player.max_health
	eq(altar.take_pact(0), &"rare", "blood buys a rare upgrade")
	eq(game.player.max_health, most - Altar.PACT_BLOOD_HEALTH, "for good")
	var health: int = game.player.health
	eq(altar.take_pact(1), &"mutation", "the hollow offer buys a mutation")
	eq(game.player.health, health - int(altar.items[1].health), "for the health it named")
