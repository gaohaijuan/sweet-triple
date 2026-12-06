extends SceneTree
## The seven rewarded offers, each through its real popup (the shop's daily
## coins through the app's DailyCoinAds task). A video that fails, repeats its
## result or is cut short by a restart pays nothing extra; Permanent Ad Skip
## pays at once with no video, once even for two taps in one frame, and still
## uses the daily tries; what was paid and used is still there after a restart.
## Actual App, Popups and saved Profile in a dedicated --qa-root; only the video
## result is injected.

const Profile = preload("res://scripts/meta/profile.gd")
const Lang = preload("res://scripts/core/lang.gd")
const DailyCoinAds = preload("res://scripts/services/daily_coin_ads.gd")

## Offer kind -> its caption while videos play.
const OFFERS := {
	"life": "看广告 +1 体力",
	"booster": "看广告 免费获得",
	"win_double": "看广告 双倍金币",
	"revive": "看广告复活",
	"checkin_double": "看广告 双倍领取",
	"chest_double": "看广告 双倍领取",
}

class ControlledAds extends Node:
	var busy := false
	var calls := 0
	var callback := Callable()
	func show_rewarded(_kind: String, done: Callable) -> void:
		calls += 1
		busy = true
		callback = func(ok: bool):
			busy = false
			done.call(ok)
	func can_offer_rewarded(_placement := "") -> bool: return true
	func show_interstitial(done: Callable) -> void: done.call()
	func privacy_options_required() -> bool: return false
	func show_privacy_options() -> void: pass

var checks := 0
var failures: Array[String] = []
var qa_root := ""
var fixture_index := 0
var revived := 0
var finished: Array = []
var videos: Array[Callable] = []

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

func _button(node: Node, word: String) -> BaseButton:
	if node.is_queued_for_deletion(): return null
	if node is BaseButton:
		for child in node.get_children():
			if child is Label and child.text == word: return node
	for child in node.get_children():
		var result := _button(child, word)
		if result != null: return result
	return null

## `skip`: the player owns Permanent Ad Skip and the real AdService runs with
## no ad SDK; otherwise every video waits for an injected result.
func _fixture(skip: bool):
	fixture_index += 1
	var app = load("res://scenes/app.tscn").instantiate()
	# Never load the player save.
	app.debug_args = {"profile": qa_root.path_join("bootstrap-profile.json"), "page": "home"}
	root.add_child(app)
	await process_frame
	app.popups.close_all()
	app.profile = Profile.new(app.economy, qa_root.path_join("offer-%d-profile.json" % fixture_index))
	app.profile.data = app.profile._fresh(app.now())
	app.profile.data.no_ads = skip
	app.profile.data.settings.lang = "zh"
	app.profile.data.settings.lang_chosen = true
	app.profile.data.settings.music = false
	app.profile.data.settings.sfx = false
	app.profile.ads_off = false
	Lang.use("zh")
	app.apply_settings()
	if skip:
		app.ads.ad_free = app.profile.ad_free
		finished.clear()
		app.ads.ad_finished.connect(func(placement: String, earned: bool): finished.append([placement, earned]))
	else:
		app.ads.queue_free()
		app.ads = ControlledAds.new()
		app.add_child(app.ads)
	videos.clear()
	app.daily_coins.setup(app.profile, true, false, Callable() if skip else func(done: Callable): videos.append(done))
	app.popups.close_all()
	return app

func _dispose(app) -> void:
	if app.ads is ControlledAds:
		app.ads.callback = Callable()
	videos.clear()
	app.popups.close_all()
	app.queue_free()
	await process_frame
	await process_frame

