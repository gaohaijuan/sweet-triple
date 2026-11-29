extends SceneTree
## Play statistics (Firebase Analytics / GA4 since 1.1.5; GameAnalytics up to
## 1.1.4): their own optional switch on the first-launch popup (off by
## default, no extra popup) and in settings; "Agree and continue" alone agrees
## to the terms and the game plays the same. Collection starts only for a
## player who turned them on and said 18 or older (not for teens, "prefer not
## to say" or no answer); otherwise it is turned off explicitly at start, and
## off again at once when switched off. 0.9.8's single agreement counts for
## nothing; off is kept across restarts. Firebase's app instance ID is kept
## once collection ran, and an earlier GameAnalytics install ID found on the
## device stays too; both go with the contact mail for a deletion request,
## while a player who never sent anything gets none. Events use the agreed
## names (level_start, level_end with level_name and success, tutorial_begin /
## tutorial_complete, rewarded ad result and reward credited apart, no
## ad_impression); the age range is never sent.

const Analytics = preload("res://scripts/services/analytics.gd")
const Profile = preload("res://scripts/meta/profile.gd")
const Lang = preload("res://scripts/core/lang.gd")
const LANGS := ["zh", "zh_TW", "en", "de", "fr", "es_419", "it", "pt_BR", "ru", "tr", "id", "vi", "ja", "ko", "th", "hi", "ar"]
const TEXTS := ["允许统计游戏数据(可选)", "统计关卡、广告和购买结果及设备信息,用于改进游戏;不含姓名、联系方式和广告 ID。只对 18 岁及以上玩家生效,可随时在设置中更改。", "数据统计", "统计 ID", "旧统计 ID", "数据统计只对 18 岁及以上玩家生效"]
const AGE_WORDS := ["under_13", "13_15", "16_17", "18_plus", "unknown", "age"]

