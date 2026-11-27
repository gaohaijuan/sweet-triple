extends SceneTree
## Play statistics (GameAnalytics, first release 0.9.8): nothing reaches the
## SDK before the player taps "Agree and continue" on the first-launch popup,
## which says so in every language (no extra popup); a save that agreed to an
## older policy sends nothing; the SDK starts with a random install ID and no
## automatic error reports; the settings switch stops and restarts sending;
## the player's age range is never sent; the statistics ID goes with the
## contact mail for a deletion request.

const Analytics = preload("res://scripts/services/analytics.gd")
const Profile = preload("res://scripts/meta/profile.gd")
const Lang = preload("res://scripts/core/lang.gd")
const LANGS := ["zh", "zh_TW", "en", "de", "fr", "es_419", "it", "pt_BR", "ru", "tr", "id", "vi", "ja", "ko", "th", "hi", "ar"]
const TEXTS := ["我们会统计关卡进度、广告和购买结果等游戏数据(随机 ID,不含姓名和联系方式),用于改进游戏;可在设置中关闭。", "数据统计", "统计 ID"]
const AGE_WORDS := ["under_13", "13_15", "16_17", "18_plus", "unknown", "age"]

## Records every call the game makes, in order.
class FakeGA extends RefCounted:
	var calls: Array = []
	func useRandomizedId(on: bool) -> void: calls.append(["useRandomizedId", on])
	func setEnabledErrorReporting(on: bool) -> void: calls.append(["setEnabledErrorReporting", on])
	func setEnabledInfoLog(on: bool) -> void: calls.append(["setEnabledInfoLog", on])
	func setEnabledVerboseLog(on: bool) -> void: calls.append(["setEnabledVerboseLog", on])
	func configureBuild(build: String) -> void: calls.append(["configureBuild", build])
	func init(game_key: String, secret_key: String) -> void: calls.append(["init", game_key, secret_key])
	func setEnabledEventSubmission(on: bool) -> void: calls.append(["setEnabledEventSubmission", on])
	func addProgressionEvent(status: String, p1: String, p2: String, p3: String, options: Dictionary) -> void: calls.append(["progression", status, p1, p2, p3, options])
	func addDesignEvent(event_id: String, options: Dictionary) -> void: calls.append(["design", event_id, options])
	func addAdEvent(action: String, kind: String, sdk: String, placement: String, options: Dictionary) -> void: calls.append(["ad", action, kind, sdk, placement, options])
	func addBusinessEvent(currency: String, amount: int, item_type: String, item_id: String, cart: String, options: Dictionary) -> void: calls.append(["business", currency, amount, item_type, item_id, cart, options])
	func getUserId() -> String: return "ga-user-123"
	func named(n: String) -> Array: return calls.filter(func(c): return c[0] == n)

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

func _find(n: Node, pred: Callable) -> Array:
	var out := []
	if n.is_queued_for_deletion():
		return out
	if pred.call(n):
		out.append(n)
	for c in n.get_children():
		out.append_array(_find(c, pred))
	return out

func _pill(node: Node, word: String) -> BaseButton:
	var all := _find(node, func(n): return n is BaseButton and n.get_children().any(func(c): return c is Label and c.text == word))
	return all[0] if not all.is_empty() else null

func _run() -> void:
	_languages()
	_profile()
	_service()
	await _app()
	print("analytics_tests: %d checks, %d failures" % [checks, failures.size()])
	for f in failures.slice(0, 30):
		print("FAIL ", f)
	quit(0 if failures.is_empty() else 1)

func _languages() -> void:
	for lang in LANGS:
		var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/%s.json" % lang))
		for s in TEXTS:
			check(table.has(s), "%s: \"%s\" translated" % [lang, s])
	var shipped: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/analytics.json"))
	var keys := [String(shipped.get("game_key", "")), String(shipped.get("secret_key", ""))]
	if FileAccess.file_exists("res://project.godot"):
		check(keys == ["", ""], "the repository keeps no GameAnalytics keys (the build copy gets them)")
	else:
		# Run on the scripts as exported: the store build carries its keys.
		check(keys.all(func(k): return k.length() >= 16), "the exported build carries both GameAnalytics keys")

