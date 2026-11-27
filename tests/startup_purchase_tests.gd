extends SceneTree
## Orders found while the game starts (an item redeemed in the Play Store, say)
## are thanked on the first page after the splash (home, or level 1's tutorial
## for a new player): never over the first-launch welcome, never closed by the
## move there, once each. Actual App, splash and Popups; the
## billing delivery is called directly.

const Profile = preload("res://scripts/meta/profile.gd")
const Lang = preload("res://scripts/core/lang.gd")

const THANKS := "已开通永久免看广告"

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

func _count(node: Node, word: String) -> int:
	if node.is_queued_for_deletion(): return 0
	var n := 1 if node is Label and node.text == word else 0
	for child in node.get_children():
		n += _count(child, word)
	return n

func _pill(node: Node, word: String) -> BaseButton:
	if node.is_queued_for_deletion(): return null
	if node is BaseButton:
		for child in node.get_children():
			if child is Label and child.text == word: return node
	for child in node.get_children():
		var result := _pill(child, word)
		if result != null: return result
	return null

func _fixture(accepted: bool):
	var app = load("res://scenes/app.tscn").instantiate()
	# Never load the player save.
	app.debug_args = {"profile": qa_root.path_join("bootstrap-profile.json"), "page": "home"}
	root.add_child(app)
	await process_frame
	app.popups.close_all()
	app.profile = Profile.new(app.economy, qa_root.path_join("startup-profile-%s.json" % accepted))
	app.profile.data = app.profile._fresh(app.now())
	app.profile.data.privacy_accepted = accepted
	# A returning player has done the first-run tutorial.
	app.profile.data.tutorial_done = accepted
	app.profile.data.settings.lang = "zh"
	app.profile.data.settings.lang_chosen = true
	app.profile.data.settings.music = false
	app.profile.data.settings.sfx = false
	Lang.use("zh")
	app.apply_settings()
	app.goto("splash")
	return app

func _until(cond: Callable, frames := 600) -> bool:
	for i in frames:
		if cond.call(): return true
		await process_frame
	return cond.call()

func _run() -> void:
	# First launch: the order arrives during the splash, before the welcome.
	var app = await _fixture(false)
	app._purchase_delivered("no_ads", false)
	check(_count(app.popup_layer, THANKS) == 0, "no thanks over the splash")
	check(await _until(func(): return _pill(app.popup_layer, "同意并继续") != null), "the welcome still opens")
	check(_count(app.popup_layer, THANKS) == 0 and app.popups.open.size() == 1, "the welcome is shown alone")
	_pill(app.popup_layer, "同意并继续").pressed.emit()
	await process_frame
	check(app.page_name == "game" and _count(app.popup_layer, THANKS) == 1, "thanks appear once after the welcome, over the tutorial level")
	app.popups.close_all()
	app.goto("home")
	await process_frame
	check(_count(app.popup_layer, THANKS) == 0, "thanks are not repeated on the next home visit")
	app.queue_free()
	await process_frame

	# Returning player: the splash goes to home by itself; thanks survive it.
	app = await _fixture(true)
	app._purchase_delivered("no_ads", false)
	check(await _until(func(): return app.page_name == "home"), "splash moves on to home")
	await process_frame
	check(_count(app.popup_layer, THANKS) == 1, "thanks survive the move to home")
	app.popups.close_all()
	# During play the thanks still come at once, and restores stay quiet.
	app._purchase_delivered("no_ads", false)
	check(_count(app.popup_layer, THANKS) == 1, "a purchase on home is thanked at once")
	app.popups.close_all()
	app._purchase_delivered("no_ads", true)
	check(app.popups.open.is_empty(), "a restore shows no thanks")
	app.queue_free()
	await process_frame

	var report := {"checks": checks, "failures": failures.size(), "errors": failures}
	print(JSON.stringify(report))
	quit(0 if failures.is_empty() else 1)