## Stands in for CandyAnalytics (the Firebase bridge): records every call, in order.
class FakeFirebase extends RefCounted:
	var calls: Array = []
	var id := "fb-instance-123"
	var running := false
	func start() -> bool:
		calls.append(["start"])
		running = true
		return true
	func stop() -> bool:
		calls.append(["stop"])
		running = false
		return true
	func logEvent(event_name: String, params: String) -> bool:
		# JSON numbers come back as floats; whole ones compare as ints.
		var parsed: Dictionary = JSON.parse_string(params)
		for k in parsed:
			if parsed[k] is float and parsed[k] == floorf(parsed[k]):
				parsed[k] = int(parsed[k])
		calls.append(["event", event_name, parsed])
		return running
	func appInstanceId() -> String: return id if running else ""
	func named(n: String) -> Array: return calls.filter(func(c): return c[0] == n)
	## Anything that collects or sends (a start or an event).
	func sent() -> Array: return calls.filter(func(c): return c[0] in ["start", "event"])
	func events() -> Array: return named("event").map(func(c): return c[1])
	func event(n: String) -> Array: return named("event").filter(func(c): return c[1] == n).map(func(c): return c[2])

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
	if FileAccess.file_exists("res://project.godot"):
		var project := FileAccess.get_file_as_string("res://project.godot")
		check(not project.contains("GameAnalytics") and not DirAccess.dir_exists_absolute("res://addons/GameAnalytics") and not FileAccess.file_exists("res://data/analytics.json"), "GameAnalytics is gone from the game: no plugin, no addon, no key file")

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
	var fb := FakeFirebase.new()
	var ids := []
	a.started.connect(func(id): ids.append(id))
	a.use_sdk(fb, "1.1.5", false)
	check(fb.calls == [["stop"]], "not allowed at start: collection is turned off explicitly, nothing else (%s)" % [fb.calls])
	a.level_start(3)
	a.level_complete(3, 2, 1, 500)
	a.rewarded("revive", true)
	a.purchase("coins_600", {})
	check(fb.sent().is_empty(), "not agreed: nothing is collected or sent (%s)" % [fb.calls])
	check(a.user_id() == "", "no statistics ID before it starts")
	a.allow(true)
	check(fb.calls.slice(1) == [["start"]], "allowed: collection starts once (consent, then collection, in the bridge)")
	check(ids == ["fb-instance-123"], "Firebase's app instance ID is handed over once started (%s)" % [ids])
	a.level_start(1, true)
	a.level_lost(1, "tray")
	a.level_revived(1)
	a.level_complete(1, 3, 2, 620)
	a.tutorial_complete()
	a.level_start(5)
	a.level_lost(5, "candle")
	a.level_fail(5)
	a.booster_used("shuffle", true)
	a.house_placed("sofa", "sofa_choco")
	a.rewarded("win_double", true)
	a.rewarded("revive", false)
	a.reward_granted("win_double")
	a.rewarded("booster", true, true)
	a.reward_granted("booster", true)
	a.purchase("coins_600", {})
	var names := fb.events()
	check(names == ["level_start", "tutorial_begin", "level_lost", "level_revive", "level_end", "tutorial_complete", "level_start", "level_lost", "level_end", "booster_use", "select_content", "rewarded_ad_complete", "rewarded_ad_skipped", "reward_granted", "reward_granted", "purchase_granted"], "events go out once allowed, under the agreed names (%s)" % [names])
	var ends := fb.event("level_end")
	check(ends.size() == 2 and ends[0] == {"level_name": "L001", "success": 1, "stars": 3, "boosters_used": 2, "coins": 620}, "a win: level_end with level_name and success 1 (%s)" % [ends])
	check(ends.size() == 2 and ends[1] == {"level_name": "L005", "success": 0, "reason": "candle"}, "a loss: level_end with success 0 and the reason (%s)" % [ends])
	check(fb.event("level_start") == [{"level_name": "L001"}, {"level_name": "L005"}], "level_start carries the level name")
	check(fb.event("tutorial_begin").size() == 1 and fb.event("tutorial_complete").size() == 1, "tutorial begin and complete once each")
	check(fb.event("rewarded_ad_complete") == [{"placement": "win_double"}] and fb.event("rewarded_ad_skipped") == [{"placement": "revive"}], "the ad's own result, apart from the reward")
	check(fb.event("reward_granted") == [{"placement": "win_double", "source": "ad"}, {"placement": "booster", "source": "ad_skip"}], "the reward credited, from an ad or Ad Skip (no ad event for Ad Skip)")
	check(not names.has("ad_impression"), "no ad_impression of our own (AdMob linked to Firebase logs it)")
	check(fb.event("booster_use") == [{"booster": "shuffle", "gifted": 1}], "booleans go as 1/0")
	check(a.user_id() == "fb-instance-123", "the statistics ID once started")
	var before := fb.calls.size()
	a.allow(false)
	check(fb.calls.slice(before) == [["stop"]], "switched off: collection stops at once")
	before = fb.calls.size()
	a.level_start(6)
	a.rewarded("win_double", true)
	a.reward_granted("win_double")
	check(fb.calls.size() == before, "switched off: no more events")
	a.allow(true)
	check(fb.calls.slice(before) == [["start"]], "switched on again: collection resumes")
	a.muted = true
	before = fb.calls.size()
	a.level_start(7)
	a.reward_granted("win_double")
	check(fb.calls.size() == before, "nothing from \"Preview purchases\"")
	a.muted = false
	var long := Analytics.clean({"a_very_long_parameter_name_that_goes_beyond_forty_chars": "x".repeat(150), "ok": true})
	check(String(long.keys()[0]).length() == 40 and String(long.values()[0]).length() == 100 and long.ok == 1, "GA4 limits: names to 40, values to 100, booleans 1/0")
	# The age range is never sent, in any call.
	var text := JSON.stringify(fb.calls)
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
	var ga := FakeFirebase.new()
	app.analytics.use_sdk(ga, "1.1.5", app.profile.analytics_ok())
	app.popups.privacy(func(): pass)
	await _frames(2)
	check(app.popups.open.size() == 1, "one first-launch popup")
	var pop: Control = app.popups.open.back()
	var choice := _toggle_named(app, "StatisticsChoiceToggle")
	check(choice != null and not choice.button_pressed, "the statistics switch is there, off")
	check(not _find(pop, func(n): return n is Label and n.text == TEXTS[1]).is_empty(), "it says what is counted, for 18 or older, changeable in settings")
	_pill(pop, "同意并继续").pressed.emit()
	await _frames(2)
	check(app.profile.data.privacy_accepted and app.profile.data.stats_choice == "declined" and ga.sent().is_empty(), "Agree with the switch off: terms only, nothing sent")
	app.profile.data.age_band = "18_plus"
	app.analytics.allow(app.profile.analytics_ok())
	check(ga.sent().is_empty(), "an adult who left it off: still nothing")
	app.queue_free()
	await _frames(3)

	# Switched on at first launch: nothing until the age answer, then adults only.
	for band in ["18_plus", "16_17", "13_15", "under_13", "unknown"]:
		app = await _fixture("stats_on_" + band, {})
		app.profile.data = app.profile._fresh(app.now())
		app.profile.data.tutorial_done = true
		ga = FakeFirebase.new()
		app.analytics.use_sdk(ga, "1.1.5", app.profile.analytics_ok())
		app.popups.privacy(func(): pass)
		await _frames(2)
		choice = _toggle_named(app, "StatisticsChoiceToggle")
		if choice:
			choice.button_pressed = true
		_pill(app.popups.open.back(), "同意并继续").pressed.emit()
		await _frames(2)
		check(app.profile.data.stats_choice == "granted" and ga.sent().is_empty(), "%s: switched on, but nothing before the age answer" % band)
		app.debug_args["age_gate"] = "1"
		app.ask_age()
		await _frames(2)
		pop = app.popups.open.back() if not app.popups.open.is_empty() else null
		var button: Node = _find(pop, func(n): return n.name == "Age_" + band).front() if pop and not _find(pop, func(n): return n.name == "Age_" + band).is_empty() else null
		if button:
			button.pressed.emit()
			await _frames(2)
		var inits: int = ga.named("start").size()
		check(inits == (1 if band == "18_plus" else 0), "%s: statistics %s after the age answer (%d starts)" % [band, "start" if band == "18_plus" else "stay off", inits])
		if band == "18_plus":
			await _frames(2)
			check(app.profile.data.firebase_id == "fb-instance-123", "Firebase's app instance ID is kept once statistics ran")
		app.queue_free()
		await _frames(3)

	# Settings: the switch, kept across restarts; the ID stays for deletion.
	app = await _fixture("stats_settings", {"privacy_accepted": true, "privacy_version": 3, "tutorial_done": true, "age_band": "18_plus", "stats_choice": "granted"})
	ga = FakeFirebase.new()
	app.analytics.use_sdk(ga, "1.1.5", app.profile.analytics_ok())
	check(ga.named("start").size() == 1, "granted and adult: statistics at start")
	app.popups.settings()
	await _frames(2)
	var toggle := _toggle_named(app, "StatisticsToggle")
	check(toggle != null and toggle.button_pressed, "settings show the statistics switch, on")
	if toggle:
		toggle.button_pressed = false
		await _frames(1)
		check(ga.calls.back() == ["stop"] and app.profile.data.stats_choice == "declined", "switching it off stops collection and is kept")
	app.popups.close_all()
	var kept_path: String = app.profile.path
	app.queue_free()
	await _frames(3)
	var disk = JSON.parse_string(FileAccess.get_file_as_string(kept_path))
	check(disk.stats_choice == "declined" and disk.firebase_id == "fb-instance-123", "off and the app instance ID are saved")
	app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": kept_path, "lang": "zh", "page": "map"}
	app.stored_stats_id = func(): return ""
	root.add_child(app)
	await _frames(3)
	ga = FakeFirebase.new()
	app.analytics.use_sdk(ga, "1.1.5", app.profile.analytics_ok())
	check(ga.calls == [["stop"]], "off survives a cold start: collection stays off (%s)" % [ga.calls])
	var opened := []
	app.popups.open_link = func(url: String): opened.append(url)
	app.popups.contact()
	await _frames(1)
	check(not _find(app.popup_layer, func(n): return n is Label and n.text.contains("fb-instance-123")).is_empty(), "statistics off: contact still shows the app instance ID")
	_pill(app.popup_layer, "发邮件").pressed.emit()
	check(opened.size() == 1 and opened[0].contains("fb-instance-123"), "and the mail carries it (%s)" % [opened])
	app.popups.close_all()
	app.queue_free()
	await _frames(3)

	# 0.9.8 sent statistics and they were turned off there: the ID the SDK left
	# on the device is found without starting it.
	app = await _fixture("stats_098", {"privacy_accepted": true, "privacy_version": 2, "analytics": false, "tutorial_done": true}, "ga-old-777")
	ga = FakeFirebase.new()
	app.analytics.use_sdk(ga, "1.1.5", app.profile.analytics_ok())
	check(ga.sent().is_empty() and app.profile.data.stats_id == "ga-old-777", "0.9.8 upgrade: the earlier install ID is kept, collection stays off")
	app.popups.contact()
	await _frames(1)
	check(not _find(app.popup_layer, func(n): return n is Label and n.text.contains("ga-old-777")).is_empty(), "and contact shows it")
	app.popups.close_all()
	# Firebase ran since: both IDs, the new one first, the GameAnalytics one as the earlier ID.
	app.profile.data.firebase_id = "fb-after-777"
	var mails := []
	app.popups.open_link = func(url: String): mails.append(url)
	app.popups.contact()
	await _frames(1)
	var texts: Array = _find(app.popup_layer, func(n): return n is Label).map(func(n): return n.text)
	check(texts.has(tr("统计 ID") + "\nfb-after-777") and texts.has(tr("旧统计 ID") + "\nga-old-777"), "contact shows the Firebase ID and the earlier GameAnalytics ID (%s)" % [texts.filter(func(t): return t.contains("ID"))])
	_pill(app.popup_layer, "发邮件").pressed.emit()
	check(mails.size() == 1 and mails[0].contains("fb-after-777") and mails[0].contains("ga-old-777"), "the mail carries both")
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
	ga = FakeFirebase.new()
	app.analytics.use_sdk(ga, "1.1.5", false)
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
