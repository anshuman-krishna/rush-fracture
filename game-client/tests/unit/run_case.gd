extends "res://tests/unit/test_case.gd"

# a test that needs the whole run scene, alone or as the host of an online
# game. online the test is the other player: it says who a message comes
# from, and nothing goes over a network.

const GUEST: int = 7

var online: bool = false
var mode: StringName = RunData.MODE_SPRINT
var game: GameManager
var run: RunManager

var _company: Company
var _before: MultiplayerAPI
var _net: NetworkManager
var _modes: GameModeManager


class Company extends MultiplayerAPIExtension:
	var sender: int = 0
	## what this game told the other player: [method, arguments]
	var told: Array[Array] = []
	var _peer: MultiplayerPeer = RelayPeer.new()

	func _poll() -> Error:
		return OK

	func _set_multiplayer_peer(peer: MultiplayerPeer) -> void:
		_peer = peer

	func _get_multiplayer_peer() -> MultiplayerPeer:
		return _peer

	func _get_unique_id() -> int:
		return 1

	func _get_peer_ids() -> PackedInt32Array:
		return PackedInt32Array([GUEST])

	func _rpc(_to: int, _object: Object, method: StringName, args: Array) -> Error:
		told.append([method, args])
		return OK

	func _get_remote_sender_id() -> int:
		return sender

	func _object_configuration_add(_object: Object, _configuration: Variant) -> Error:
		return OK

	func _object_configuration_remove(_object: Object, _configuration: Variant) -> Error:
		return OK


func before_each() -> void:
	var settings: GameSettings = GameSettings.new()
	settings.has_seen_onboarding = true
	settings.save()
	if online:
		_go_online()
	_modes = GameModeManager.new()
	_modes.name = "GameModeManager"
	_modes.run_mode = mode
	_modes.custom_seed = 5
	tree().root.add_child(_modes)
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	tree().root.add_child(main)
	game = main.get_node("GameManager")
	run = game.run_manager


func after_each() -> void:
	game.get_parent().free()
	_modes.free()
	if online:
		_net.free()
		tree().set_multiplayer(_before)


func _go_online() -> void:
	_before = tree().get_multiplayer()
	_company = Company.new()
	tree().set_multiplayer(_company)
	_net = NetworkManager.new()
	_net.name = "NetworkManager"
	tree().root.add_child(_net)
	_net.set_process(false)
	_net.state = NetworkManager.State.HOSTING
	_net.local_peer_id = 1
	_net.connected_peers = [1, GUEST]


## a message from the other player: a method of Party, as it arrives here.
func guest_says(what: StringName, args: Array = []) -> void:
	_company.sender = GUEST
	game.party.callv(what, args)
	_company.sender = 0


## the last messages to the other player: [method, arguments]
func told(how_many: int) -> Array[Array]:
	return _company.told.slice(-how_many)


func guest_leaves() -> void:
	_net.connected_peers.erase(GUEST)
	_net.player_disconnected.emit(GUEST)


func start() -> void:
	await tree().process_frame
	if online:
		guest_says(&"_rpc_loaded")
	check(run.is_active, "the run began")


## takes whatever is on the screen, until nothing is.
func choose_everything() -> void:
	var ui: Node = game.get_node("../UI")
	for step: int in 10:
		match game.rewards.offer:
			Rewards.Offer.NONE:
				return
			Rewards.Offer.UPGRADE:
				var cards: UpgradeSelectionUI = ui.get_node("UpgradeSelection")
				cards.call("_on_choice", cards.choices[0])
			Rewards.Offer.MUTATION:
				ui.get_node("MutationSelection").call("_on_skip")
			_:
				ui.get_node("Shop").call("_close")
	check(false, "ten panels in a row")


func prompt() -> String:
	return game.hud.get("_prompt")
