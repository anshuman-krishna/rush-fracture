extends SceneTree

# runs every tests/unit/test_*.gd file.
#
#   godot --headless --path game-client -s res://tests/run_unit.gd [-- --only=name]
#
# exits 0 when every check passes, 1 otherwise.

const UNIT_DIR: String = "res://tests/unit"


## catches engine and script errors while the tests run. a runtime error in
## a test stops that test where it stands without failing a check, so
## without this a broken test could still be counted as passed.
class ErrorCatcher extends Logger:
	var errors: PackedStringArray = PackedStringArray()
	var _lock: Mutex = Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		var text: String = "%s (%s:%d %s)" % [rationale if not rationale.is_empty() else code, file.get_file(), line, function]
		for trace: ScriptBacktrace in backtraces:
			for i: int in mini(5, trace.get_frame_count()):
				text += " < %s:%d" % [trace.get_frame_file(i).get_file(), trace.get_frame_line(i)]
		_lock.lock()
		errors.append(text)
		_lock.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var only: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.substr(7)

	# saves must never touch a real profile
	PlayerProfile.save_path = "user://unit_test_profile.cfg"
	GameSettings.save_path = "user://unit_test_settings.cfg"
	OnlineAccount.save_path = "user://unit_test_online.cfg"
	GhostTape.folder = "user://unit_test_ghosts"

	var files: PackedStringArray = PackedStringArray()
	var dir: DirAccess = DirAccess.open(UNIT_DIR)
	if dir:
		for f: String in dir.get_files():
			if f.begins_with("test_") and f.ends_with(".gd") and f != "test_case.gd":
				if only.is_empty() or f.contains(only):
					files.append(f)
	files.sort()

	var catcher: ErrorCatcher = ErrorCatcher.new()
	OS.add_logger(catcher)

	var total_tests: int = 0
	var total_checks: int = 0
	var failed: int = 0
	for file: String in files:
		var script: Script = load("%s/%s" % [UNIT_DIR, file]) as Script
		if not script:
			print("[unit] FAIL %s: could not load" % file)
			failed += 1
			continue
		var names: PackedStringArray = PackedStringArray()
		for m: Dictionary in script.get_script_method_list():
			if String(m.name).begins_with("test_"):
				names.append(m.name)
		names.sort()
		for method: String in names:
			# two frames on, the time the tests before this one took no longer
			# counts against the timers it starts
			for i: int in 2:
				await process_frame
			# the tests read what is on the screen, whoever runs them
			TranslationServer.set_locale("en")
			var case: RefCounted = script.new()
			var errors_before: int = catcher.errors.size()
			case.before_each()
			# a test may wait for frames
			@warning_ignore("redundant_await")
			await case.call(method)
			case.after_each()
			total_tests += 1
			total_checks += case.checks
			# a script error in the test or the code it calls fails the test
			for error: String in catcher.errors.slice(errors_before):
				if not Array(case.expected_errors).any(error.contains):
					case.failures.append("error while running: %s" % error)
			if case.failures.is_empty():
				continue
			failed += 1
			print("[unit] FAIL %s :: %s" % [file, method])
			for msg: String in case.failures:
				print("[unit]      %s" % msg)

	for path: String in [PlayerProfile.save_path, GameSettings.save_path, OnlineAccount.save_path]:
		for file: String in [path, path + ".bak"]:
			if FileAccess.file_exists(file):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(file))

	OS.remove_logger(catcher)
	print("[unit] %d files, %d tests, %d checks, %d failed" % [files.size(), total_tests, total_checks, failed])
	print("[unit] %s" % ("PASS" if failed == 0 and total_tests > 0 else "FAIL"))
	quit(0 if failed == 0 and total_tests > 0 else 1)