## Opens the offer's real popup (level `n` for the win and chest); returns how
## much its reward should raise `_value`.
func _open(app, kind: String, n: int) -> int:
	match kind:
		"life":
			app.profile.data.lives = 0
			app.profile.data.lives_at = app.now()
			app.popups.lives()
			return 1
		"booster":
			app.popups.booster_shortage("shuffle", func(): pass)
			return 1
		"win_double":
			var amount: int = app.profile.record_win(n, 3)
			app.popups.win(n - 1, 3, amount, func(): pass)
			return amount
		"revive":
			app.popups.lose(n - 1, "闯关失败", "", true, func(): revived += 1, func(_why: String): pass)
			return 1
		"checkin_double":
			app.popups.checkin()
			return 2 * int(app.economy.checkin[app.profile.checkin_today(app.now())].get("coins", 0))
		"chest_double":
			app.profile.record_win(n, 3)
			var r: Dictionary = app.profile.claim_perfect_chest(n, "normal", [0])
			app.popups.reward(r)
			return int(r.get("coins", 0))
	return 0

func _value(p, kind: String, now: int) -> int:
	match kind:
		"life": return p.lives(now)
		"booster": return p.booster_count("shuffle")
		"revive": return revived
	return int(p.data.coins)

## A revive is spent inside the level; only its used try is saved.
func _kept(p, kind: String, now: int, expected: int) -> bool:
	return kind == "revive" or _value(p, kind, now) == expected

func _reload(app):
	var p := Profile.new(app.economy, app.profile.path)
	p.load_or_create(app.now())
	return p

func _video_case(kind: String) -> void:
	var app = await _fixture(false)
	var gain := _open(app, kind, 1)
	app.save()
	var b := _button(app.popup_layer, OFFERS[kind])
	check(b != null and b.visible and not b.disabled, kind + ": the offer shows")
	if b == null:
		await _dispose(app)
		return
	var t: int = app.now()
	var left: int = app.profile.ads_left(kind, t)
	var before := _value(app.profile, kind, t)
	b.pressed.emit()
	b.pressed.emit()
	check(app.ads.calls == 1, kind + ": a second press while the video plays starts no second video")
	var disk = _reload(app)
	check(disk.ads_left(kind, t) == left and _kept(disk, kind, t, before), kind + ": a restart during the video loses nothing and uses no try")
	var failed: Callable = app.ads.callback
	failed.call(false)
	check(_value(app.profile, kind, t) == before and app.profile.ads_left(kind, t) == left and not b.disabled, kind + ": a failed or closed video pays nothing, uses no try and can be retried")
	b.pressed.emit()
	failed.call(true)
	check(app.ads.calls == 2 and _value(app.profile, kind, t) == before, kind + ": a late result from the failed video cannot pay the retry")
	app.ads.callback.call(true)
	app.ads.callback.call(true)
	check(_value(app.profile, kind, t) == before + gain and app.profile.ads_left(kind, t) == left - 1, kind + ": a finished video pays once and uses one try, even when its result repeats")
	var saved = _reload(app)
	check(saved.ads_left(kind, t) == left - 1 and _kept(saved, kind, t, before + gain), kind + ": after a restart the reward and the used try are both kept")
	await _dispose(app)

func _skip_case(kind: String) -> void:
	var app = await _fixture(true)
	var t: int = app.now()
	var limit := int(app.economy.ad_limits[kind])
	for i in limit:
		app.profile.note_ad(kind, t)
	_open(app, kind, 1)
	var caption: String = app.popups._ad_label(OFFERS[kind])
	var b := _button(app.popup_layer, caption)
	var before := _value(app.profile, kind, t)
	if b != null:
		b.pressed.emit()
	check(caption.begins_with("免费") and b != null and b.disabled and _value(app.profile, kind, t) == before and finished.is_empty(), kind + ": with today's tries used up, Permanent Ad Skip pays nothing more")
	app.popups.close_all()
	await process_frame
	app.profile.data.ads_today.counts[kind] = limit - 1
	var gain := _open(app, kind, 2)
	app.save()
	b = _button(app.popup_layer, caption)
	check(b != null and b.visible and not b.disabled, kind + ": Permanent Ad Skip shows a free offer without any ad SDK")
	if b == null:
		await _dispose(app)
		return
	before = _value(app.profile, kind, t)
	b.pressed.emit()
	check(_value(app.profile, kind, t) == before + gain and finished == [[kind, true]] and app.profile.ads_left(kind, t) == 0, kind + ": the free offer pays at once, with no video, and uses one of today's tries")
	await process_frame
	# Offers whose popup stays open (win, chest) must not pay a second time.
	if is_instance_valid(b):
		b.pressed.emit()
	check(_value(app.profile, kind, t) == before + gain and finished.size() == 1, kind + ": pressing the free offer again pays nothing more")
	var saved = _reload(app)
	check(saved.data.no_ads and saved.ads_left(kind, t) == 0 and _kept(saved, kind, t, before + gain), kind + ": after a restart Permanent Ad Skip, the reward and the used try are kept")
	if kind != "checkin_double":
		# A try left: two taps handled in one frame (a slow frame) pay once.
		app.popups.close_all()
		await process_frame
		app.profile.data.ads_today.counts[kind] = limit - 2
		gain = _open(app, kind, 3)
		b = _button(app.popup_layer, caption)
		before = _value(app.profile, kind, t)
		b.pressed.emit()
		b.pressed.emit()
		check(_value(app.profile, kind, t) == before + gain and finished.size() == 2 and app.profile.ads_left(kind, t) == 1, kind + ": two taps in the same frame pay once and use one try")
	await _dispose(app)

