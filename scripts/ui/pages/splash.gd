extends Control
## Splash: the English logo (every language, 1.1.9 / 64), a loading bar with
## its percentage (and the health notice in the mainland edition), then level
## 1's tutorial for a new player, else home.
##
## The bar shows real work, both listed in data/warm.json (tools/warm_list.gd):
## the pictures the next page draws load on background threads, and the
## glyphs of its texts (this language, their sizes and outlines) are rendered
## on a worker thread; the bar and the percentage follow how much of both is
## done. Nothing waits at 99%: the page moves on as soon as everything is in.
## (1.1.9 on the Redmi: the Chinese home page took ~0.9 s to build because
## its glyphs were rendered then, with the bar frozen at 100%.) Android's own launch screen and
## window are this page's colour (export presets: splash_screen/*,
## screen/background_color; project: boot_splash/bg_color), so nothing else
## shows between the tap on the icon and this page.

const Kit = preload("res://scripts/ui/kit.gd")
const Common = preload("res://scripts/ui/pages/_common.gd")
const Lang = preload("res://scripts/core/lang.gd")
const Art = preload("res://scripts/game/art.gd")
const LOGO := preload("res://assets/ui/logo_en.png")

## Logo rect from mockup M1_A, kept inside the safe area with side margins.
const LOGO_RECT := Rect2(91, 199, 901, 563)
const SIDE_MARGIN := 48.0
const BAR_RECT := Rect2(34, 1594, 1012, 96)
const FILL_RECT := Rect2(56, 1615, 968, 54)
const FILL_MIN := 76.0
## The bar never runs ahead of the loading; it catches up at most this fast
## (share per second), so a quick load still reads as a filling bar.
const CATCH_UP := 2.5
const HOLD_FULL := 0.1

var app
var logo: TextureRect
var fill: Control
var percent: Label
var paths: Array[String] = []
var loaded := {}
var texts: Array = []
var glyphs_done := 0
var glyph_task := -1
var settled := false
var shown := 0.0
var peak := 0.0   # progress() so far: the figure only goes up
var done := false

func setup(owner_app, _args: Dictionary) -> void:
	app = owner_app
	Common.background(self, "splash_bg")
	_add_logo()
	Kit.nine(self, "loading_bar_bg", BAR_RECT, [41, 11, 41, 11], Color("#FFF1DC"), 96.0 / 57.0)
	fill = Kit.nine(self, "loading_bar_fill", FILL_RECT, [38, 10, 38, 10], Color("#F0508A"), 54.0 / 50.0)
	fill.size.x = FILL_MIN
	percent = Kit.label("0%", 48, Color.WHITE, Color("#C2306A"), 10)
	percent.name = "LoadingPercent"
	percent.position = BAR_RECT.position
	percent.size = BAR_RECT.size
	add_child(percent)
	# The health notice (健康游戏忠告) is a mainland China requirement: only the
	# mainland edition shows it. Google Play and overseas builds never do, in
	# Chinese either (1.1.4, producer).
	if app.mainland_edition() and Lang.is_zh():
		var lines := [
			"健康游戏忠告",
			"抵制不良游戏,拒绝盗版游戏。注意自我保护,谨防受骗上当。",
			"适度游戏益脑,沉迷游戏伤身。合理安排时间,享受健康生活。",
		]
		for i in range(lines.size()):
			var notice := Kit.label(lines[i], 30, Color("#F9E8DE"), Color("#8E2425"), 6)
			notice.position = Vector2(30, 1748 + i * 48)
			notice.size = Vector2(1020, 48)
			add_child(notice)
	paths = warm_paths(_next_page())
	for p in paths:
		if not Art.has_cached(p):
			ResourceLoader.load_threaded_request(p, "", true)
	texts = warm_texts(Lang.code, _next_page())
	if not texts.is_empty():
		var font := Lang.font()
		var k := _font_scale()
		glyph_task = WorkerThreadPool.add_task(func(): _render_glyphs(font, texts, k), false, "splash glyphs")
	_settle_texts.call_deferred()

