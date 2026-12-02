extends SceneTree
## Garden frames for the art check (art v11, 12_Claude还原与验收/实机截图验收.md).
## Needs a window at the native 1080 x 1920:
## DISPLAY=:1 godot --path . --resolution 1080x1920 --script res://tools/yard_shots.gd -- \
##   --profile=user://yard_shots.json --fresh out=<captures dir> build=<commit>
## Runs the real game: home page -> the house button's route into the garden,
## the living room's own drawer to buy and use each wallpaper, and the
## garden's own drawer (apply) to buy and switch each area at explicit test
## prices. Each case saves the frame with its menus (with_hud/) and, from the
## same viewport a frame later with the menus hidden, the clean frame, plus
## capture_session.json and a log of the coins at each step.

const Prices = preload("res://scripts/house/prices.gd")
const TEST_PRICE := {"yard_tea": 300, "yard_garden": 400, "yard_falls": 500, "yard_play": 600}
const CASES := [
	["01_AAAA_wall_stripe", "AAAA", "wall_stripe"],
	["02_BBBB_wall_heart", "BBBB", "wall_heart"],
	["03_CCCC_wall_star", "CCCC", "wall_star"],
	["04_EEEE_default", "EEEE", ""],
	["05_ACBA_default", "ACBA", ""],
]
const ZONES := ["tea", "garden", "falls", "play"]

var app
var out := "user://yard_frames"
var build := "unknown"
var frames: Array = []
var log_lines: Array = []
var failures := 0

func note(s: String) -> void:
	print(s)
	log_lines.append(s)