func _coin_video_case() -> void:
	var app = await _fixture(false)
	app.save()
	var task = app.daily_coins
	var day: String = task._day()
	var before: int = app.profile.data.coins
	var left: int = task.remaining()
	task.activate()
	task.activate()
	check(videos.size() == 1, "free_coins: a second press while the video plays starts no second video")
	var disk = _reload(app)
	check(disk.daily_coin_ads_left(day) == left and disk.data.coins == before, "free_coins: a restart during the video loses nothing and uses no try")
	var failed: Callable = videos[0]
	failed.call("failed")
	check(app.profile.data.coins == before and task.remaining() == left and task.state() == DailyCoinAds.State.READY, "free_coins: a failed video pays nothing, uses no try and can be retried")
	task.activate()
	failed.call("earned")
	check(videos.size() == 2 and app.profile.data.coins == before, "free_coins: a late result from the failed video cannot pay the retry")
	videos[1].call("earned")
	videos[1].call("earned")
	check(app.profile.data.coins == before + task.amount() and task.remaining() == left - 1, "free_coins: a finished video pays once and uses one try, even when its result repeats")
	var saved = _reload(app)
	check(saved.daily_coin_ads_left(day) == left - 1 and saved.data.coins == before + task.amount(), "free_coins: after a restart the coins and the used try are both kept")
	await _dispose(app)

func _coin_skip_case() -> void:
	var app = await _fixture(true)
	var task = app.daily_coins
	var day: String = task._day()
	var credited := [0]
	task.credited.connect(func(): credited[0] += 1)
	app.profile.data.daily_coin_ad = {"date": day, "count": task.limit()}
	var before: int = app.profile.data.coins
	task.activate()
	check(task.state() == DailyCoinAds.State.FULL and credited[0] == 0 and app.profile.data.coins == before, "free_coins: with today's tries used up, Permanent Ad Skip pays nothing more")
	app.profile.data.daily_coin_ad = {"date": day, "count": task.limit() - 1}
	app.save()
	check(task.state() == DailyCoinAds.State.READY, "free_coins: Permanent Ad Skip offers the coins without any ad SDK")
	task.activate()
	task.activate()
	check(credited[0] == 1 and app.profile.data.coins == before + task.amount() and task.state() == DailyCoinAds.State.FULL, "free_coins: the free coins pay once, with no video, and use the day's last try")
	var saved = _reload(app)
	check(saved.data.no_ads and saved.daily_coin_ads_left(day) == 0 and saved.data.coins == before + task.amount(), "free_coins: after a restart Permanent Ad Skip, the coins and the used try are kept")
	await _dispose(app)

func _find(node: Node, wanted: String) -> Node:
	if node.name == wanted and not node.is_queued_for_deletion(): return node
	for child in node.get_children():
		var r := _find(child, wanted)
		if r != null: return r
	return null

func _has_label(node: Node, text: String) -> bool:
	if node is Label and node.text == text and not node.is_queued_for_deletion(): return true
	for child in node.get_children():
		if _has_label(child, text): return true
	return false

