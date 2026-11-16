class_name SaveUtil
extends RefCounted

# atomic config save. write-then-rename so a crash or power loss mid-write
# can't leave a corrupted save file — the old file is only replaced once
# the new one is fully written to disk.

const SAVE_FORMAT_VERSION: int = 1


## loads a save, falling back to its backup when the file is there but
## unreadable. a missing file stays missing: deleting a save on purpose must
## not bring it back from the backup. OK if either worked.
static func load_with_backup(config: ConfigFile, path: String) -> Error:
	var err: Error = config.load(path)
	if err == OK or not FileAccess.file_exists(path):
		return err
	var backup: String = path + ".bak"
	if FileAccess.file_exists(backup):
		config.clear()
		if config.load(backup) == OK:
			push_warning("save unreadable, loaded its backup: %s" % path.get_file())
			return OK
	return err


static func save_atomic(config: ConfigFile, path: String) -> Error:
	var tmp_path: String = path + ".tmp"
	var err: Error = config.save(tmp_path)
	if err != OK:
		push_error("save write failed")
		return err

	var dir: DirAccess = DirAccess.open(path.get_base_dir())
	if not dir:
		push_error("save dir open failed")
		return ERR_UNAVAILABLE

	# keep the last good file as a backup before replacing it, so a save
	# that turns out unreadable (a bad disk, a hand edit) still has one
	if FileAccess.file_exists(path):
		var check: ConfigFile = ConfigFile.new()
		if check.load(path) == OK:
			dir.copy(path, path + ".bak")

	var rename_err: Error = dir.rename(tmp_path, path)
	if rename_err != OK:
		push_error("save rename failed")
	return rename_err
