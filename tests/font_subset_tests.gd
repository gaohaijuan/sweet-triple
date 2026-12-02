extends SceneTree
## The Chinese game font is cut down to the Han characters the game writes
## (tools/subset_zh_font.py, 1.1.9 66). Every Han character in scripts/,
## scenes/ and data/ (all 17 languages' texts) must be in it, the full font
## must stay out of the export, and the cut font keeps the full font's other
## characters (Latin, Cyrillic, punctuation, currency signs).

const FONT := "res://assets/fonts/LXGW975YuanSC-700W.ttf"
var checks := 0
var failures: Array[String] = []

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok and failures.size() < 40:
		failures.append(what)

func _is_han(u: int) -> bool:
	return (u >= 0x3400 and u <= 0x4DBF) or (u >= 0x4E00 and u <= 0x9FFF) or (u >= 0xF900 and u <= 0xFAFF) or u >= 0x20000

func _files(dir: String, ext: String, out: Array[String]) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.get_extension() == ext:
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		_files(dir.path_join(sub), ext, out)

func _initialize() -> void:
	var font: FontFile = load(FONT)
	check(font != null, "game font loads")
	var bytes := FileAccess.get_file_as_bytes(FONT).size()
	check(bytes > 300_000 and bytes < 2_000_000, "cut font is ~1 MB, not the full 15 MB (%d bytes)" % bytes)
	check(not FileAccess.file_exists("res://assets/fonts/LXGW975YuanSC-700W.full.ttf"), "the full font is not under assets/")
	check(FileAccess.file_exists("res://tools/fonts_src/.gdignore"), "tools/fonts_src is ignored by Godot (never exported)")
	var files: Array[String] = []
	_files("res://scripts", "gd", files)
	_files("res://scenes", "tscn", files)
	_files("res://data", "json", files)
	var seen := {}
	for f in files:
		var text := FileAccess.get_file_as_string(f)
		for i in text.length():
			var u := text.unicode_at(i)
			if _is_han(u) and not seen.has(u):
				seen[u] = f
	check(seen.size() > 500, "Han characters found in the texts (%d)" % seen.size())
	for u in seen:
		check(font.has_char(u), "%s (U+%X, first in %s) is in the cut font" % [String.chr(u), u, seen[u]])
	# Characters text from outside the game can bring: Latin, accents,
	# Vietnamese, Cyrillic, Turkish, currency signs, full-width punctuation.
	for c in "AZaz09äöüßéèçñãõàìòùâêôûœ€£¥₫₹₺₽₩₱ÀĞğİıŞşđĐơưạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹАБВГДабвгдЁё，。！？：；（）、「」—…·×":
		check(font.has_char(c.unicode_at(0)), "%s kept in the cut font" % c)
	print("font_subset_tests: %d checks, %d failures" % [checks, failures.size()])
	for f in failures:
		print("FAIL: ", f)
	quit(0 if failures.is_empty() else 1)
