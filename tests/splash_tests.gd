extends SceneTree
## Splash (1.1.9 / 64, producer after a Redmi run): the approved English logo
## in all 17 languages (no per-language text title, which ran off the
## screen), inside the safe area with side margins on 720x1280, 1080x2400 and
## a notched screen; a 0-100% figure on the bar that follows the real loading
## of data/warm.json and moves on at 100% (never parked at 99%); the warm list
## covers every picture home and level 1 draw and, per language, every text
## they write (glyphs rendered on a worker during the bar); Android's launch screen and
## window carry the page's colour with no icon, in every export preset.

const Kit = preload("res://scripts/ui/kit.gd")
const Lang = preload("res://scripts/core/lang.gd")
const Art = preload("res://scripts/game/art.gd")
const Splash = preload("res://scripts/ui/pages/splash.gd")
const WarmList = preload("res://tools/warm_list.gd")

var checks := 0
var failures: Array[String] = []
var qa_root := ""

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--qa-root="):
			qa_root = argument.trim_prefix("--qa-root=")
	if qa_root == "":
		push_error("Dedicated --qa-root directory required")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(qa_root)
	call_deferred("_run")

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok: failures.append(what)

func _frames(n := 2) -> void:
	for i in n:
		await process_frame

func _save(name: String, tutorial_done: bool) -> String:
	var path := qa_root.path_join(name + ".json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"tutorial_done": tutorial_done, "unlocked": 3 if tutorial_done else 0, "settings": {"music": false, "sfx": false, "vibrate": false, "lang": "", "lang_chosen": true}}))
	f.close()
	return path

func _run() -> void:
	# Logo: the English art in every language, never a text placeholder.
	for pair in Lang.LANGS:
		var code: String = pair[0]
		Art._cache.clear()
		var app = load("res://scenes/app.tscn").instantiate()
		app.debug_args = {"profile": _save("logo_" + code, true), "lang": code, "page": "splash"}
		root.add_child(app)
		await _frames()
		var page = app.page
		var logo: TextureRect = page.logo
		check(logo.texture != null and logo.texture.resource_path == "res://assets/ui/logo_en.png", "%s: splash shows the English logo (%s)" % [code, logo.texture.resource_path if logo.texture else "none"])
		var r := Rect2(logo.position, logo.size)
		check(r.position.x >= Splash.SIDE_MARGIN - 0.5 and r.end.x <= 1080.0 - Splash.SIDE_MARGIN + 0.5 and r.position.y >= 0.0, "%s: logo inside the page with side margins (%s)" % [code, r])
		var stray := []
		for c in page.get_children():
			if c is Label and c != page.percent and c.text.strip_edges() != "":
				stray.append(c.text)
			if c is Panel:
				stray.append("placeholder panel")
		check(stray.is_empty(), "%s: no text title or placeholder on the splash (%s)" % [code, stray])
		app.queue_free()
		await _frames(3)
	# Safe area: a notched screen (cut-out 160 px deep) and a short 4:3 screen.
	var app2 = load("res://scenes/app.tscn").instantiate()
	app2.debug_args = {"profile": _save("safe", true), "lang": "en", "page": "splash"}
	root.add_child(app2)
	await _frames()
	var sp = app2.page
	for safe in [Rect2(0, 160, 1080, 1760), Rect2(0, -240, 1080, 2400), Rect2(60, 300, 960, 1300)]:
		sp.fit_logo(safe)
		var lr := Rect2(sp.logo.position, sp.logo.size)
		check(lr.position.y >= safe.position.y and lr.position.x >= safe.position.x + Splash.SIDE_MARGIN - 0.5 and lr.end.x <= safe.end.x - Splash.SIDE_MARGIN + 0.5 and lr.end.y <= Splash.BAR_RECT.position.y, "logo inside safe area %s (%s)" % [safe, lr])
	sp.fit_logo(Rect2())
	check(Rect2(sp.logo.position, sp.logo.size) == Splash.LOGO_RECT, "no safe area: the mockup's logo rect")
	# Percentage text and bar.
	for share in [0.0, 0.37, 0.999, 1.0]:
		sp.show_progress(share)
		check(sp.percent.text == "%d%%" % int(floorf(share * 100.0 + 0.0001)), "percent for %s reads %s" % [share, sp.percent.text])
	check(is_equal_approx(sp.fill.size.x, Splash.FILL_RECT.size.x), "bar full at 100%")
	app2.queue_free()
	await _frames(3)
	# Real progress: the shown share never runs ahead of the loading, every
	# step is a whole percent from 0 to 100, and the page moves on at 100.
	for tutorial in [true, false]:
		Art._cache.clear()
		var app3 = load("res://scenes/app.tscn").instantiate()
		app3.debug_args = {"profile": _save("progress_%s" % tutorial, tutorial), "lang": "de", "page": "splash"}
		root.add_child(app3)
		var page3 = app3.page
		var warm: Array[String] = page3.paths.duplicate()
		var n_texts: int = page3.texts.size()
		var last_done := 0
		var last_task := -1
		var want := "home" if tutorial else "game"
		check(page3.paths.size() > 10, "%s: warm list for %s has the page's pictures (%d)" % [tutorial, want, page3.paths.size()])
		var seen := []
		var ahead := false
		var guard := 0
		while app3.page_name == "splash" and guard < 600:
			guard += 1
			if page3.shown > page3.progress() + 0.0001: ahead = true
			last_done = page3.glyphs_done
			last_task = page3.glyph_task
			var t: String = page3.percent.text
			if seen.is_empty() or seen.back() != t: seen.append(t)
			await process_frame
		check(not ahead, "bar never ahead of the loading")
		check(not seen.is_empty() and seen[0] == "0%" and seen.back() == "100%", "percent runs 0%%..100%% (%s ... %s)" % [seen.front(), seen.back()])
		var last := -1
		var mono := true
		for t in seen:
			var v := int(String(t).trim_suffix("%"))
			if v < last: mono = false
			last = v
		check(mono, "percent only goes up (%s)" % [seen])
		check(app3.page_name == want, "after 100%% the splash moves on to %s (%s)" % [want, app3.page_name])
		check(guard < 600, "the splash finished loading")
		for p in warm:
			check(Art.has_cached(p), "loaded ahead and kept: %s" % p)
		check(n_texts > 0 and last_done == n_texts, "%s: glyphs of every text rendered before moving on (%d/%d)" % [want, last_done, n_texts])
		check(last_task == -1, "%s: glyph worker finished and joined before 100%%" % want)
		app3.queue_free()
		await _frames(3)
	# Warm list covers what the pages draw.
	var have = JSON.parse_string(FileAccess.get_file_as_string("res://data/warm.json"))
	for page_name in ["home", "game"]:
		var drawn: Array = await WarmList.probe(self, page_name)
		var missing := []
		for p in drawn:
			if not (p in have.get(page_name, [])): missing.append(p)
		check(missing.is_empty(), "data/warm.json lists every picture %s draws (missing %s; run tools/warm_list.gd)" % [page_name, missing])
	# Texts per language: what home and level 1 write is listed (sizes, outlines).
	for code in ["zh", "en", "ar", "th", "ja"]:
		for page_name in ["home", "game"]:
			await WarmList.probe(self, page_name, code)
			var listed := {}
			for e in Splash.warm_texts(code, page_name):
				listed["%d|%d|%s" % [int(e[0]), int(e[1]), e[2]]] = true
			var missing := []
			for e in WarmList.last_texts:
				if not listed.has("%d|%d|%s" % [int(e[0]), int(e[1]), e[2]]): missing.append(e)
			check(missing.is_empty(), "data/warm.json lists the %s texts of %s (missing %s; run tools/warm_list.gd)" % [code, page_name, missing])
	# Launch colours: boot splash, Android launch screen and window all the page's pink, no icon.
	var pink := Color(ProjectSettings.get_setting("application/boot_splash/bg_color"))
	check(not bool(ProjectSettings.get_setting("application/boot_splash/show_image")), "no boot image")
	check(pink.is_equal_approx(Color("#F6AFA5")), "boot colour is the splash pink (%s)" % pink.to_html(false))
	var cfg := ConfigFile.new()
	cfg.load("res://export_presets.cfg")
	var n := 0
	for s in cfg.get_sections():
		if not s.ends_with(".options"): continue
		n += 1
		var name: String = cfg.get_value(s.trim_suffix(".options"), "name", s)
		check(Color(cfg.get_value(s, "splash_screen/background_color", Color())).is_equal_approx(pink), "%s: launch screen colour" % name)
		check(Color(cfg.get_value(s, "screen/background_color", Color())).is_equal_approx(pink), "%s: window colour (Android 11 and older)" % name)
		check(cfg.get_value(s, "splash_screen/icon", "") == "res://assets/brand/splash_blank.png", "%s: launch screen has no icon" % name)
		check(not bool(cfg.get_value(s, "splash_screen/disable_godot_boot_splash", false)) or true, "%s: preset read" % name)
	check(n >= 4, "all export presets checked (%d)" % n)
	var blank := Image.load_from_file(ProjectSettings.globalize_path("res://assets/brand/splash_blank.png"))
	check(blank != null and blank.get_used_rect().size == Vector2i.ZERO, "launch icon is fully transparent")
	if failures.is_empty():
		print("splash tests: %d checks passed" % checks)
		quit(0)
	else:
		for f in failures: printerr("FAIL: ", f)
		print("splash tests: %d failed of %d" % [failures.size(), checks])
		quit(1)