## #7: the revive prompt names the action the revive really takes.
func _revive_text_case() -> void:
	var app = await _fixture(false)
	app.popups.lose(20, "蜡烛烧完了", "", true, func(): pass, func(_why: String): pass, false, true)
	check(_has_label(app.popup_layer, Lang.t("撤回上次未消除的拿取")) and not _has_label(app.popup_layer, Lang.t("移出 3 块甜点,继续挑战!")), "an undo revive says it takes back the last pick")
	app.popups.close_all()
	await process_frame
	app.popups.lose(20, "托盘满了", "", true, func(): pass, func(_why: String): pass)
	check(_has_label(app.popup_layer, Lang.t("移出 3 块甜点,继续挑战!")), "a move-out revive still says move out 3")
	await _dispose(app)

## The "+1 slot" card hint on the start prompt, and the in-game key's
## shortage prompt where watching an ad leads (#8).
func _slot_guide_case() -> void:
	var app = await _fixture(false)
	var before: int = app.profile.booster_count("extra_slot")
	app.popups.level_start(3)
	check(app.profile.booster_count("extra_slot") == before and _find(app.popup_layer, "CardHand") == null, "level 4's start prompt no longer gives a +1 slot (moved in-game)")
	app.popups.close_all()
	await process_frame
	app.profile.note_failure(12, "tray")
	app.popups.level_start(11)
	check(_find(app.popup_layer, "CardHand") != null, "after a full-tray loss the hand points at +1 slot")
	app.popups.close_all()
	await process_frame
	app.popups.booster_shortage("extra_slot", func(): pass)
	var ad := _button(app.popup_layer, app.popups._ad_label("看广告 免费获得"))
	var coin := _button(app.popup_layer, Lang.t("%d 金币购买") % int(app.economy.booster_price.extra_slot))
	check(ad != null and coin != null and ad.position.y < coin.position.y, "+1 slot shortage: watching an ad is the top button")
	await _dispose(app)

## Baseline 61/62: a beginner's first loss offers only the free revive; later
## the ad revive leads, above the coin revive.
func _free_revive_case() -> void:
	var app = await _fixture(false)
	var got := [0]
	app.popups.lose(2, "托盘满了", "", true, func(): got[0] += 1, func(_why: String): pass, true)
	var free := _button(app.popup_layer, Lang.t("免费复活"))
	check(free != null and _button(app.popup_layer, app.popups._ad_label(OFFERS.revive)) == null, "grace period: only the free revive is offered")
	if free != null:
		free.pressed.emit()
		check(got[0] == 1 and app.ads.calls == 0, "the free revive plays no video")
	app.popups.close_all()
	app.popups.lose(20, "托盘满了", "", true, func(): pass, func(_why: String): pass)
	var ad := _button(app.popup_layer, app.popups._ad_label(OFFERS.revive))
	var coin := _button(app.popup_layer, Lang.t("%d 金币复活") % int(app.economy.revive_price))
	check(ad != null and coin != null and ad.position.y < coin.position.y, "after the grace period the ad revive is the top button")
	app.popups.close_all()
	await process_frame
	for i in int(app.economy.ad_limits.revive):
		app.profile.note_ad("revive", app.now())
	app.popups.lose(20, "托盘满了", "", true, func(): pass, func(_why: String): pass)
	ad = _button(app.popup_layer, app.popups._ad_label(OFFERS.revive))
	coin = _button(app.popup_layer, Lang.t("%d 金币复活") % int(app.economy.revive_price))
	check(coin != null and (ad == null or coin.position.y < ad.position.y), "with today's ad tries used up the coin revive moves to the top")
	await _dispose(app)

func _run() -> void:
	for kind in OFFERS:
		await _video_case(kind)
		await _skip_case(kind)
	await _coin_video_case()
	await _coin_skip_case()
	await _free_revive_case()
	await _slot_guide_case()
	await _revive_text_case()
	var report := {"checks": checks, "failures": failures.size(), "errors": failures}
	print(JSON.stringify(report))
	quit(0 if failures.is_empty() else 1)
