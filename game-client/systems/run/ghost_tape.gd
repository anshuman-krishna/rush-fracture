class_name GhostTape
extends RefCounted

# where a player was during a run, ten times a second, room by room, so that a
# later run can be raced against it. a file that is cut short, altered, or from
# another version of the game is no tape at all, and read() says so with null.

const MAGIC: String = "RFGHOST1"
const STEP: float = 0.1
## positions are kept in steps of 2 cm, which reaches 655 m either way
const GRAIN: float = 0.02
const SAMPLE_BYTES: int = 7
const MOST_ROOMS: int = 64
## ten minutes in one room
const MOST_SAMPLES: int = 6000
const MOST_BYTES: int = 4 * 1024 * 1024

static var folder: String = "user://ghosts"

var mode: StringName = &""
var seed_value: int = 0
var difficulty: StringName = Difficulty.DEFAULT
var ascension: int = 0
var time: float = 0.0
var finished: bool = false
var rooms: Array[Room] = []


class Room extends RefCounted:
	var seed_value: int = 0
	## 0 for the room the run ended in
	var cleared_at: float = 0.0
	var samples: PackedByteArray = PackedByteArray()

	func length() -> int:
		return samples.size() / SAMPLE_BYTES

	## one sample for every step up to `at`, so that a long frame does not
	## shift what comes after it.
	func keep_up(at: float, position: Vector3, yaw: float) -> void:
		while length() <= at and length() < MOST_SAMPLES:
			add(position, yaw)

	func add(position: Vector3, yaw: float) -> void:
		var at: int = samples.size()
		samples.resize(at + SAMPLE_BYTES)
		for axis: int in 3:
			samples.encode_s16(at + axis * 2, clampi(roundi(position[axis] / GRAIN), -32768, 32767))
		samples.encode_u8(at + 6, posmod(roundi(yaw / TAU * 256.0), 256))

	func position(index: int) -> Vector3:
		var at: int = index * SAMPLE_BYTES
		return Vector3(samples.decode_s16(at), samples.decode_s16(at + 2), samples.decode_s16(at + 4)) * GRAIN

	func yaw(index: int) -> float:
		return samples.decode_u8(index * SAMPLE_BYTES + 6) / 256.0 * TAU


static func begin(data: RunData) -> GhostTape:
	var tape: GhostTape = GhostTape.new()
	tape.mode = data.mode
	tape.seed_value = data.seed_value
	tape.difficulty = data.difficulty
	tape.ascension = data.ascension
	return tape


func room(room_seed: int) -> Room:
	for r: Room in rooms:
		if r.seed_value == room_seed:
			return r
	return null


func rooms_cleared() -> int:
	return rooms.filter(func(r: Room) -> bool: return r.cleared_at > 0.0).size()


## a finished run beats one that was not. two finished ones go by the clock,
## two others by how far they came, and by the clock after that.
func is_better_than(other: GhostTape) -> bool:
	if other == null:
		return true
	if finished != other.finished:
		return finished
	if not finished and rooms_cleared() != other.rooms_cleared():
		return rooms_cleared() > other.rooms_cleared()
	return time < other.time


# --- files ------------------------------------------------------------------------

## one run is kept for each mode and each difficulty.
static func path_for(p_mode: StringName, p_difficulty: StringName, p_ascension: int) -> String:
	return folder.path_join("%s-%s-%d.ghost" % [p_mode, p_difficulty, p_ascension])


static func best(p_mode: StringName, p_difficulty: StringName, p_ascension: int) -> GhostTape:
	var file: FileAccess = FileAccess.open(path_for(p_mode, p_difficulty, p_ascension), FileAccess.READ)
	if not file or file.get_length() > MOST_BYTES:
		return null
	var tape: GhostTape = read(file.get_buffer(file.get_length()))
	return tape if tape and tape.mode == p_mode else null


func save() -> void:
	var problem: Error = DirAccess.make_dir_recursive_absolute(folder)
	var file: FileAccess = FileAccess.open(path_for(mode, difficulty, ascension), FileAccess.WRITE) if problem == OK else null
	if not file or not file.store_buffer(write()):
		push_warning("the ghost of this run could not be kept: %s" % error_string(FileAccess.get_open_error()))


# --- bytes ------------------------------------------------------------------------

func write() -> PackedByteArray:
	var body: StreamPeerBuffer = StreamPeerBuffer.new()
	body.put_utf8_string(_version())
	body.put_utf8_string(mode)
	body.put_utf8_string(difficulty)
	body.put_u32(seed_value)
	body.put_u8(ascension)
	body.put_float(time)
	body.put_u8(int(finished))
	body.put_u16(rooms.size())
	for r: Room in rooms:
		body.put_u32(r.seed_value)
		body.put_float(r.cleared_at)
		body.put_u16(r.length())
		body.put_data(r.samples)
	var packed: PackedByteArray = body.data_array.compress(FileAccess.COMPRESSION_ZSTD)
	var out: StreamPeerBuffer = StreamPeerBuffer.new()
	out.put_data(MAGIC.to_ascii_buffer())
	out.put_u32(body.get_size())
	out.put_u32(hash(packed))
	out.put_data(packed)
	return out.data_array


static func read(bytes: PackedByteArray) -> GhostTape:
	var head: int = MAGIC.length() + 8
	if bytes.size() <= head or bytes.slice(0, MAGIC.length()) != MAGIC.to_ascii_buffer():
		return null
	var size: int = bytes.decode_u32(MAGIC.length())
	var packed: PackedByteArray = bytes.slice(head)
	if size > MOST_BYTES or bytes.decode_u32(MAGIC.length() + 4) != hash(packed):
		return null
	var body: StreamPeerBuffer = StreamPeerBuffer.new()
	body.data_array = packed.decompress(size, FileAccess.COMPRESSION_ZSTD)
	if body.get_size() != size or _text(body) != _version():
		return null
	var tape: GhostTape = GhostTape.new()
	tape.mode = _text(body)
	tape.difficulty = _text(body)
	if body.get_available_bytes() < 12:
		return null
	tape.seed_value = body.get_u32()
	tape.ascension = body.get_u8()
	tape.time = body.get_float()
	tape.finished = body.get_u8() == 1
	var count: int = body.get_u16()
	if not _is_a_time(tape.time) or count > MOST_ROOMS:
		return null
	for i: int in count:
		if body.get_available_bytes() < 10:
			return null
		var r: Room = Room.new()
		r.seed_value = body.get_u32()
		r.cleared_at = body.get_float()
		var length: int = body.get_u16() * SAMPLE_BYTES
		if not _is_a_time(r.cleared_at) or length > body.get_available_bytes():
			return null
		if length > 0:
			r.samples = body.get_data(length)[1]
		tape.rooms.append(r)
	return tape


## "" when there is none, or it is longer than anything written here.
static func _text(body: StreamPeerBuffer) -> String:
	if body.get_available_bytes() < 4:
		return ""
	var length: int = body.get_u32()
	return body.get_utf8_string(length) if length <= mini(64, body.get_available_bytes()) else ""


static func _is_a_time(seconds: float) -> bool:
	return is_finite(seconds) and seconds >= 0.0 and seconds < 86400.0


## another version may build other rooms from the same seed.
static func _version() -> String:
	return String(ProjectSettings.get_setting("application/config/version", ""))
