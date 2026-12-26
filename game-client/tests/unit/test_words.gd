extends "res://tests/unit/test_case.gd"

# every text a player gets to read is in every catalogue, and says the same.
# it is looked for where it stands: in the tables, and in quotes in the code.
# single words that go straight to a label can slip through here, and are found
# by run_screens.gd --words, which looks at the screens themselves.

const CATALOGUES: Dictionary[String, String] = {"fr": "res://locale/fr.po"}
const SOURCES: Array[String] = ["res://scripts", "res://systems"]

## fields of a table that are read by the player
const SHOWN: Array[String] = ["name", "names", "description", "text", "upside", "downside", "blurb", "say", "why", "role", "special",
		"special_text", "intro", "label", "tagline"]
## sentences by the look of them, for machines
const NOT_SHOWN: Array[String] = ["Authorization: Bearer ", "Content-Type: application/json", "wireless controller", "pro controller", "RUSH FRACTURE", "sound effects"]
## words the languages share
const THE_SAME: Dictionary[String, Array] = {"fr": ["ascension", "ascension %d", "ascendant", "berserker", "boss", "boss rush", "%d boss", "cascade", "charge",
		"codex", "combat", "combo", "cyan", "essence", "extinction", "magenta", "menu",
		"mutant", "mutation", "mutations", "pause", "phase %d", "ping", "%d ms", "ping %d ms", "%d points", "progression", "rare", "ricochet", "score", "sprint", "standard",
		"versus", "auto", "Menu", "Options", "Plus", "Triangle"]}

## lists of single words, all of them shown
const LISTS: Array = [InputSetup.BUTTON_LABELS, InputSetup.SHARED_LABELS, RoomDefinitions.REWARD_NAMES, RoomGenerator.RUSH_LEVEL_NAMES,
		PathChoiceUI.DANGER_WORDS, BenchUI.PAGE_NAMES, Dummy.NAMES, LobbyBox.TOGETHER, ProgressionPanel.TABS, ProgressionPanel.UNLOCK_HEADINGS,
		SettingsPanel.ACTION_LABELS, SettingsPanel.QUALITY_NAMES, GameSettings.WINDOW_MODES, GameSettings.CROSSHAIR_STYLES, GameSettings.CROSSHAIR_COLOR_NAMES,
		AimAssist.LEVEL_NAMES, SafeColors.DANGER_NAMES, SafeColors.EDGE_NAMES, Scoreboard.COLUMNS, RunSummaryUI.SHARDS_FOR, UpgradeDefinitions.RARITY_COMMON,
		UpgradeDefinitions.RARITY_RARE, UpgradeDefinitions.RARITY_EPIC, UpgradeDefinitions.RARITY_CURSED]
## what the engine calls keys (see InputSetup.key_name)
const KEYS: Array[String] = ["Space", "Shift", "Escape", "Enter", "Backspace", "Up", "Down", "Left", "Right", "Insert", "Delete", "Home", "End",
		"PageUp", "PageDown", "CapsLock"]

static var _literal: RegEx = RegEx.create_from_string("#.*$|([&^$%]?)\"((?:[^\"\\\\]|\\\\.)*)\"")
static var _to_the_log: RegEx = RegEx.create_from_string("\\b(push_error|push_warning|_debug_log|assert|print|printerr)\\(")
static var _shown_to_the_player: RegEx = RegEx.create_from_string(
		"(\\b(tr|of|tr_n|count|button|label|card|_heading|_note|_title|show_text|show_subtitle|toast|_toast|_say)\\(|\\b(text|title|tag|caption|pips_label|placeholder_text) = )$")
static var _sentence: RegEx = RegEx.create_from_string("[A-Za-z%]\\S* +\\S")
static var _filled_in: RegEx = RegEx.create_from_string("%(%|\\d*[ds])")
static var _one_and_many: RegEx = RegEx.create_from_string("(?:tr_n|count|: )[(\\[]\"([^\"]*%d[^\"]*)\", \"([^\"]*%d[^\"]*)\"")


func test_every_text_is_in_every_catalogue() -> void:
	var texts: Dictionary[String, String] = _texts_in_tables()
	texts.merge(_texts_in_code())
	for key: String in KEYS:
		texts[key] = "a key"
	check(texts.size() > 900, "only %d texts found" % texts.size())
	for language: String in CATALOGUES:
		var known: Dictionary[String, String] = _catalogue(language)
		for text: String in texts:
			check(known.has(text), "%s: nothing for \"%s\" (%s)" % [language, text, texts[text]])


func test_no_catalogue_has_a_text_nobody_uses() -> void:
	var code: String = ""
	for file: String in _scripts():
		code += FileAccess.get_file_as_string(file)
	for language: String in CATALOGUES:
		for text: String in _catalogue(language):
			check(text in KEYS or code.contains('"%s"' % text.json_escape()), "%s: \"%s\" is not in the game any more" % [language, text])


func test_translations_keep_what_is_filled_in() -> void:
	for language: String in CATALOGUES:
		var catalogue: Dictionary[String, String] = _catalogue(language)
		for text: String in catalogue:
			eq(_places(catalogue[text]), _places(text), "%s: what is filled into \"%s\"" % [language, text])


func test_translations_are_translations() -> void:
	for language: String in CATALOGUES:
		var catalogue: Dictionary[String, String] = _catalogue(language)
		for text: String in catalogue:
			var translated: String = catalogue[text]
			check(not translated.strip_edges().is_empty(), "%s: \"%s\" is empty" % [language, text])
			check(translated != text or text in THE_SAME[language], "%s: \"%s\" is still in english" % [language, text])
			# a dot alone is the one in 1.5
			check(text == "." or translated.ends_with(".") == text.ends_with("."), "%s: the full stop of \"%s\"" % [language, text])


