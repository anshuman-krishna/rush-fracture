class_name PlayerPuppet
extends Node3D

# another player as seen from here: the body, their name and health over it so
# you can find them and see who needs help, and the familiars that circle them.

const MODEL: String = "res://assets/models/grafted-brood-host.glb"
const CATCH_UP: float = 18.0
## no arena is that wide, and nobody that fast
const FAR: float = 1000.0

static var show_tags: bool = true

var _player: PlayerController
var _model: Node3D
var _tag: Label3D
var _familiars: Array[MeshInstance3D] = []
var _phase: float = 0.0


func _init(player: PlayerController) -> void:
	name = "Puppet"
	_player = player
	_model = (load(MODEL) as PackedScene).instantiate() as Node3D
	_model.position.y = -PlayerController.STAND_HEIGHT * 0.5
	add_child(_model)

	_tag = Label3D.new()
	_tag.font = UiKit.font_bold()
	_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_tag.no_depth_test = true
	_tag.fixed_size = true
	_tag.pixel_size = 0.0011
	_tag.font_size = 22
	_tag.outline_size = 8
	_tag.position = Vector3(0, 2.35, 0)
	add_child(_tag)


## moves the body toward where its owner last said it was.
func follow(delta: float) -> void:
	_write_tag()
	if not _makes_sense():
		return
	var near: float = clampf(CATCH_UP * delta, 0.0, 1.0)
	_player.global_position = _player.global_position.lerp(_player.sync_position, near)
	_player.rotation.y = lerp_angle(_player.rotation.y, _player.sync_rotation_y, near)
	_player.head.rotation.x = lerp_angle(_player.head.rotation.x, _player.sync_head_rotation_x, near)
	_player.velocity = _player.sync_velocity
	var sliding: bool = (_player.sync_flags & 1) != 0
	_model.scale.y = lerpf(_model.scale.y, 0.6 if sliding else 1.0, clampf(12.0 * delta, 0.0, 1.0))
	_circle((_player.sync_flags >> 2) & 7, delta)


## a position that is not a number would never be one again, and every enemy
## that goes for this player would be lost with them.
func _makes_sense() -> bool:
	return _player.sync_position.length() < FAR and _player.sync_velocity.length() < FAR \
			and is_finite(_player.sync_rotation_y) and is_finite(_player.sync_head_rotation_x)


func _write_tag() -> void:
	_tag.visible = show_tags
	if _player.is_away:
		_tag.text = tr("%s  ·  reconnecting") % _player.display_name
		_tag.modulate = Color(0.7, 0.7, 0.7)
	elif _player.is_dead:
		_tag.text = tr("%s  ·  down") % _player.display_name
		_tag.modulate = Color(1.0, 0.35, 0.3)
	else:
		var ratio: float = float(_player.health) / float(_player.max_health)
		_tag.text = "%s  ·  %d" % [_player.display_name, _player.health]
		_tag.modulate = Color(1, 1, 1).lerp(Color(1.0, 0.4, 0.3), clampf(1.0 - ratio * 1.6, 0.0, 1.0))


func _circle(count: int, delta: float) -> void:
	while _familiars.size() < count:
		var f: MeshInstance3D = UpgradeManager.make_familiar()
		f.top_level = true
		add_child(f)
		_familiars.append(f)
	while _familiars.size() > count:
		(_familiars.pop_back() as MeshInstance3D).queue_free()
	_phase += delta * 2.2
	for i: int in count:
		var a: float = _phase + TAU * float(i) / float(count)
		_familiars[i].global_position = _player.global_position + Vector3(cos(a), 1.7 + sin(_phase * 1.7 + float(i)) * 0.1, sin(a))
		_familiars[i].visible = not _player.is_dead


## how many familiars circle them, and what the tag says.
func seen() -> Array:
	return [_familiars.size(), _tag.text]
