extends RefCounted
## Game language. The game is written in Simplified Chinese; every other
## language is a table data/i18n/<code>.json mapping each Chinese string (as
## it appears in scripts and data, format strings included) to its
## translation. Labels translate their text on their own; composed strings
## go through tr()/Lang.t() before formatting. Art with words in it has a
## per-language twin (<name>_<code>.png), picked by Art.ui.

const LANGS := [
	["zh", "简体中文"], ["zh_TW", "繁體中文"], ["en", "English"],
	["es_419", "Español (Latinoamérica)"], ["pt_BR", "Português (Brasil)"],
	["ja", "日本語"], ["ko", "한국어"], ["fr", "Français"], ["de", "Deutsch"], ["id", "Bahasa Indonesia"], ["vi", "Tiếng Việt"],
	["ru", "Русский"], ["tr", "Türkçe"], ["it", "Italiano"],
	["th", "ไทย"], ["ar", "العربية"], ["hi", "हिन्दी"],
]
const DEFAULT := "en"
# Each script has its own bundled font. Digits and Latin letters always come
# from the game's rounded font (zh), so numbers look alike in every language
# (producer 2026-11-26: the Arabic coin balance was thinner, smaller and set
# lower than in the other languages). Arabic, Thai, Devanagari and Hangul are
# drawn from their own fonts behind it; Japanese keeps its own font first for
# its kanji forms, and its number-only texts take the game font (Kit.label).
const FONT_FILES := {
	"zh": "res://assets/fonts/LXGW975YuanSC-700W.ttf",
	"ja": "res://assets/fonts/MPLUSRounded1c-Bold.ttf",
	"ko": "res://assets/fonts/Jua-Regular.ttf",
	"th": "res://assets/fonts/NotoSansThaiLooped-Regular.ttf",
	"ar": "res://assets/fonts/NotoSansArabic-Regular.ttf",
	"hi": "res://assets/fonts/NotoSansDevanagari-Regular.ttf",
}

const COMPLEX_SCRIPTS := ["th", "ar", "hi"]
## Scripts drawn from their own font behind the game font.
const BEHIND_GAME_FONT := ["th", "ar", "hi", "ko"]
## The Thai, Arabic and Devanagari fonts are the Regular cuts: drawn a little
## bolder to stand beside the game font's 700 weight.
const EMBOLDEN := 0.8

static var code := ""
static var _fonts := {}
static var _own: Array[RegEx] = []     # this language's texts as patterns (checks)

## Map a system locale to an available catalogue.
static func system(locale := "") -> String:
	var tag := (OS.get_locale() if locale.is_empty() else locale).replace("-", "_").to_lower()
	var parts := tag.split("_", false)
	if parts.is_empty():
		return DEFAULT
	match parts[0]:
		"zh":
			return "zh_TW" if parts.has("hant") or parts.has("tw") or parts.has("hk") or parts.has("mo") else "zh"
		"es":
			return "es_419"
		"pt":
			return "pt_BR"
		"in":
			return "id"
		"ja", "ko", "fr", "de", "id", "vi", "ru", "tr", "it", "th", "ar", "hi":
			return parts[0]
		_:
			return DEFAULT

static func available() -> Array:
	return LANGS.filter(func(entry):
		var language: String = entry[0]
		if language in COMPLEX_SCRIPTS and not ResourceLoader.exists(FONT_FILES[language]):
			return false
		return language == "zh" or FileAccess.file_exists("res://data/i18n/%s.json" % language))

## Loads the tables once and switches to `lang`: "" follows the device,
## unknown codes fall back to the default.
static func use(lang: String) -> void:
	if code == "":
		for l in available():
			var path: String = "res://data/i18n/%s.json" % l[0]
			if not FileAccess.file_exists(path):
				continue
			var table = JSON.parse_string(FileAccess.get_file_as_string(path))
			if not table is Dictionary:
				continue
			var tr := Translation.new()
			tr.locale = l[0]
			for k in table:
				tr.add_message(k, table[k])
			TranslationServer.add_translation(tr)
	if lang == "":
		lang = system()
	code = lang if available().any(func(l): return l[0] == lang) else DEFAULT
	TranslationServer.set_locale(code)

## The game font for the current language (English uses the Chinese
## font's Latin letters, as before).
static func font() -> Font:
	return font_for(code)

static func font_for(language: String) -> Font:
	var c := language if language in FONT_FILES and ResourceLoader.exists(FONT_FILES[language]) else "zh"
	if not _fonts.has(c):
		var behind := c in BEHIND_GAME_FONT
		var f: FontFile = (load(FONT_FILES["zh" if behind else c]) as FontFile).duplicate()
		var rest: Array[Font] = []
		if behind:
			var own: FontFile = load(FONT_FILES[c])
			if c in COMPLEX_SCRIPTS:
				var bold := FontVariation.new()
				bold.base_font = own
				bold.variation_embolden = EMBOLDEN
				rest.append(bold)
			else:
				rest.append(own)
		for k in ["zh", "ja", "ko"]:
			if k != c and not (behind and k == "zh"):
				rest.append(load(FONT_FILES[k]))
		f.fallbacks = rest
		if c in COMPLEX_SCRIPTS:
			f.allow_system_fallback = false
		_fonts[c] = f
	return _fonts[c]

static func is_rtl() -> bool:
	return code == "ar"

static func t(s: String) -> String:
	return TranslationServer.translate(s)

## For screenshot checks: true when a shown text still reads as the Chinese
## source. Chinese characters give it away, except in Japanese, where kanji
## are fine when the text has kana or matches one of the Japanese texts.
static func looks_untranslated(shown: String) -> bool:
	if code in ["zh", "zh_TW"] or LANGS.any(func(l): return shown.contains(l[1])):
		return false
	if not RegEx.create_from_string("[\\x{4e00}-\\x{9fff}]").search(shown):
		return false
	if code != "ja":
		return true
	if RegEx.create_from_string("[\\x{3040}-\\x{30ff}]").search(shown):
		return false
	if _own.is_empty():
		var table = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/ja.json"))
		for k in table:
			var pat := "^" + RegEx.create_from_string("([\\\\^$.|?*+()\\[\\]{}])").sub(String(table[k]), "\\$1", true) + "$"
			pat = RegEx.create_from_string("%0?\\d?[ds]").sub(pat, ".+", true)
			_own.append(RegEx.create_from_string(pat))
	return not _own.any(func(r): return r.search(shown) != null)

static func is_zh() -> bool:
	return code == "zh"

static func name_of(lang: String) -> String:
	for l in LANGS:
		if l[0] == lang:
			return l[1]
	return lang
