extends SceneTree
## Play statistics (GameAnalytics, 0.9.9): their own optional switch on the
## first-launch popup (off by default, no extra popup) and in settings;
## "Agree and continue" alone agrees to the terms and the game plays the same.
## The SDK starts only for a player who turned them on and said 18 or older
## (not for teens, "prefer not to say" or no answer), with its advertising-ID
## tracking off, a random install ID and no automatic error reports; 0.9.8's
## single agreement counts for nothing; off is kept across restarts; the
## install ID is kept once the SDK ran (or found where 0.9.8 left it) and goes
## with the contact mail for a deletion request, while a player who never
## sent anything gets none; the age range is never sent.

const Analytics = preload("res://scripts/services/analytics.gd")
const Profile = preload("res://scripts/meta/profile.gd")
const Lang = preload("res://scripts/core/lang.gd")
const LANGS := ["zh", "zh_TW", "en", "de", "fr", "es_419", "it", "pt_BR", "ru", "tr", "id", "vi", "ja", "ko", "th", "hi", "ar"]
const TEXTS := ["允许统计游戏数据(可选)", "统计关卡、广告和购买结果及设备信息,用于改进游戏;不含姓名、联系方式和广告 ID。只对 18 岁及以上玩家生效,可随时在设置中更改。", "数据统计", "统计 ID", "数据统计只对 18 岁及以上玩家生效"]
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
	check(p.data.stats_choice == "" and not p.analytics_ok(), "a new save has chosen nothing")
	p.agree_privacy(false)
	check(p.data.privacy_accepted and p.data.stats_choice == "declined" and not p.analytics_ok(), "agree to the terms only: no statistics")
	p.agree_privacy(true)
	check(p.data.stats_choice == "granted" and not p.analytics_ok(), "switched on but no age answer yet: none")
	for band in ["under_13", "13_15", "16_17", "unknown", ""]:
		p.data.age_band = band
		check(not p.analytics_ok(), "switched on, age %s: none" % (band if band != "" else "not answered"))
	p.data.age_band = "18_plus"
	check(p.analytics_ok(), "switched on and 18 or older: statistics")
	p.data.stats_choice = "declined"
	check(not p.analytics_ok(), "switched off again: none")
	# 0.9.8's single agreement (terms and statistics together) is no choice.
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"privacy_accepted": true, "privacy_version": 2, "analytics": true, "age_band": "18_plus", "tutorial_done": true}))
	f.close()
	var old := Profile.new(economy, path)
	old.load_or_create(1796126400)
	check(old.data.privacy_accepted and old.data.stats_choice == "" and not old.data.has("analytics") and not old.analytics_ok(), "0.9.8's agreement sends nothing")

func _service() -> void:
	var a := Analytics.new()
	root.add_child(a)
	var ga := FakeGA.new()
	var ids := []
	a.started.connect(func(id): ids.append(id))
	a.no_ad_id = func():
		ga.calls.append(["no_ad_id"])
		return true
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
	check(start == logs + ["no_ad_id", "useRandomizedId", "setEnabledErrorReporting", "configureBuild", "init"], "allowed: advertising-ID tracking off, random ID, no error reports, then the build and init, in that order (%s)" % [start])
	check(ids == ["ga-user-123"], "the install ID is handed over once started")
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