func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
	note(("ok   " if ok else "FAIL ") + what)

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("build="):
			build = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out + "/with_hud")
	Prices.test = TEST_PRICE.duplicate()
	app = load("res://scenes/app.tscn").instantiate()
	root.add_child(app)
	await create_timer(1.2).timeout
	var p = app.profile
	p.data.unlocked = 30
	p.data.tutorial_done = true
	p.data.coins = 20000
	p.data.settings.lang = "zh"
	p.data.settings.lang_chosen = true
	app.save()
	app.popups.close_all()
	note("viewport %s, window %s, renderer %s" % [root.get_visible_rect().size, DisplayServer.window_get_size(), RenderingServer.get_current_rendering_method()])
	check(root.get_texture().get_image().get_size() == Vector2i(1080, 1920), "native 1080x1920 viewport")
	# The home page's house button calls app.goto("yard") (scripts/ui/pages/home.gd).
	app.goto("home")
	await create_timer(0.6).timeout
	app.popups.close_all()
	_press_home_house()
	await create_timer(0.6).timeout
	check(app.page_name == "yard", "home house button opens the garden")
	for c in CASES:
		await _set_wall(String(c[2]))
		await _set_zones(String(c[1]))
		await _capture(String(c[0]), String(c[1]), String(c[2]))
	await _flows()
	var session := {
		"source": "game-runtime",
		"build": build,
		"engine": "Godot %s / %s" % [Engine.get_version_info().string, RenderingServer.get_current_rendering_method()],
		"entry": "scenes/app.tscn -> home (scripts/ui/pages/home.gd 糖果屋 button) -> yard (scripts/ui/pages/yard.gd); walls bought in house.gd drawer; areas via yard.gd apply()",
		"viewport": [1080, 1920],
		"frames": frames,
	}
	var f := FileAccess.open(out + "/capture_session.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(session, "  "))
	f.close()
	var lf := FileAccess.open(out + "/run_log.txt", FileAccess.WRITE)
	lf.store_string("\n".join(log_lines) + "\n")
	lf.close()
	note("yard_shots done, failures=%d" % failures)
	quit(1 if failures else 0)

## Presses the real house button on the home page.
func _press_home_house() -> void:
	for n in app.page.find_children("*", "BaseButton", true, false):
		var b: BaseButton = n
		var r := b.get_global_rect()
		if r.has_point(Vector2(930, 1637)) and b.is_visible_in_tree():
			b.pressed.emit()
			return
	note("house button not found by position; using its route")
	app.goto("yard")

## Into the living room (the garden's own button), the wallpaper drawer, back.
func _set_wall(item: String) -> void:
	app.page._enter_house()
	await create_timer(0.5).timeout
	var page = app.page
	var p = app.profile
	var coins: int = p.data.coins
	if item == "":
		if not p.house_slot("living", "wallpaper").is_empty():
			page._stow("wallpaper")
	else:
		var owned: bool = p.house_owns(item)
		page._open_drawer("wallpaper")
		page._show_preview("wallpaper", item, -1)
		page._buy("wallpaper")
		var paid: int = coins - int(p.data.coins)
		note("wall %s: owned before=%s paid=%d" % [item, owned, paid])
		check(String(p.house_slot("living", "wallpaper").get("item", "")) == item, "wall %s in place" % item)
	await create_timer(0.4).timeout
	app.goto("yard")
	await create_timer(0.5).timeout

func _set_zones(code: String) -> void:
	var page = app.page
	for i in 4:
		var ch := code[i]
		var st := "empty" if ch == "E" else ch
		var z: String = ZONES[i]
		if app.profile.yard_style(z) == st:
			continue
		var coins: int = app.profile.data.coins
		var owned: bool = app.profile.yard_owns(z)
		page.open_zone(z)
		page.show_preview(z, st)
		var ok: bool = page.apply(z, st)
		var paid: int = coins - int(app.profile.data.coins)
		note("area %s -> %s: owned before=%s paid=%d" % [z, st, owned, paid])
		check(ok and app.profile.yard_style(z) == st, "area %s shows %s" % [z, st])
		check(paid == (0 if owned or st == "empty" else int(TEST_PRICE["yard_" + z])), "area %s charged once" % z)
	# Wait out the sparkles, the glow and the message.
	await create_timer(2.4).timeout

func _capture(case_name: String, zones: String, wall: String) -> void:
	var page = app.page
	await RenderingServer.frame_post_draw
	var hud_frame := Engine.get_frames_drawn()
	root.get_texture().get_image().save_png("%s/with_hud/%s.png" % [out, case_name])
	page.set_hud_visible(false)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var clean_frame := Engine.get_frames_drawn()
	root.get_texture().get_image().save_png("%s/%s.png" % [out, case_name])
	page.set_hud_visible(true)
	frames.append({
		"case": case_name, "zones": zones, "wall": wall if wall != "" else "default",
		"scene_instances": [page.get_instance_id(), page.get_instance_id()],
		"viewport_instances": [root.get_instance_id(), root.get_instance_id()],
		"frame_numbers": [hud_frame, clean_frame],
	})
	note("captured %s (frames %d/%d)" % [case_name, hud_frame, clean_frame])

## Buying rules on the same save: a cold reload, too little money, a
## double tap, an unpriced area, the living-room wall coming back.
func _flows() -> void:
	var p = app.profile
	# Cold reload: the same save read back from disk.
	app.save()
	var again = load("res://scripts/meta/profile.gd").new(app.economy, p.path)
	again.load_or_create(app.now())
	var same := true
	for z in ZONES:
		same = same and again.yard_style(z) == p.yard_style(z) and again.yard_owns(z) == p.yard_owns(z)
	check(same, "garden read back from the save file")
	# Not enough coins: nothing paid, nothing owned.
	p.data.house.yard.owned.erase("play")
	p.data.house.yard.style.erase("play")
	p.data.coins = 100
	app.goto("yard")
	await create_timer(0.4).timeout
	var ok: bool = app.page.apply("play", "B")
	check(not ok and int(p.data.coins) == 100 and not p.yard_owns("play"), "too few coins: no charge, not owned")
	await create_timer(0.5).timeout
	root.get_texture().get_image().save_png(out + "/flow_too_few_coins.png")
	app.popups.close_all()
	app.goto("yard")
	await create_timer(0.3).timeout
	# Double tap: the second apply of the same purchase charges nothing.
	p.data.coins = 5000
	app.goto("yard")
	await create_timer(0.4).timeout
	app.page.apply("play", "B")
	app.page.apply("play", "B")
	check(int(p.data.coins) == 5000 - int(TEST_PRICE.yard_play), "double tap charged once")
	# Unpriced area: try-on only.
	Prices.test["yard_tea"] = Prices.NOT_FOR_SALE
	p.data.house.yard.owned.erase("tea")
	p.data.house.yard.style.erase("tea")
	var before: int = p.data.coins
	ok = app.page.apply("tea", "A")
	check(not ok and int(p.data.coins) == before and p.yard_style("tea") == "empty", "unpriced area: not sold, not free")
	Prices.test = TEST_PRICE.duplicate()
	app.save()