## The first label of a script (the Chinese 第 N 关 plaque) entering the tree
## cost ~0.7 s once on the Redmi, even with its glyphs already rendered
## (1.1.9 65 QA timings: add_child 674-831 ms, the next labels 0 ms). The
## next page's texts are put in the tree here, invisible, two frames after
## this page first shows, so that one-time cost is paid while the pictures
## still load on their threads, not after the bar is full.
func _settle_texts() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	var made: Array[Label] = []
	for e in texts:
		var l := Kit.label(String(e[2]), int(e[0]), Kit.BROWN, Kit.CREAM, int(e[1]))
		l.modulate.a = 0.0
		l.size = Vector2(1080, int(e[0]) * 2)
		l.position = Vector2(0, 1920)
		add_child(l)
		made.append(l)
	if OS.has_feature("qa"):
		print("STARTUP settle texts=%d ms=%d" % [made.size(), Time.get_ticks_msec() - t0])
	await get_tree().process_frame
	for l in made:
		l.queue_free()
	settled = true

## The mainland edition keeps its own Chinese logo; every other build shows
## the approved English logo in all 17 languages.
func _add_logo() -> void:
	logo = TextureRect.new()
	logo.name = "SplashLogo"
	logo.texture = LOGO
	if OS.has_feature("cn") or app.build_on("zh_only"):
		var own := Kit.tex("logo")
		if own: logo.texture = own
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo.position = LOGO_RECT.position
	logo.size = LOGO_RECT.size
	add_child(logo)
	fit_logo(Kit.android_safe_area)

## Keeps the logo inside `safe` (design coordinates; empty = whole design)
## with SIDE_MARGIN on the left and right, shrinking it around its centre
## only when it would not fit.
func fit_logo(safe: Rect2) -> void:
	var area := safe if safe.has_area() else Rect2(0, -Kit.extra, 1080, 1920 + 2 * Kit.extra)
	var room := Rect2(area.position.x + SIDE_MARGIN, area.position.y + 24.0, area.size.x - 2 * SIDE_MARGIN, BAR_RECT.position.y - 40.0 - area.position.y - 24.0)
	var r := LOGO_RECT
	var k := minf(1.0, minf(room.size.x / r.size.x, room.size.y / r.size.y))
	var size := r.size * k
	var pos := r.get_center() - size / 2
	pos.x = clampf(pos.x, room.position.x, room.end.x - size.x)
	pos.y = clampf(pos.y, room.position.y, room.end.y - size.y)
	logo.position = pos
	logo.size = size

func _next_page() -> String:
	return "game" if not bool(app.profile.data.get("tutorial_done", true)) else "home"

## The pictures `page` draws first, from data/warm.json; missing files are left out.
static func warm_paths(page: String) -> Array[String]:
	var out: Array[String] = []
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://data/warm.json"))
	if data is Dictionary:
		for p in data.get(page, []):
			if ResourceLoader.exists(String(p)):
				out.append(String(p))
	return out

## [size, outline, text] the next page writes in `lang`, from data/warm.json.
static func warm_texts(lang: String, page: String) -> Array:
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://data/warm.json"))
	if data is Dictionary and data.get("glyphs", {}) is Dictionary:
		var by_lang = data.glyphs.get(lang, {})
		if by_lang is Dictionary:
			return by_lang.get(page, [])
	return []

## Screen pixels per design pixel: glyphs are rendered at the drawn size.
func _font_scale() -> float:
	var s := get_viewport().get_final_transform().get_scale().x if is_inside_tree() else 1.0
	return s if s > 0.0 else 1.0

