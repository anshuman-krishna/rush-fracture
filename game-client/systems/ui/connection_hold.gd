class_name ConnectionHold
extends UiModal

# what a broken connection looks like in a run. while ours is down, or the
# host's, or in a duel anybody's, the game stands still, says who everyone is
# waiting for, and counts down until the server gives the place away. when it
# is only another player's, the others play on.

signal leave_requested

## not while the summary is up: there is nothing left to hold
var enabled: bool = true

var _network: NetworkManager
var _in_duel: Callable
var _who: Label
var _countdown: Label
var _away_before: Array = []
## how long this has been on the screen
var _held_for: float = 0.0


func _init(network: NetworkManager, in_duel: Callable) -> void:
	_network = network
	_in_duel = in_duel


func _ready() -> void:
	panel_width = 620.0
	super._ready()
	process_mode = Node.PROCESS_MODE_ALWAYS
	_who = _note("", UiKit.TEXT, 20)
	_countdown = _title("", UiKit.WARN, 44)
	# asks twice, and has no focus: whoever is jumping right now would press it
	var leave: Button = UiKit.button("leave the game", 17, Vector2(300, 44))
	leave.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	UiKit.ask_twice(leave, leave_requested.emit)
	_content.add_child(leave)
	_network.line_changed.connect(_on_line_changed)
	_network.player_disconnected.connect(_on_player_left)


## nor does it take the focus from somebody who is still running.
func _input(event: InputEvent) -> void:
	if _held_for > 1.5:
		super(event)


func _on_line_changed() -> void:
	for id: int in _network.away:
		if not _away_before.has(id):
			_toast(tr("%s lost the connection. their place is kept for a while") % _network.name_of(id))
	for id: int in _away_before:
		if not _network.away.has(id) and _network.connected_peers.has(id):
			_toast(tr("%s is back") % _network.name_of(id))
	_away_before = _network.away.keys()


func _on_player_left(id: int) -> void:
	_away_before.erase(id)
	_toast(tr("%s is gone") % _network.name_of(id))


func _process(delta: float) -> void:
	var missing: int = _who_is_missing()
	if missing == 0:
		if _active:
			get_tree().paused = false
			hide_panel()
		return
	if not _active:
		_held_for = 0.0
		_open()
	_held_for += delta
	get_tree().paused = true
	_who.text = "your connection broke. trying to get back in" if missing == _network.local_peer_id \
			else tr("waiting for %s, whose connection broke") % _network.name_of(missing)
	_countdown.text = "%d" % _network.seconds_left(missing)


func _who_is_missing() -> int:
	if not enabled or not _network.is_online():
		return 0
	if _network.is_line_down():
		return _network.local_peer_id
	if _network.away.has(1):
		return 1
	return _network.away.keys()[0] if _in_duel.call() and not _network.away.is_empty() else 0


func _toast(text: String) -> void:
	var watch: AppWatch = get_node_or_null("/root/" + AppWatch.NODE_NAME) as AppWatch
	if watch:
		watch.toast(text, 4.0)
