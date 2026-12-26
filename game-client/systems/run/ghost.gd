class_name Ghost
extends Node3D

# your own best run, running beside you. on the same seed it enters every room
# when you do. a sprint on another seed has other rooms, and only the clock to
# race. there is nothing to bump into, it is in no group and asks nothing of
# chance, so a run goes the same way with it and without it.

const RACED: Array[StringName] = [RunData.MODE_SPRINT, RunData.MODE_DAILY]
const TINT: Color = Color(0.6, 0.86, 1.0)
const SPLIT_SHOWN_FOR: float = 6.0
## bright at the edges and hollow in the middle, and gone when it is in your face
const SHADER_CODE: String = """
shader_type spatial;
render_mode unshaded, shadows_disabled, depth_prepass_alpha;
uniform vec4 tint : source_color = vec4(1.0);
void fragment() {
	float edge = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	ALBEDO = tint.rgb;
	ALPHA = mix(0.07, 0.6, edge) * smoothstep(1.5, 4.5, length(VERTEX));
}
"""

var enabled: bool = true
## the run being played, and the one to beat. null when there is none
var mine: GhostTape
var theirs: GhostTape
## how far behind the ghost this run was after the last room, in seconds.
## less than nothing is ahead
var split: float = 0.0

var _split_at: float = -INF
var _player: PlayerController
var _writing: GhostTape.Room
var _showing: GhostTape.Room
var _body: Node3D

@onready var _run: RunManager = $"../RunManager"


func _ready() -> void:
	_run.run_started.connect(_on_run_started)
	_run.room_entered.connect(_on_room_entered)
	_run.room_cleared.connect(_on_room_cleared)
	_run.run_completed.connect(_on_run_ended)
	_run.run_failed.connect(_on_run_ended)


func bind(player: PlayerController) -> void:
	_player = player


func has_split() -> bool:
	return Game.clock - _split_at < SPLIT_SHOWN_FOR


## for the summary: how this run did against the one before. "" when there is nothing to say.
func verdict() -> String:
	if not enabled or not mine or not mine.finished:
		return ""
	if not theirs or not theirs.finished:
		return tr("this run is the ghost you race from now on")
	var by: String = Words.decimal(absf(mine.time - theirs.time))
	return (tr("%s s faster than your ghost") if mine.time < theirs.time else tr("%s s slower than your ghost")) % by


## the seed of the best sprint so far, whose rooms the summary offers to go back
## to. the daily has the same rooms all day anyway.
func seed_to_race() -> int:
	if not enabled or not mine or mine.mode != RunData.MODE_SPRINT:
		return 0
	var tape: GhostTape = mine if mine.rooms_cleared() > 0 and mine.is_better_than(theirs) else theirs
	return tape.seed_value if tape else 0


func _on_run_started(data: RunData) -> void:
	_writing = null
	_show(null)
	_split_at = -INF
	mine = null
	theirs = null
	if data.mode not in RACED or Game.is_online():
		return
	mine = GhostTape.begin(data)
	theirs = GhostTape.best(data.mode, data.difficulty, data.ascension)
	if theirs and data.mode == RunData.MODE_DAILY and theirs.seed_value != data.seed_value:
		# yesterday's
		theirs = null


func _on_room_entered(room: RunData.RoomData) -> void:
	if not mine:
		return
	_writing = GhostTape.Room.new()
	_writing.seed_value = room.seed_value
	mine.rooms.append(_writing)
	_show(theirs.room(room.seed_value) if theirs and enabled else null)


func _on_room_cleared(room: RunData.RoomData) -> void:
	if not mine:
		return
	_writing.cleared_at = room.cleared_at
	_writing = null
	var index: int = mine.rooms.size() - 1
	if theirs and enabled and index < theirs.rooms.size() and theirs.rooms[index].cleared_at > 0.0:
		split = room.cleared_at - theirs.rooms[index].cleared_at
		_split_at = Game.clock


func _on_run_ended(data: RunData) -> void:
	if not mine:
		return
	_writing = null
	_show(null)
	mine.time = data.elapsed_time
	mine.finished = data.status == RunData.RunStatus.COMPLETED
	if mine.rooms_cleared() > 0 and mine.is_better_than(theirs):
		mine.save()


func _physics_process(_delta: float) -> void:
	if not _writing and not _showing:
		return
	var at: float = (_run.data.elapsed_time - _run.data.current_room().entered_at) / GhostTape.STEP
	if _writing:
		_writing.keep_up(at, _player.global_position, _player.rotation.y)
	if _showing:
		_follow(at)


func _follow(at: float) -> void:
	var index: int = int(at)
	if index + 1 >= _showing.length():
		_show(null)
		return
	var share: float = at - index
	_body.position = _showing.position(index).lerp(_showing.position(index + 1), share)
	_body.rotation.y = lerp_angle(_showing.yaw(index), _showing.yaw(index + 1), share)


func _show(room: GhostTape.Room) -> void:
	_showing = room if room and room.length() > 1 else null
	if _showing and not _body:
		_body = _make_body()
		add_child(_body)
	if _body:
		_body.visible = _showing != null


static func _make_body() -> Node3D:
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = SHADER_CODE
	material.set_shader_parameter("tint", TINT)
	var body: Node3D = Node3D.new()
	var model: Node3D = (load(PlayerPuppet.MODEL) as PackedScene).instantiate()
	model.position.y = -PlayerController.STAND_HEIGHT * 0.5
	body.add_child(model)
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = material
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return body