## french has a space before a mark with two parts, one that never breaks.
func test_french_spaces() -> void:
	var filled_in_or_address: RegEx = RegEx.create_from_string("%\\d*[ds]|\\w+://")
	var no_space: RegEx = RegEx.create_from_string("[^\\x{00a0}][:;!?»%]|«[^\\x{00a0}]")
	var catalogue: Dictionary[String, String] = _catalogue("fr")
	for text: String in catalogue:
		var plain: String = filled_in_or_address.sub(catalogue[text], "x", true).replace("%%", "%")
		check(no_space.search(plain) == null, "a space in \"%s\" is missing, or can break" % catalogue[text])


func test_one_and_many() -> void:
	eq(Words.count("%d shard", "%d shards", 0), "0 shards")
	eq(Words.count("%d shard", "%d shards", 1), "1 shard")
	eq(Words.count("%d shard", "%d shards", 2), "2 shards")
	Words.speak("fr")
	eq(Words.count("%d shard", "%d shards", 0), "0 éclat")
	eq(Words.count("%d shard", "%d shards", 1), "1 éclat")
	eq(Words.count("%d shard", "%d shards", 2), "2 éclats")


func test_the_language_is_a_setting() -> void:
	var settings: GameSettings = GameSettings.new()
	settings.language = "fr"
	settings.save()
	settings = GameSettings.load_settings()
	eq(settings.language, "fr", "kept")
	settings.apply()
	eq(WeaponDefs.display_name(&"pulse_rifle"), "carabine greffée")
	eq(OnlineWords.say("full"), "ce salon est complet")
	settings.language = "en"
	settings.apply()
	eq(WeaponDefs.display_name(&"pulse_rifle"), "grafted carbine")
	# one that this version does not speak
	settings.language = "tlh"
	settings.save()
	eq(GameSettings.load_settings().language, "", "an unknown one")


# --- finding the texts --------------------------------------------------------------

static func _scripts(folders: Array[String] = SOURCES) -> PackedStringArray:
	var out: PackedStringArray = []
	for folder: String in folders:
		for file: String in DirAccess.get_files_at(folder):
			if file.ends_with(".gd"):
				out.append(folder.path_join(file))
		for sub: String in DirAccess.get_directories_at(folder):
			out.append_array(_scripts([folder.path_join(sub)] as Array[String]))
	return out


## [text, the code before it] for everything in quotes in a file.
static func _quoted(file: String) -> Array[Array]:
	var out: Array[Array] = []
	for line: String in FileAccess.get_file_as_string(file).split("\n"):
		if '"' not in line or _to_the_log.search(line):
			continue
		for found: RegExMatch in _literal.search_all(line):
			if found.get_string().begins_with("#"):
				break
			if found.get_string(1).is_empty():
				out.append([found.get_string(2).c_unescape(), line.left(found.get_start())])
	return out


static func _texts_in_code() -> Dictionary[String, String]:
	var out: Dictionary[String, String] = {}
	for file: String in _scripts():
		for found: Array in _quoted(file):
			var text: String = found[0]
			if text in NOT_SHOWN or not _has_words(text) or text.contains(" >= "):
				continue
			if _sentence.search(text) or _shown_to_the_player.search(found[1]):
				out[text] = file.get_file()
	return out


static func _texts_in_tables() -> Dictionary[String, String]:
	var out: Dictionary[String, String] = {}
	_gather(LISTS, true, "a list", out)
	for file: String in _scripts():
		var constants: Dictionary = (load(file) as Script).get_script_constant_map()
		for constant: String in constants:
			_gather(constants[constant], false, "%s, %s" % [file.get_file(), constant], out)
	return out


## a StringName in a table is an id, whatever its field is called.
static func _gather(value: Variant, shown: bool, where: String, out: Dictionary[String, String]) -> void:
	if value is Dictionary:
		for key: Variant in value:
			_gather(value[key], shown or String(str(key)) in SHOWN, where, out)
	elif value is Array or value is PackedStringArray:
		for entry: Variant in value:
			_gather(entry, shown, where, out)
	elif (value is String or value is StringName and where == "a list") and shown and _has_words(value) and value not in NOT_SHOWN:
		out[String(value)] = where


## something to read is left when what gets filled in is taken out.
static func _has_words(text: String) -> bool:
	var rest: String = _filled_in.sub(text, "", true)
	return RegEx.create_from_string("[a-z]{2}").search(rest) != null and not text.contains("://") and not text.begins_with("/")


# --- reading a catalogue --------------------------------------------------------------

## every text in it with its translation. the forms for one and for many are two.
static func _catalogue(language: String) -> Dictionary[String, String]:
	var translation: Translation = load(CATALOGUES[language])
	var out: Dictionary[String, String] = {}
	for text: String in translation.get_message_list():
		out[text] = translation.get_message(text)
	for file: String in _scripts():
		for found: RegExMatch in _one_and_many.search_all(FileAccess.get_file_as_string(file)):
			var one: String = found.get_string(1)
			var many: String = found.get_string(2)
			if out.has(one):
				out[one] = translation.get_plural_message(one, many, 1)
				out[many] = translation.get_plural_message(one, many, 2)
	return out


static func _places(text: String) -> PackedStringArray:
	var out: PackedStringArray = []
	for found: RegExMatch in _filled_in.search_all(text):
		out.append(found.get_string())
	return out
