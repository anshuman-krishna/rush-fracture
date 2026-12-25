extends "res://tests/unit/test_case.gd"

# an online run, seen by its host. the test is the other player: it says who a
# message comes from, and nothing goes over a network.

const GUEST: int = 7

var _company: Company
var _before: MultiplayerAPI
var _net: NetworkManager
var _modes: GameModeManager
var _main: Node
var _run: RunManager
var _hud: Hud


class Company extends MultiplayerAPIExtension:
	var sender: int = 0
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

	func _rpc(_to: int, _object: Object, _method: StringName, _args: Array) -> Error:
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
	_modes = GameModeManager.new()
	_modes.name = "GameModeManager"
	_modes.run_mode = RunData.MODE_SPRINT
	_modes.custom_seed = 5
	tree().root.add_child(_modes)
	_main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	tree().root.add_child(_main)
	_run = _main.get_node("RunManager")
	_hud = _main.get_node("UI/Hud")


func after_each() -> void:
	_main.free()
	_modes.free()
	_net.free()
	tree().set_multiplayer(_before)


func _guest_says(what: String) -> void:
	_company.sender = GUEST
	_main.get_node("GameManager").call(what)
	_company.sender = 0


## the host takes what is on the screen, until nothing is.
func _choose_everything() -> void:
	var cards: UiModal = _main.get_node("UI/UpgradeSelection")
	var mutations: UiModal = _main.get_node("UI/MutationSelection")
	var altar: UiModal = _main.get_node("UI/Shop")
	for step: int in 10:
		if cards.is_open():
			cards.call("_on_choice", (cards.get("choices") as Array)[0])
		elif mutations.is_open():
			mutations.call("_on_skip")
		elif altar.is_open():
			altar.call("_close")
		else:
			return
	check(false, "ten panels in a row")


func test_the_last_to_choose_comes_along_to_the_next_room() -> void:
	await tree().process_frame
	check(not _run.is_active, "the run waits for whoever is loading")
	_guest_says("_rpc_client_ready")
	check(_run.is_active, "and begins once everybody is there")

	# every room has something to choose, and every other one a single way on
	var door: UiModal = _main.get_node("UI/PathChoice")
	var doors: int = 0
	for room: int in _run.data.total_rooms() - 1:
		_run.data.current_room().reward = RoomDefinitions.REWARD_UPGRADE
		var ways: Array = _run.data.floors[room + 1]
		if room % 2 == 0:
			ways.resize(1)
		_run.on_room_enemies_cleared()
		_guest_says("_rpc_rewards_done")
		_guest_says("_rpc_request_advance_room")
		eq(_run.data.current_room_index, room, "the host is still choosing")
		_choose_everything()
		if ways.size() > 1:
			doors += 1
			check(door.is_open(), "where there is a choice it is the host's")
			door.call("_choose", 0)
		eq(_run.data.current_room_index, room + 1, "on to the next room")
		eq(_hud.get("_prompt"), "", "with nothing left on the screen from the last one")
		check(not door.is_open(), "and no door")
	check(doors > 0, "there were doors to choose from")
	check(_run.is_active and _run.data.current_room().is_boss(), "the boss is still there to be fought")
