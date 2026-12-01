extends SceneTree
## Mechanic introductions (data/level_plan.json "intro"): in every language
## no introduction is shrunk visibly below the subtitle size (1.1.9: the
## English Glass Domes text came out a size smaller than the others). The
## shrink is measured exactly as the game popup does it (game_view.gd
## _shrink_to_fit, on a label not yet in the tree; complex scripts use
## their own font and Kit's fit). Lines are the translation's own lines, or
## the popup's two balanced halves when a translation is one line.

const Lang = preload("res://scripts/core/lang.gd")
const GameView = preload("res://scripts/game/game_view.gd")

const WIDTH := 907.0 - 160.0   # layout.json panel_width minus the popup's side margins
const SIZE := 64                # layout.json text_styles.popup_subtitle.size

var checks := 0
var failures: Array[String] = []

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok: failures.append(what)

func _halves(text: String) -> PackedStringArray:
	if "\n" in text or not " " in text:
		return text.split("\n")
	var mid := text.length() / 2
	var best := -1
	for i in text.length():
		if text[i] == " " and (best < 0 or absi(i - mid) < absi(best - mid)):
			best = i
	return PackedStringArray([text.substr(0, best), text.substr(best + 1)])

func _initialize() -> void:
	var plan: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/level_plan.json"))
	var texts: Array = []
	for L in plan.levels:
		if L.has("intro"):
			texts.append([int(L.id), String(L.intro.text)])
	check(texts.size() == 9, "nine mechanic introductions")
	for f in DirAccess.get_files_at("res://data/i18n"):
		if not f.ends_with(".json"):
			continue
		var lang := f.trim_suffix(".json")
		var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/" + f))
		var probe := Label.new()
		var font: Font = Lang.font_for(lang) if lang in Lang.COMPLEX_SCRIPTS else probe.get_theme_font("font")
		probe.free()
		var scales: Array = []
		for t in texts:
			var shown := String(table.get(t[1], t[1])) if lang != "zh" else String(t[1])
			var lines := _halves(shown)
			if not lang in GameView.NO_WRAP_LANGS:
				lines = GameView.wrap_subtitle("\n".join(lines), font, SIZE, WIDTH, 5, shown)
			# A written line break is only crossed where the line before ends
			# a sentence (1.1.9: English Glass Domes read "taken Match").
			if not lang in GameView.NO_WRAP_LANGS:
				var written: Array = Array(shown.split("\n"))
				for line in lines:
					var inside: bool = written.any(func(w): return w.contains(line))
					var joined_ok := true
					for i in written.size() - 1:
						var w: String = written[i]
						if line.contains(w.get_slice(" ", w.get_slice_count(" ") - 1) + " " + String(written[i + 1]).get_slice(" ", 0)) and not (w.ends_with(".") or w.ends_with("!") or w.ends_with("?") or w.ends_with("。") or w.ends_with("！") or w.ends_with("、") or w.ends_with("।")):
							joined_ok = false
					check(inside or joined_ok, "%s level %d: \"%s\" runs two sentences together" % [lang, t[0], line])
			var widest := 0.0
			for line in lines:
				widest = maxf(widest, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE).x)
			var scale := minf(1.0, WIDTH / widest) if widest > 0 else 1.0
			scales.append([scale, "%s level %d drawn at %d%%: %s" % [lang, t[0], int(scale * 100), shown.replace("\n", " / ")]])
		# One size per language: all at (almost) full size, or all within 20
		# points of each other (Thai's lines stay as written and run a little
		# wide in every introduction alike).
		var lo := 1.0
		var hi := 0.0
		for sc in scales:
			lo = minf(lo, sc[0])
			hi = maxf(hi, sc[0])
		for sc in scales:
			check(sc[0] >= 0.95 or hi - lo <= 0.20, sc[1])
	for line in failures:
		printerr("FAIL: ", line)
	print("intro text: %d checks, %d failures" % [checks, failures.size()])
	quit(1 if failures.size() > 0 else 0)