func _profile() -> void:
	var economy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	var path := qa_root.path_join("stats_profile.json")
	var p := Profile.new(economy, path)
	p.data = p._fresh(0)
	check(not p.analytics_agreed() and not p.analytics_ok(), "a new save has agreed to nothing")
	p.agree_privacy()
	check(p.analytics_agreed() and p.analytics_ok() and int(p.data.privacy_version) == Profile.PRIVACY_VERSION, "Agree and continue agrees to the current policy")
	p.data.analytics = false
	check(not p.analytics_ok(), "the settings switch off: no statistics")
	# A save that agreed before 0.9.8 (internal testing) is not counted.
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"privacy_accepted": true, "tutorial_done": true, "unlocked": 9}))
	f.close()
	var old := Profile.new(economy, path)
	old.load_or_create(1796126400)
	check(old.data.privacy_accepted and not old.analytics_ok() and int(old.data.privacy_version) == 0, "an older agreement sends nothing")

func _service() -> void:
	var a := Analytics.new()
	root.add_child(a)
	var ga := FakeGA.new()
	a.use_sdk(ga, "0.9.8", "game-k", "secret-k", false)
	a.level_start(3)
	a.level_complete(3, 2, 1, 500)
	a.rewarded("revive", true)
	a.purchase("coins_small", {"price_currency_code": "USD", "price_amount_micros": 990000})
	check(ga.calls.is_empty(), "not agreed: the SDK is never touched, nothing is sent (%s)" % [ga.calls])
	check(a.user_id() == "", "no statistics ID before it starts")
	a.allow(true)
	var start: Array = ga.calls.map(func(c): return c[0])
	# QA builds first turn on the SDK's own logs (logcat evidence).
	var logs := ["setEnabledInfoLog", "setEnabledVerboseLog"] if OS.has_feature("qa") else []
	check(start == logs + ["useRandomizedId", "setEnabledErrorReporting", "configureBuild", "init"], "agreed: random ID, no error reports, then the build and init, in that order (%s)" % [start])
	check(ga.named("useRandomizedId") == [["useRandomizedId", true]] and ga.named("setEnabledErrorReporting") == [["setEnabledErrorReporting", false]], "random install ID on, automatic error reports off")
	check(ga.named("init") == [["init", "game-k", "secret-k"]] and ga.named("configureBuild") == [["configureBuild", "0.9.8"]], "init with the build's keys and version")
	a.level_start(4)
	a.level_complete(4, 3, 0, 620)
	a.level_fail(5)
	a.booster_used("shuffle", false)
	a.rewarded("double", true)
	a.purchase("coins_small", {"price_currency_code": "USD", "price_amount_micros": 990000})
	check(ga.named("progression").size() == 3 and ga.named("ad").size() == 2 and ga.named("business").size() == 1, "events go out once allowed")
	check(a.user_id() == "ga-user-123", "the statistics ID once started")
	var before := ga.calls.size()
	a.allow(false)
	check(ga.calls.slice(before).map(func(c): return c.slice(0, 2)) == [["setEnabledEventSubmission", false]], "switched off: sending stops at once")
	before = ga.calls.size()
	a.level_start(6)
	a.rewarded("double", true)
	check(ga.calls.size() == before, "switched off: no more events")
	a.allow(true)
	check(ga.calls.slice(before).map(func(c): return c.slice(0, 2)) == [["setEnabledEventSubmission", true]] and ga.named("init").size() == 1, "switched on again: sending resumes, no second init")
	a.muted = true
	before = ga.calls.size()
	a.level_start(7)
	check(ga.calls.size() == before, "nothing from \"Preview purchases\"")
	# The age range is never sent, in any call.
	var text := JSON.stringify(ga.calls)
	check(AGE_WORDS.all(func(w): return not text.contains(w)), "no age range in anything sent (%s)" % text.left(200))
	a.queue_free()

