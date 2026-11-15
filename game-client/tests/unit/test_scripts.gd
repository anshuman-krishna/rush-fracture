extends "res://tests/unit/test_case.gd"

# every script in the project loads. a file with a parse error only fails
# when something first touches it, which for a menu panel can be long after
# the run that would have caught it.

const ROOTS: Array[String] = ["res://systems", "res://scripts", "res://tests"]


func _collect(dir_path: String, into: PackedStringArray) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if not dir:
		return
	for f: String in dir.get_files():
		if f.ends_with(".gd"):
			into.append("%s/%s" % [dir_path, f])
	for d: String in dir.get_directories():
		_collect("%s/%s" % [dir_path, d], into)


func test_every_script_compiles() -> void:
	var files: PackedStringArray = PackedStringArray()
	for root: String in ROOTS:
		_collect(root, files)
	check(files.size() > 100, "found the project's scripts (%d)" % files.size())
	for path: String in files:
		var script: GDScript = load(path) as GDScript
		if check(script != null, "%s loads" % path):
			check(script.can_instantiate(), "%s compiles" % path)