## Worker thread: shapes each text with the page's font and renders every
## glyph at its size, and with its outline when it has one, into the font
## cache (the TextServer guards each font with its own lock).
func _render_glyphs(font: Font, list: Array, k: float) -> void:
	var ts := TextServerManager.get_primary_interface()
	for e in list:
		var size := maxi(1, roundi(float(e[0]) * k))
		var outline := roundi(float(e[1]) * k)
		var line := ts.create_shaped_text()
		ts.shaped_text_add_string(line, String(e[2]), font.get_rids(), size)
		ts.shaped_text_shape(line)
		for g in ts.shaped_text_get_glyphs(line):
			var rid: RID = g.get("font_rid", RID())
			var index := int(g.get("index", 0))
			if rid.is_valid() and index > 0:
				ts.font_render_glyph(rid, Vector2i(size, 0), index)
				if outline > 0:
					ts.font_render_glyph(rid, Vector2i(size, outline), index)
		ts.free_rid(line)
		glyphs_done += 1

## Share of the warm work done so far (0..1): pictures loaded (taken into
## Art's cache as they arrive) and texts whose glyphs are rendered.
func progress() -> float:
	var total := paths.size() + texts.size()
	if total == 0:
		return 1.0
	var sum := float(mini(glyphs_done, texts.size()))
	if not texts.is_empty() and not settled:
		sum -= 0.5   # 100% only once the next page's texts have been in the tree
	for p in paths:
		if loaded.has(p) or Art.has_cached(p):
			sum += 1.0
			continue
		var part := []
		match ResourceLoader.load_threaded_get_status(p, part):
			ResourceLoader.THREAD_LOAD_LOADED:
				Art.keep(p, ResourceLoader.load_threaded_get(p))
				loaded[p] = true
				sum += 1.0
			ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				sum += float(part[0]) if not part.is_empty() else 0.0
			_:
				loaded[p] = true   # failed or unknown: drawn later the usual way
				sum += 1.0
	if glyph_task >= 0 and glyphs_done >= texts.size() and WorkerThreadPool.is_task_completed(glyph_task):
		WorkerThreadPool.wait_for_task_completion(glyph_task)
		glyph_task = -1
	if glyph_task >= 0:
		sum = minf(sum, total - 0.5)   # 100% only once the worker has finished
	# Never backwards: a threaded load's own fraction can dip for a frame as it
	# changes state, which let the bar run a hair ahead of the figure.
	peak = maxf(peak, sum / total)
	return peak

func _process(delta: float) -> void:
	if done:
		return
	var real := progress()
	# A long first frame (start-up hitch) does not count as time spent filling.
	shown = minf(real, move_toward(shown, real, minf(delta, 0.05) * CATCH_UP))
	show_progress(shown)
	if real >= 1.0 and shown >= 1.0:
		done = true
		if OS.has_feature("qa"):
			print("STARTUP splash full at=%d pictures=%d texts=%d" % [Time.get_ticks_msec(), paths.size(), texts.size()])
		# 100% stays on screen for a beat before the next page.
		get_tree().create_timer(HOLD_FULL).timeout.connect(_loaded)

func show_progress(share: float) -> void:
	fill.size.x = lerpf(FILL_MIN, FILL_RECT.size.x, clampf(share, 0.0, 1.0))
	percent.text = "%d%%" % int(floorf(clampf(share, 0.0, 1.0) * 100.0 + 0.0001))

func _exit_tree() -> void:
	if glyph_task >= 0:
		WorkerThreadPool.wait_for_task_completion(glyph_task)
		glyph_task = -1

func _loaded() -> void:
	# An unreadable save is never written over without the player knowing.
	match app.profile.load_state:
		"unreadable":
			app.popups.save_unreadable(_after_save_check)
			return
		"restored":
			app.toast(tr("存档已损坏，已从最近的备份恢复"), true)
	_after_save_check()

## No first-launch terms popup (1.1.6, producer): the game starts at once.
## The privacy policy and terms stay one tap away in Settings; ad consent
## (UMP) and the age question come where ads first could run; statistics are
## the player's own switch in Settings, off by default.
func _after_save_check() -> void:
	_start()

## Until level 1 is won the game opens straight on it, tutorial hand and all
## (no home page, no booster picker); a restart picks it up again.
func _start() -> void:
	if not bool(app.profile.data.get("tutorial_done", true)):
		app.goto("game", {"level": 0})
	else:
		app.goto("home")