func _fixture(name: String, fields: Dictionary):
	var path := qa_root.path_join(name + ".json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(fields))
	f.close()
	var app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": path, "lang": "zh", "page": "map"}
	root.add_child(app)
	await _frames(3)
	app.set_process(false)
	app.popups.close_all()
	app.profile.data.settings.music = false
	app.profile.data.settings.sfx = false
	return app

func _app() -> void:
	# First launch: one popup, the statistics sentence inside it.
	var app = await _fixture("stats_new", {})
	app.profile.data = app.profile._fresh(app.now())
	var ga := FakeGA.new()
	app.analytics.use_sdk(ga, "0.9.8", "game-k", "secret-k", app.profile.analytics_ok())
	check(ga.calls.is_empty(), "before the first-launch popup: nothing")
	app.popups.privacy(func(): pass)
	await _frames(2)
	check(app.popups.open.size() == 1, "one first-launch popup")
	var pop: Control = app.popups.open.back()
	check(not _find(pop, func(n): return n is Label and n.text == TEXTS[0]).is_empty(), "the popup says what is collected and that settings can turn it off")
	_pill(pop, "不同意").pressed.emit()
	await _frames(1)
	check(ga.calls.is_empty() and not app.profile.data.privacy_accepted, "Decline: nothing sent")
	_pill(pop, "同意并继续").pressed.emit()
	await _frames(2)
	check(ga.named("init").size() == 1 and app.profile.analytics_ok(), "Agree and continue starts the statistics")
	var disk = JSON.parse_string(FileAccess.get_file_as_string(app.profile.path))
	check(int(disk.privacy_version) == Profile.PRIVACY_VERSION and bool(disk.privacy_accepted), "the agreement is saved with the policy version")

	# Settings: the switch, off and on, kept in the save.
	app.popups.settings()
	await _frames(2)
	var toggle: Button = _find(app.popup_layer, func(n): return n.name == "StatisticsToggle").front() if not _find(app.popup_layer, func(n): return n.name == "StatisticsToggle").is_empty() else null
	check(toggle != null and toggle.button_pressed, "settings show the statistics switch, on")
	if toggle:
		toggle.button_pressed = false
		await _frames(1)
		check(ga.named("setEnabledEventSubmission").back() == ["setEnabledEventSubmission", false] and not app.profile.data.analytics, "switching it off stops sending and is kept")
		disk = JSON.parse_string(FileAccess.get_file_as_string(app.profile.path))
		check(disk.analytics == false, "the off switch is saved")
		toggle.button_pressed = true
		await _frames(1)
		check(ga.named("setEnabledEventSubmission").back() == ["setEnabledEventSubmission", true] and app.profile.data.analytics, "switching it on resumes")
	app.popups.close_all()

	# Contact: the statistics ID is shown and goes with the mail.
	var opened := []
	app.popups.open_link = func(url: String): opened.append(url)
	app.popups.contact()
	await _frames(1)
	check(not _find(app.popup_layer, func(n): return n is Label and n.text.contains("ga-user-123")).is_empty(), "contact shows the statistics ID")
	_pill(app.popup_layer, "发邮件").pressed.emit()
	check(opened.size() == 1 and opened[0].begins_with("mailto:") and opened[0].contains("ga-user-123"), "the mail carries the statistics ID (%s)" % [opened])
	app.popups.close_all()

	# Every language: the popup and settings with the switch fit the screen.
	for lang in LANGS:
		app.set_language(lang)
		app.popups.close_all()
		app.popups.privacy(func(): pass)
		await _frames(2)
		pop = app.popups.open.back()
		var panel: Control = pop.get_child(1)
		var r := Rect2(panel.global_position, panel.size)
		check(r.position.y >= 0 and r.end.y <= 1920, "%s: the first-launch popup fits the screen (%s)" % [lang, r])
		var raw := _find(pop, func(n): return n is Label and n.visible and n.text != "" and Lang.looks_untranslated(TranslationServer.translate(n.text)))
		check(raw.is_empty(), "%s: the first-launch popup is translated (%s)" % [lang, raw.map(func(l): return TranslationServer.translate(l.text))])
		app.popups.close_all()
		app.popups.settings()
		await _frames(2)
		pop = app.popups.open.back()
		panel = pop.get_child(1)
		r = Rect2(panel.global_position, panel.size)
		check(r.position.y >= 0 and r.end.y <= 1920, "%s: settings with the switch fit the screen (%s)" % [lang, r])
		check(not _find(pop, func(n): return n.name == "StatisticsRow").is_empty(), "%s: settings show the switch" % lang)
	app.set_language("zh")
	app.popups.close_all()
	app.queue_free()
	await _frames(3)

	# A save that agreed before 0.9.8 sends nothing and shows no switch.
	app = await _fixture("stats_old", {"privacy_accepted": true, "tutorial_done": true, "unlocked": 9})
	ga = FakeGA.new()
	app.analytics.use_sdk(ga, "0.9.8", "game-k", "secret-k", app.profile.analytics_ok())
	app.goto("home")
	await _frames(3)
	check(ga.calls.is_empty(), "an older agreement: nothing sent")
	app.popups.close_all()
	app.popups.settings()
	await _frames(2)
	check(_find(app.popup_layer, func(n): return n.name == "StatisticsRow").is_empty(), "and no switch for it")
	app.popups.close_all()
	app.queue_free()
	await _frames(3)