func _fixture(name: String, fields: Dictionary, stored_id := ""):
	var path := qa_root.path_join(name + ".json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(fields))
	f.close()
	var app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": path, "lang": "zh", "page": "map"}
	app.stored_stats_id = func(): return stored_id
	root.add_child(app)
	await _frames(3)
	app.set_process(false)
	app.popups.close_all()
	app.profile.data.settings.music = false
	app.profile.data.settings.sfx = false
	return app

func _toggle_named(app, node_name: String) -> Button:
	var all := _find(app.popup_layer, func(n): return n.name == node_name)
	return all[0] if not all.is_empty() else null

func _app() -> void:
	# First launch: the switch sits in the one popup, off; Agree alone plays on.
	var app = await _fixture("stats_new", {})
	app.profile.data = app.profile._fresh(app.now())
	var ga := FakeGA.new()
	app.analytics.no_ad_id = func(): return true
	app.analytics.use_sdk(ga, "0.9.9", "game-k", "secret-k", app.profile.analytics_ok())
	app.popups.privacy(func(): pass)
	await _frames(2)
	check(app.popups.open.size() == 1, "one first-launch popup")
	var pop: Control = app.popups.open.back()
	var choice := _toggle_named(app, "StatisticsChoiceToggle")
	check(choice != null and not choice.button_pressed, "the statistics switch is there, off")
	check(not _find(pop, func(n): return n is Label and n.text == TEXTS[1]).is_empty(), "it says what is counted, for 18 or older, changeable in settings")
	_pill(pop, "同意并继续").pressed.emit()
	await _frames(2)
	check(app.profile.data.privacy_accepted and app.profile.data.stats_choice == "declined" and ga.calls.is_empty(), "Agree with the switch off: terms only, nothing sent")
	app.profile.data.age_band = "18_plus"
	app.analytics.allow(app.profile.analytics_ok())
	check(ga.calls.is_empty(), "an adult who left it off: still nothing")
	app.queue_free()
	await _frames(3)

	# Switched on at first launch: nothing until the age answer, then adults only.
	for band in ["18_plus", "16_17", "13_15", "under_13", "unknown"]:
		app = await _fixture("stats_on_" + band, {})
		app.profile.data = app.profile._fresh(app.now())
		app.profile.data.tutorial_done = true
		ga = FakeGA.new()
		app.analytics.no_ad_id = func(): return true
		app.analytics.use_sdk(ga, "0.9.9", "game-k", "secret-k", app.profile.analytics_ok())
		app.popups.privacy(func(): pass)
		await _frames(2)
		choice = _toggle_named(app, "StatisticsChoiceToggle")
		if choice:
			choice.button_pressed = true
		_pill(app.popups.open.back(), "同意并继续").pressed.emit()
		await _frames(2)
		check(app.profile.data.stats_choice == "granted" and ga.calls.is_empty(), "%s: switched on, but nothing before the age answer" % band)
		app.debug_args["age_gate"] = "1"
		app.ask_age()
		await _frames(2)
		pop = app.popups.open.back() if not app.popups.open.is_empty() else null
		var button: Node = _find(pop, func(n): return n.name == "Age_" + band).front() if pop and not _find(pop, func(n): return n.name == "Age_" + band).is_empty() else null
		if button:
			button.pressed.emit()
			await _frames(2)
		var inits: int = ga.named("init").size()
		check(inits == (1 if band == "18_plus" else 0), "%s: statistics %s after the age answer (%d starts)" % [band, "start" if band == "18_plus" else "stay off", inits])
		if band == "18_plus":
			check(app.profile.data.stats_id == "ga-user-123", "the install ID is kept once statistics ran")
		app.queue_free()
		await _frames(3)

	# Settings: the switch, kept across restarts; the ID stays for deletion.
	app = await _fixture("stats_settings", {"privacy_accepted": true, "privacy_version": 3, "tutorial_done": true, "age_band": "18_plus", "stats_choice": "granted"})
	ga = FakeGA.new()
	app.analytics.no_ad_id = func(): return true
	app.analytics.use_sdk(ga, "0.9.9", "game-k", "secret-k", app.profile.analytics_ok())
	check(ga.named("init").size() == 1, "granted and adult: statistics at start")
	app.popups.settings()
	await _frames(2)
	var toggle := _toggle_named(app, "StatisticsToggle")
	check(toggle != null and toggle.button_pressed, "settings show the statistics switch, on")
	if toggle:
		toggle.button_pressed = false
		await _frames(1)
		check(ga.named("setEnabledEventSubmission").back() == ["setEnabledEventSubmission", false] and app.profile.data.stats_choice == "declined", "switching it off stops sending and is kept")
	app.popups.close_all()
	var kept_path: String = app.profile.path
	app.queue_free()
	await _frames(3)
	var disk = JSON.parse_string(FileAccess.get_file_as_string(kept_path))
	check(disk.stats_choice == "declined" and disk.stats_id == "ga-user-123", "off and the install ID are saved")
	app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": kept_path, "lang": "zh", "page": "map"}
	app.stored_stats_id = func(): return ""
	root.add_child(app)
	await _frames(3)
	ga = FakeGA.new()
	app.analytics.use_sdk(ga, "0.9.9", "game-k", "secret-k", app.profile.analytics_ok())
	check(ga.calls.is_empty(), "off survives a cold start: the SDK never starts")
	var opened := []
	app.popups.open_link = func(url: String): opened.append(url)
	app.popups.contact()
	await _frames(1)
	check(not _find(app.popup_layer, func(n): return n is Label and n.text.contains("ga-user-123")).is_empty(), "statistics off: contact still shows the install ID")
	_pill(app.popup_layer, "发邮件").pressed.emit()
	check(opened.size() == 1 and opened[0].contains("ga-user-123"), "and the mail carries it (%s)" % [opened])
	app.popups.close_all()
	app.queue_free()
	await _frames(3)

	# 0.9.8 sent statistics and they were turned off there: the ID the SDK left
	# on the device is found without starting it.
	app = await _fixture("stats_098", {"privacy_accepted": true, "privacy_version": 2, "analytics": false, "tutorial_done": true}, "ga-old-777")
	ga = FakeGA.new()
	app.analytics.use_sdk(ga, "0.9.9", "game-k", "secret-k", app.profile.analytics_ok())
	check(ga.calls.is_empty() and app.profile.data.stats_id == "ga-old-777", "0.9.8 upgrade: the earlier install ID is kept, the SDK stays off")
	app.popups.contact()
	await _frames(1)
	check(not _find(app.popup_layer, func(n): return n is Label and n.text.contains("ga-old-777")).is_empty(), "and contact shows it")
	app.popups.close_all()
	app.queue_free()
	await _frames(3)

	# Never sent anything: no ID is made up.
	app = await _fixture("stats_none", {"privacy_accepted": true, "privacy_version": 3, "stats_choice": "declined", "tutorial_done": true})
	app.popups.contact()
	await _frames(1)
	check(app.profile.data.stats_id == "" and _find(app.popup_layer, func(n): return n is Label and n.text.contains("ID")).is_empty(), "never sent: no statistics ID anywhere")
	app.popups.close_all()

	# Every language: the popup with its switch and settings fit the screen.
	ga = FakeGA.new()
	app.analytics.use_sdk(ga, "0.9.9", "game-k", "secret-k", false)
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
