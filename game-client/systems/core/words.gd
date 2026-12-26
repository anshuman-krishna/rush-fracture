class_name Words
extends RefCounted

# what the game says, in the player's language. english stands in the code and
# in the tables, and is the key to the other languages, which are in locale/.
#
# labels and buttons look their text up by themselves, and so do the widgets
# that draw their own. a sentence with something filled in is another matter:
# whoever builds it translates it first and fills it in after that.

## what each language calls itself. "" is the one the computer is set to
const LANGUAGES: Dictionary[String, String] = {"": "system", "en": "English", "fr": "français"}


static func speak(language: String) -> void:
	TranslationServer.set_locale(OS.get_locale() if language.is_empty() else language)


## what tr() is to a node, for static functions.
static func of(text: String) -> String:
	return TranslationServer.translate(text)


## 12.3, or 12,3 where that is how it is written.
static func decimal(value: float) -> String:
	return ("%.1f" % value).replace(".", TranslationServer.translate("."))


static func signed(value: float) -> String:
	return ("+" if value > 0.0 else "\u2212") + decimal(absf(value))


## like tr_n(), with the number filled in.
static func count(one: String, many: String, n: int) -> String:
	return TranslationServer.translate_plural(one, many, n) % n


## a name and what it means. french has a space before the colon.
static func about(what: String, text: String) -> String:
	return of("%s: %s") % [what, text]
