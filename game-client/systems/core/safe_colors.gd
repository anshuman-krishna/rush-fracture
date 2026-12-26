class_name SafeColors

# colours a player can choose when the game's own are hard to tell apart: one
# for everything that hurts, and one for the edge of every enemy. everybody
# sees their own choice, and nothing of it is sent to the others.
#
# one colour for danger is not enough by itself: every biome draws lines on its
# floor, and the green ones of the hatchery are yellow to a red-green blind eye.
# so those turn grey, what helps (pads, strips, drops, some fields) turns blue,
# and a field that is no help a lighter grey.

const DANGER_NAMES: Array[String] = ["standard", "yellow (red-green safe)", "magenta (blue-yellow safe)", "white"]
const DANGER: Array[Color] = [Color(1.0, 0.25, 0.1), Color(1.0, 0.82, 0.0), Color(1.0, 0.2, 0.85), Color(1.0, 1.0, 1.0)]
const EDGE_NAMES: Array[String] = ["off", "white", "yellow", "cyan"]
const EDGES: Array[Color] = [Color.BLACK, Color(1.0, 1.0, 1.0), Color(1.0, 0.82, 0.0), Color(0.35, 0.95, 1.0)]
const LINES: Color = Color(0.35, 0.36, 0.4)
const HELP: Color = Color(0.2, 0.65, 1.0)
const BURDEN: Color = Color(0.46, 0.47, 0.5)

## what is in this group has a repaint(), for when the player changes a colour
const PAINTED: StringName = &"painted"

const EDGE_WIDTH: float = 0.045
const ELITE_EDGE_WIDTH: float = 0.08

static var danger: int = 0
static var edge: int = 0

static var _edges: Dictionary[float, StandardMaterial3D] = {}
static var _lamp: StandardMaterial3D


static func for_danger(chosen: Color) -> Color:
	return Color(DANGER[danger], chosen.a) if danger > 0 else chosen


static func for_lines(chosen: Color) -> Color:
	return LINES if danger > 0 else chosen


static func for_help(chosen: Color) -> Color:
	return Color(HELP, chosen.a) if danger > 0 else chosen


static func for_burden(chosen: Color) -> Color:
	return BURDEN if danger > 0 else chosen


## for whatever glows on the model of something that helps. null to leave it as it is.
static func lamp_material() -> StandardMaterial3D:
	if danger == 0:
		return null
	if not _lamp:
		_lamp = StandardMaterial3D.new()
		_lamp.albedo_color = HELP
		_lamp.emission_enabled = true
		_lamp.emission = HELP
		_lamp.emission_energy_multiplier = 1.8
	return _lamp


## drawn over an enemy: the same body, a little larger and seen from inside,
## so that only its edge shows. null when the player wants none.
static func edge_material(elite: bool) -> StandardMaterial3D:
	if edge == 0:
		return null
	var width: float = ELITE_EDGE_WIDTH if elite else EDGE_WIDTH
	if not _edges.has(width):
		var fresh: StandardMaterial3D = StandardMaterial3D.new()
		fresh.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fresh.cull_mode = BaseMaterial3D.CULL_FRONT
		fresh.grow = true
		fresh.grow_amount = width
		fresh.disable_fog = true
		_edges[width] = fresh
	_edges[width].albedo_color = EDGES[edge]
	return _edges[width]
