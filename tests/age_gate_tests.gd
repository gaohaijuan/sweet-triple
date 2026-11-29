extends SceneTree
## The neutral age question before ads (13+ worldwide release): nothing of
## the ads SDK or Google's consent SDK starts until the player says 18 or
## older; younger players and anyone not asked yet get no consent request,
## no SDK start and no ad, and play on for free ("remove ads" still pays its
## rewards at once). The question has four equal choices and "prefer not to
## say" with no default and no close button (Android back = prefer not to
## say, which is kept like any answer: never asked again, no ads), keeps only
## the band on the device, comes at the first home
## visit or when the first level's win is left (never before level 1), never
## during "Preview purchases", and only where real ads could run. Old saves
## are asked once. Every text in all 17 languages.

const AdService = preload("res://scripts/services/ad_service.gd")
const DailyCoinAds = preload("res://scripts/services/daily_coin_ads.gd")
const Profile = preload("res://scripts/meta/profile.gd")
const Lang = preload("res://scripts/core/lang.gd")
const LANGS := ["zh", "zh_TW", "en", "de", "fr", "es_419", "it", "pt_BR", "ru", "tr", "id", "vi", "ja", "ko", "th", "hi", "ar"]
const TEXTS := ["选择年龄段", "为了给你合适的游戏体验,请选择你的年龄段。只保存在本机,不会上传。", "12 岁及以下", "13–15 岁", "16–17 岁", "18 岁及以上", "暂不回答"]
const BANDS := ["under_13", "13_15", "16_17", "18_plus", "unknown"]

## Real ads "could run" here; counts the adult starts instead of starting.
class GateAds extends AdService:
	var starts := 0
	func age_gate_applies() -> bool:
		return true
	func start_for_adult() -> void:
		starts += 1

class FakeBackend extends Node:
	signal rewarded_availability_changed
	var paused := false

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
	if pred.call(n):
		out.append(n)
	for c in n.get_children():
		out.append_array(_find(c, pred))
	return out

func _button(node: Node, word: String) -> BaseButton:
	var all := _find(node, func(n): return n is BaseButton and not n.is_queued_for_deletion() and n.get_children().any(func(c): return c is Label and c.text == word))
	return all[0] if not all.is_empty() else null

func _run() -> void:
	_decisions()
	_profile()
	_daily_coins()
	_languages()
	await _app()
	print("age_gate_tests: %d checks, %d failures" % [checks, failures.size()])
	for f in failures.slice(0, 30):
		print("FAIL ", f)
	quit(0 if failures.is_empty() else 1)

func _decisions() -> void:
	check(AdService.start_decision(false, true, true) == "off", "no plugin or not Android: no real ads at all")
	check(AdService.start_decision(true, false, true) == "off", "ads off in the build: none")
	check(AdService.start_decision(true, true, false) == "wait_age", "not 18+ (or not asked): nothing starts, the gate waits")
	check(AdService.start_decision(true, true, true) == "start", "18 or older: consent request and ads start")
	var ads := AdService.new()
	root.add_child(ads)
	ads.setup(true, true)
	check(ads.backend == null and not ads.age_gate_applies(), "a desktop run has no ads backend and no age gate")
	ads.start_for_adult()
	check(ads.backend == null, "and an adult answer starts nothing there")
	ads.queue_free()
	# A device where real ads could run, answered "prefer not to say".
	var gate := GateAds.new()
	root.add_child(gate)
	gate._can_start = true
	gate.note_answer("unknown")
	check(gate.backend == null and gate.starts == 0, "prefer not to say: no backend, no consent request")
	gate.queue_free()

func _profile() -> void:
	var economy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	var path := qa_root.path_join("age_profile.json")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	var p := Profile.new(economy, path)
	p.load_or_create(1796126400)
	check(p.data.age_band == "" and not p.ads_age_ok(), "a new save has no age answer and no ads")
	for band in BANDS:
		p.data.age_band = band
		check(p.ads_age_ok() == (band == "18_plus"), "%s: ads only for 18 or older" % band)
	p.data.age_band = "unknown"
	p.save()
	var again := Profile.new(economy, path)
	again.load_or_create(1796126400)
	check(again.data.age_band == "unknown" and not again.ads_age_ok(), "prefer not to say is kept on reload, with no ads")
	p.data.age_band = "16_17"
	p.save()
	var saved = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(saved.age_band == "16_17" and not saved.has("birthday") and not saved.has("age"), "only the band is saved")
	for old in [{"privacy_accepted": true, "unlocked": 12, "coins": 300}, {"privacy_accepted": true, "unlocked": 12, "age_band": "21"}, {"privacy_accepted": true, "age_band": 18}]:
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(JSON.stringify(old))
		f.close()
		var q := Profile.new(economy, path)
		q.load_or_create(1796126400)
		check(q.data.age_band == "" and not q.ads_age_ok(), "an old or odd save is asked again (%s)" % [old])

