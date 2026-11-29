extends SceneTree
## First launch: after the game's own terms, a new player goes straight into
## level 1's tutorial (hand on the board), with no home page or booster
## picker in between. Closing the game before winning it opens it again;
## once won, the game starts at home. A save from before this update never
## replays it. Actual App from the splash, saves in a dedicated --qa-root.

const Profile = preload("res://scripts/meta/profile.gd")

var checks := 0
var failures: Array[String] = []
var qa_root := ""
var pages: Array[String] = []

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

func _button(node: Node, word: String) -> BaseButton:
	if node.is_queued_for_deletion(): return null
	if node is BaseButton:
		for child in node.get_children():
			if child is Label and child.text == word: return node
	for child in node.get_children():
		var result := _button(child, word)
		if result != null: return result
	return null

## Starts the game from the splash on the save at `path`; every page it shows
## is noted in `pages`.
func _launch(path: String):
	pages.clear()
	var app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": path, "lang": "zh"}
	root.add_child(app)
	await process_frame
	var watch := func():
		if pages.is_empty() or pages.back() != app.page_name:
			pages.append(app.page_name)
	app.get_tree().process_frame.connect(watch)
	app.set_meta("watch", watch)
	await create_timer(1.8).timeout
	await _frames()
	return app

func _close(app) -> void:
	app.get_tree().process_frame.disconnect(app.get_meta("watch"))
	app.queue_free()
	await _frames()

func _solve(state) -> void:
	var guard := 0
	while not state.is_finished() and not state.solution.is_empty() and guard < 2000:
		guard += 1
		var id: int = state.solution[0]
		if state.tiles[id].place != "board":
			state.solution.remove_at(0)
			continue
		if not state.can_pick(id):
			return
		state.pick(id)

func _old_save(path: String, fields: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(fields))
	f.close()

func _run() -> void:
	# A new install: the terms, then level 1's tutorial at once.
	var path := qa_root.path_join("new-profile.json")
	var app = await _launch(path)
	check(not pages.has("home") and app.popups.open.is_empty(), "a new player sees no terms popup (1.1.6)")
	check(app.page_name == "game" and app.popups.open.is_empty(), "the game opens a level at once, no booster picker")
	await _frames(3)
	var view = app.page.view
	check(view.level_index == 0 and app.levels[0].get("tutorial", false), "it is level 1, the tutorial")
	check(is_instance_valid(view.hand), "the tutorial hand points at a tile")
	check(not pages.has("home") and not pages.has("map"), "no home page or map on the way")
	var economy: Dictionary = app.economy
	var items_as_new := true
	for k in economy.start_boosters:
		items_as_new = items_as_new and int(app.profile.data.boosters.get(k, -1)) == int(economy.start_boosters[k])
	check(app.profile.data.coins == int(economy.start_coins) and items_as_new and app.profile.lives(app.now()) == int(economy.lives.max), "the start costs nothing: coins, items and lives as new")
	# Nothing asked for at first launch, so nothing may be on disk yet.
	var first_text := FileAccess.get_file_as_string(path)
	var disk = JSON.parse_string(first_text) if first_text != "" else app.profile.data
	check(disk is Dictionary and not disk.tutorial_done and String(disk.stats_choice) == "" and String(disk.age_band) == "", "the tutorial not yet done; no statistics choice and no age answer made for the player")
	await _close(app)

	# Closed before winning: the next start goes straight back into it.
	app = await _launch(path)
	check(app.page_name == "game" and app.page.view.level_index == 0 and app.popups.open.is_empty(), "a restart before winning reopens the tutorial level")
	check(not pages.has("home"), "still without the home page")
	await _frames(3)
	check(is_instance_valid(app.page.view.hand), "hand and all")

	# Won: the normal flow from here on.
	view = app.page.view
	_solve(view.state)
	check(view.state.is_won(), "level 1 is won by its own moves")
	view._show_win()
	await _frames()
	disk = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(app.profile.data.tutorial_done and disk.tutorial_done and int(disk.unlocked) == 2, "winning it marks the tutorial done")
	check(app.popups.open.size() == 1, "the usual win popup follows")
	await _close(app)
	app = await _launch(path)
	check(app.page_name == "home", "after the tutorial the game starts at home")
	await _close(app)

	# Saves from before this update never replay it.
	var cases := [
		["old-level1", {"privacy_accepted": true, "unlocked": 1, "coins": 50}, "an old save still on level 1"],
		["old-level9", {"privacy_accepted": true, "unlocked": 9, "coins": 50, "stars": {"1": 3}}, "an old save further on"],
	]
	for c in cases:
		var p := qa_root.path_join(String(c[0]) + "-profile.json")
		_old_save(p, c[1])
		app = await _launch(p)
		check(app.page_name == "home" and not pages.has("game"), "%s starts at home" % c[2])
		check(app.profile.data.tutorial_done, "%s counts the tutorial as done" % c[2])
		await _close(app)
	var unagreed := qa_root.path_join("old-terms-profile.json")
	_old_save(unagreed, {"privacy_accepted": false, "unlocked": 1, "coins": 50})
	app = await _launch(unagreed)
	check(app.page_name == "home" and not _popup_titled(app, "温馨提示"), "an old save that never agreed goes home, with no terms popup")
	await _close(app)

	await _health_notice_checks()
	print(JSON.stringify({"checks": checks, "failures": failures.size(), "errors": failures}))
	quit(0 if failures.is_empty() else 1)

func _popup_titled(app, title: String) -> bool:
	for r in app.popups.open:
		if _labels(r, []).has(title): return true
	return false

func _labels(node: Node, out: Array) -> Array:
	if node is Label: out.append(node.text)
	for child in node.get_children(): _labels(child, out)
	return out

## The health notice (健康游戏忠告) on a cold start: only in the mainland
## edition. The global (Google Play / overseas) edition never shows it, in
## Chinese or English; its first-launch terms still come up (1.1.4).
func _health_notice_checks() -> void:
	for c in [["global", "zh"], ["global", "en"], ["cn", "zh"]]:
		var path := qa_root.path_join("notice-%s-%s.json" % c)
		var app = load("res://scenes/app.tscn").instantiate()
		app.debug_args = {"profile": path, "lang": c[1], "edition": c[0]}
		root.add_child(app)
		# The splash shows for its loading bar (1.2 s) before the game moves on.
		await _frames(3)
		var texts := _labels(app.page, [])
		var shown := false
		for t in texts:
			shown = shown or String(t).contains("健康游戏忠告") or String(t).contains("抵制不良游戏") or String(t).contains("适度游戏益脑")
		var what := "%s edition, %s cold start" % c
		check(app.page_name == "splash", "%s: the splash is up (%s)" % [what, app.page_name])
		check(shown == (c[0] == "cn"), "%s: health notice %s (%s)" % [what, "shown" if c[0] == "cn" else "absent", shown])
		check(app.popups.open.is_empty(), "%s: no first-launch terms popup" % what)
		app.queue_free()
		await _frames()
