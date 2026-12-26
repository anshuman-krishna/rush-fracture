class_name Scoreboard
extends PanelContainer

# everybody in an online run, while the key for it is held: who they are, how
# they are and what they have done so far. alone there is nobody to look up.

const EVERY: float = 0.25
## the last one is for a race: in co-op everybody is in the same room
const COLUMNS: Array[String] = ["", "health", "kills", "damage", "ping", "rooms"]
const WIDTHS: Array[float] = [300.0, 150.0, 90.0, 130.0, 90.0, 90.0]

var _modes: GameModeManager
var _net: NetworkManager
var _players: PlayerManager
var _standings: Standings
var _grid: GridContainer
var _next_in: float = 0.0


func _ready() -> void:
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_grid = GridContainer.new()
	_grid.add_theme_constant_override("h_separation", 16)
	_grid.add_theme_constant_override("v_separation", 8)
	add_child(_grid)


func bind(modes: GameModeManager, net: NetworkManager, players: PlayerManager, standings: Standings) -> void:
	_modes = modes
	_net = net
	_players = players
	_standings = standings


func _process(delta: float) -> void:
	var wanted: bool = _net != null and _net.is_online() and Input.is_action_pressed("scoreboard") and not UiModal.any_open()
	if not wanted:
		visible = false
		_next_in = 0.0
		return
	visible = true
	_next_in -= delta
	if _next_in <= 0.0:
		_next_in = EVERY
		_fill()


func _fill() -> void:
	for cell: Node in _grid.get_children():
		_grid.remove_child(cell)
		cell.queue_free()
	_grid.columns = COLUMNS.size() if _modes.is_race() else COLUMNS.size() - 1
	for column: int in _grid.columns:
		_cell(column, COLUMNS[column], UiKit.TEXT_DIM, 14)
	var ids: Array[int] = _net.connected_peers.duplicate()
	ids.sort()
	for id: int in ids:
		_row(id)


func _row(id: int) -> void:
	var us: bool = id == _net.local_peer_id
	var player: PlayerController = _player_of(id)
	var color: Color = UiKit.ACCENT if us else UiKit.TEXT
	var said: String = _net.name_of(id)
	_cell(0, tr("%s (you)") % said if us else said, color).auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	if _net.away.has(id):
		_cell(1, "reconnecting", UiKit.WARN)
	elif not player or player.is_dead:
		_cell(1, "down", UiKit.DANGER)
	else:
		_cell(1, "%d / %d" % [player.health, player.max_health], color)
	var standing: GameModeManager.MatchScore = _standings.of(id)
	_cell(2, "%d" % standing.enemy_kills, color)
	_cell(3, UiKit.format_number(standing.damage_dealt), color)
	_cell(4, "host" if id == 1 else "%d ms" % _standings.pings.get(id, 0), UiKit.TEXT_DIM)
	if _modes.is_race():
		_cell(5, "%d" % standing.rooms_cleared, color)


func _player_of(id: int) -> PlayerController:
	for player: PlayerController in _players.get_all_players():
		if is_instance_valid(player) and player.get_multiplayer_authority() == id:
			return player
	return null


func _cell(column: int, text: String, color: Color, size_px: int = 20) -> Label:
	var cell: Label = UiKit.label(text, size_px, color, column == 0)
	cell.custom_minimum_size.x = WIDTHS[column]
	if column > 0:
		cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_grid.add_child(cell)
	return cell