func _daily_coins() -> void:
	var economy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	var coins := DailyCoinAds.new()
	root.add_child(coins)
	var p := Profile.new(economy, qa_root.path_join("age_coins.json"))
	p.data = p._fresh(0)
	coins.setup(p, true, false)
	check(coins._backend == null, "the free-coin video has no backend before the answer")
	var b := FakeBackend.new()
	root.add_child(b)
	coins.paused = true
	coins.attach(b)
	check(coins._backend == b and b.paused, "an adult answer hands it the app's backend (in the current preview state)")
	coins.queue_free()
	b.queue_free()

func _languages() -> void:
	for lang in LANGS:
		var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/%s.json" % lang))
		for s in TEXTS:
			check(table.has(s), "%s: \"%s\" translated" % [lang, s])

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
	app.ads.queue_free()
	app.ads = GateAds.new()
	app.add_child(app.ads)
	return app

func _app() -> void:
	# An old save (tutorial done) is asked at the next home visit.
	var app = await _fixture("age_old", {"privacy_accepted": true, "tutorial_done": true, "unlocked": 12, "coins": 300})
	var offers_seen: Array = app.profile.data.offers_seen.duplicate()
	app.goto("home")
	await _frames(3)
	check(app.popups.open.size() == 1, "home opens the age question")
	var pop: Control = app.popups.open.back() if not app.popups.open.is_empty() else null
	if pop:
		var choices := _find(pop, func(n): return String(n.name).begins_with("Age_"))
		check(choices.map(func(n): return String(n.name).trim_prefix("Age_")) == BANDS, "four choices in age order, then prefer not to say (%s)" % [choices.map(func(n): return n.name)])
		var sizes := choices.map(func(n): return (n as Control).size)
		check(sizes.all(func(s): return s == sizes[0]), "all the same size and style: none stands out")
		var ys := choices.map(func(n): return (n as Control).global_position.y)
		check(ys[0] < ys[1] and ys[1] < ys[2] and ys[2] < ys[3] and ys[3] < ys[4], "listed top to bottom")
		check(_find(pop, func(n): return n is BaseButton and not String(n.name).begins_with("Age_")).is_empty(), "no close button: it ends with an answer")
		check(app.profile.data.offers_seen == offers_seen, "the pack's first showing waits")
		var minor: BaseButton = _named(pop, "Age_16_17")
		minor.pressed.emit()
		await _frames(2)
	check(app.popups.open.is_empty() and app.profile.data.age_band == "16_17", "16-17 is kept and the question closes")
	check(app.ads.starts == 0, "a 16-17 answer starts no consent request and no ads")
	var disk = JSON.parse_string(FileAccess.get_file_as_string(app.profile.path))
	check(disk.age_band == "16_17", "the answer is saved")
	app.goto("home")
	await _frames(3)
	check(app.popups.open.is_empty() and not app.age_question_due(), "asked once only")
	# Younger players play on for free; "remove ads" still pays at once.
	app.ads.queue_free()
	app.ads = AdService.new()
	app.add_child(app.ads)
	app.ads.setup(true, app.profile.ads_age_ok())
	app.ads.ads_removed = func(): return bool(app.profile.data.no_ads)
	check(app.ads.backend == null and not app.ads.can_offer_rewarded("booster"), "no ad offers for a younger player")
	app.profile.data.no_ads = true
	var paid := [false]
	app.ads.show_rewarded("booster", func(ok): paid[0] = ok)
	check(app.ads.can_offer_rewarded("booster") and paid[0], "bought \"remove ads\": rewards still paid at once, no video")
	app.queue_free()
	await _frames(3)

	# 18 or older starts the consent request and ads, right away.
	app = await _fixture("age_adult", {"privacy_accepted": true, "tutorial_done": true, "unlocked": 3})
	app.goto("home")
	await _frames(3)
	pop = app.popups.open.back() if not app.popups.open.is_empty() else null
	if pop:
		_named(pop, "Age_18_plus").pressed.emit()
		await _frames(2)
	check(app.profile.data.age_band == "18_plus" and app.ads.starts == 1, "18 or older starts consent and ads once")
	app.queue_free()
	await _frames(3)

	# No terms were ever agreed to (none are asked since 1.1.6): the age
	# question still comes first, before the consent request and any ad.
	app = await _fixture("age_no_terms", {"privacy_accepted": false, "tutorial_done": true, "unlocked": 3})
	check(app.age_question_due() and app.ads.starts == 0, "no terms agreed: the age question is due, nothing of the ads SDK has run")
	app.goto("home")
	await _frames(3)
	pop = app.popups.open.back() if not app.popups.open.is_empty() else null
	check(pop != null and _named(pop, "Age_18_plus") != null, "home asks the age question first")
	if pop and _named(pop, "Age_18_plus"):
		_named(pop, "Age_18_plus").pressed.emit()
		await _frames(2)
	check(app.profile.data.age_band == "18_plus" and app.ads.starts == 1, "then 18 or older starts consent and ads once")
	app.queue_free()
	await _frames(3)

	# "Prefer not to say": play on, no ads, never asked again (Redmi, 39).
	app = await _fixture("age_skip", {"privacy_accepted": true, "tutorial_done": true, "unlocked": 7, "coins": 300})
	app.goto("home")
	await _frames(3)
	pop = app.popups.open.back() if not app.popups.open.is_empty() else null
	check(pop != null and _button(pop, "暂不回答") != null, "prefer not to say is offered")
	if pop and _named(pop, "Age_unknown"):
		_named(pop, "Age_unknown").pressed.emit()
		await _frames(2)
	check(app.popups.open.is_empty() and app.profile.data.age_band == "unknown" and app.ads.starts == 0, "prefer not to say closes it, with no consent request and no ads")
	check(app.get_tree().quit_on_go_back, "back quits from home again afterwards, as before")
	app.goto("home")
	await _frames(3)
	check(app.popups.open.is_empty() and not app.age_question_due(), "home does not ask again")
	app.goto("game", {"level": 6})
	await _frames(3)
	check(app.page_name == "game", "levels play on")
	var skip_path: String = app.profile.path
	app.queue_free()
	await _frames(3)
	app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": skip_path, "lang": "zh", "page": "home"}
	root.add_child(app)
	await _frames(4)
	app.ads.queue_free()
	app.ads = GateAds.new()
	app.add_child(app.ads)
	app.goto("home")
	await _frames(3)
	check(app.profile.data.age_band == "unknown" and app.popups.open.is_empty() and not app.age_question_due(), "a restart does not ask again")
	app.queue_free()
	await _frames(3)

	# Android back on the question = prefer not to say (it used to quit).
	app = await _fixture("age_back", {"privacy_accepted": true, "tutorial_done": true, "unlocked": 4})
	app.goto("home")
	await _frames(3)
	check(app.popups.open.size() == 1 and not app.get_tree().quit_on_go_back, "back does not quit while the question is up")
	# Android's own order (Window, WINDOW_EVENT_GO_BACK_REQUEST): the back
	# notification to every node, then the root's go_back_requested, whose
	# engine handler quits right then if quit_on_go_back is on (Redmi, 40:
	# back answered and the game closed).
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	var quits_now: bool = app.get_tree().quit_on_go_back
	check(not quits_now, "Android path: still no quit when the engine looks, right after the back notification")
	if not quits_now:
		root.go_back_requested.emit()
	await _frames(2)
	check(app.popups.open.is_empty() and app.profile.data.age_band == "unknown" and app.ads.starts == 0, "back answers prefer not to say: closed, no ads")
	check(app.get_tree().quit_on_go_back and not app.popups.age_back.is_valid(), "back quits from home again afterwards")
	app._notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	check(app.profile.data.age_band == "unknown", "a second back changes nothing")
	# The 18+ choice by button: back is handed back after the frame too.
	app.queue_free()
	await _frames(3)
	app = await _fixture("age_back_adult", {"privacy_accepted": true, "tutorial_done": true, "unlocked": 4})
	app.goto("home")
	await _frames(3)
	pop = app.popups.open.back() if not app.popups.open.is_empty() else null
	if pop:
		_named(pop, "Age_18_plus").pressed.emit()
		check(not app.get_tree().quit_on_go_back, "answered by button: back still kept in the same frame")
		await _frames(2)
	check(app.get_tree().quit_on_go_back and app.profile.data.age_band == "18_plus", "then back quits from home as before")
	app.queue_free()
	await _frames(3)

	# A new player goes straight into level 1; the question comes as its win is left.
	app = await _fixture("age_new", {"privacy_accepted": true, "tutorial_done": false, "unlocked": 1})
	check(not app.age_question_due(), "not before the first level")
	app.goto("game", {"level": 0})
	await _frames(4)
	check(app.popups.open.is_empty(), "level 1 starts with no question")
	var view = app.page.view
	var guard := 0
	while not view.state.is_finished() and guard < 2000:
		guard += 1
		var id: int = view.state.solution[0]
		if view.state.tiles[id].place != "board":
			view.state.solution.remove_at(0)
			continue
		view.state.pick(id)
	view._show_win()
	await _frames(3)
	check(app.popups.open.size() == 1, "the usual win popup first")
	var next: BaseButton = _button(app.popups.open.back(), "下一关") if not app.popups.open.is_empty() else null
	check(next != null, "with Next")
	if next:
		next.pressed.emit()
		await _frames(3)
		pop = app.popups.open.back() if not app.popups.open.is_empty() else null
		check(pop != null and _named(pop, "Age_13_15") != null, "leaving the win asks the age question")
		if pop and _named(pop, "Age_13_15"):
			_named(pop, "Age_13_15").pressed.emit()
			await _frames(3)
			check(app.profile.data.age_band == "13_15" and app.ads.starts == 0, "13-15: no ads")
			check(app.popups.open.size() == 1 and _named(app.popups.open.back(), "Age_13_15") == null, "then level 2's start, as before")
	app.queue_free()
	await _frames(3)

	# A new player who prefers not to say goes on to level 2 the same way.
	app = await _fixture("age_new_skip", {"privacy_accepted": true, "tutorial_done": false, "unlocked": 1})
	app.goto("game", {"level": 0})
	await _frames(4)
	view = app.page.view
	guard = 0
	while not view.state.is_finished() and guard < 2000:
		guard += 1
		var id: int = view.state.solution[0]
		if view.state.tiles[id].place != "board":
			view.state.solution.remove_at(0)
			continue
		view.state.pick(id)
	view._show_win()
	await _frames(3)
	next = _button(app.popups.open.back(), "下一关") if not app.popups.open.is_empty() else null
	if next:
		next.pressed.emit()
		await _frames(3)
	pop = app.popups.open.back() if not app.popups.open.is_empty() else null
	check(pop != null and _named(pop, "Age_unknown") != null, "new player: the question after level 1's win")
	if pop and _named(pop, "Age_unknown"):
		_named(pop, "Age_unknown").pressed.emit()
		await _frames(3)
	check(app.profile.data.age_band == "unknown" and app.ads.starts == 0, "new player, prefer not to say: no ads")
	check(app.page_name == "game" and app.popups.open.size() == 1 and _named(app.popups.open.back(), "Age_unknown") == null, "and level 2's start follows")
	app.queue_free()
	await _frames(3)

	# Never during "Preview purchases"; never where real ads cannot run.
	app = await _fixture("age_preview", {"privacy_accepted": true, "tutorial_done": true})
	app.preview_active = true
	check(not app.age_question_due(), "not during the purchase preview")
	app.preview_active = false
	check(app.age_question_due(), "due again once it closes")
	app.ads.queue_free()
	app.ads = AdService.new()
	app.add_child(app.ads)
	app.ads.setup(true, false)
	check(not app.age_question_due(), "a build or device without real ads never asks")
	app.queue_free()
	await _frames(3)

	# Every language: the question reads in that language.
	app = await _fixture("age_lang", {"privacy_accepted": true, "tutorial_done": true})
	for lang in LANGS:
		app.set_language(lang)
		app.popups.close_all()
		app.popups.age_question(func(_b): pass)
		await _frames(2)
		pop = app.popups.open.back()
		var labels := _find(pop, func(n): return n is Label and n.visible and n.text != "")
		# A label shows its text through the translation table (its `text` stays the key).
		var raw := labels.filter(func(l): return Lang.looks_untranslated(TranslationServer.translate(l.text)))
		check(labels.size() >= 6 and raw.is_empty(), "%s: the question is translated (%s)" % [lang, raw.map(func(l): return TranslationServer.translate(l.text))])
		var panel: Control = pop.get_child(1)
		var r := Rect2(panel.global_position, panel.size)
		check(r.position.y >= 0 and r.end.y <= 1920, "%s: the question fits the screen (%s)" % [lang, r])
	app.set_language("zh")
	app.popups.close_all()
	await _frames(2)
	check(app.get_tree().quit_on_go_back and not app.popups.age_back.is_valid(), "asked again and again, then closed: back quits as before")
	app.queue_free()
	await _frames(3)

func _named(n: Node, node_name: String) -> Node:
	var all := _find(n, func(x): return x.name == node_name and not x.is_queued_for_deletion())
	return all[0] if not all.is_empty() else null
