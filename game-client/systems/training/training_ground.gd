class_name TrainingGround
extends RefCounted

# the training room: a range with clear lines of fire down the middle, a strip
# and a pad to run on one side, decks and cover to fight around on the other.

const HALF: Vector2 = Vector2(32.0, 24.0)
const SPAWN: Vector3 = Vector3(0, 2, 16.0)
const RANGE_HALF_WIDTH: float = 13.0
## the rows husks stand in, near ones first
const ROWS: Array[float] = [3.0, -5.0, -13.0]
const ROW_SPACING: float = 5.0
const PER_ROW: int = 5

const DECK: float = ArenaParts.DECK_HEIGHT


static func lay_out(parts: ArenaParts, cover: ArenaCover) -> void:
	var arena: Arena = parts.arena
	arena.shape = ArenaShape.rect(HALF.x, HALF.y)
	arena.player_spawn = SPAWN
	arena.claim(Vector3(0, 0, -2.0), RANGE_HALF_WIDTH, HALF.y - 2.0, 0.0)

	parts.speed_strip(Vector3(-18.0, 0, 6.0), Vector3(0, 0, -1), 12.0)
	parts.jump_pad(Vector3(-24.0, 0, 14.0), Vector3(0, 18, -11))
	parts.deck(Vector3(-25.0, 0, -8.0), Vector3(8.0, DECK, 12.0), [2])

	parts.deck(Vector3(23.0, 0, -12.0), Vector3(12.0, DECK, 10.0), [2])
	parts.jump_pad(Vector3(27.0, 0, 16.0), Vector3(0, 18, -11))
	cover.tall_pillar(Vector3(18.0, 0, 4.0))
	cover.half_cover(Vector3(24.0, 0, 8.0), 0.0)
	cover.low_wall(Vector3(19.0, 0, 13.0), PI * 0.5)


## where husk number `index` of a kind stands. the kinds do not share a row.
static func place_for(kind: int, index: int) -> Vector3:
	var column: int = index % PER_ROW
	# from the middle outwards: 0, +1, -1, +2, -2
	var side: float = ceilf(column * 0.5) * (1.0 if column % 2 == 1 else -1.0)
	return Vector3(side * ROW_SPACING, 0.15, ROWS[kind % ROWS.size()] - 2.5 * float(index / PER_ROW))
