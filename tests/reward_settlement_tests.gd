extends SceneTree

const Profile = preload("res://scripts/meta/profile.gd")
const Popups = preload("res://scripts/ui/popups.gd")
const AdService = preload("res://scripts/services/ad_service.gd")

class FakeAds extends RefCounted:
	var calls := 0
	var mode := "pending"
	var callback := Callable()
	func can_offer_rewarded(_placement := "") -> bool: return true
	func show_rewarded(_kind: String, done: Callable) -> void:
		calls += 1
		callback = done
		if mode == "success": done.call(true)
		elif mode == "failure": done.call(false)

class FakeSound extends RefCounted:
	func play(_kind: String) -> void: pass

class FakeApp extends RefCounted:
	var profile
	var ads: Variant = FakeAds.new()
	var sound := FakeSound.new()
	var popup_layer := Control.new()
	var levels := [{}, {}]
	var saves := 0
	func now() -> int: return 1800000000
	func save() -> void: saves += 1
	func toast(_text: String) -> void: pass
	func _init(economy: Dictionary) -> void:
		profile = Profile.new(economy, "user://reward-ui-test-unused.json")
		profile.data = profile._fresh(now())
		popup_layer.size = Vector2(1080, 1920)

var economy: Dictionary
var checks := 0
var failures: Array[String] = []
var report_path := ""

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--report="):
			report_path = argument.trim_prefix("--report=")
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures.append(label)

func _fixture() -> Dictionary:
	var app := FakeApp.new(economy)
	root.add_child(app.popup_layer)
	return {"app": app, "popups": Popups.new(app)}

func _button(node: Node, word: String) -> BaseButton:
	if node is BaseButton:
		for child in node.get_children():
			if child is Label and (child.text == word or (word == "双倍" and child.text.contains(word))): return node
	for child in node.get_children():
		var result := _button(child, word)
		if result != null: return result
	return null

func _dispose(fixture: Dictionary) -> void:
	fixture.app.ads.callback = Callable()
	fixture.popups.close_all()
	fixture.app.popup_layer.queue_free()
	fixture.clear()
	await process_frame

func _make_win(fixture: Dictionary) -> Dictionary:
	var amount: int = fixture.app.profile.record_win(1, 3)
	fixture.popups.win(0, 3, amount, func(): pass)
	return {"amount": amount, "balance": int(fixture.app.profile.data.coins), "button": _button(fixture.app.popup_layer, "双倍")}

func _make_chest(fixture: Dictionary) -> Dictionary:
	fixture.app.profile.record_win(1, 3)
	var reward: Dictionary = fixture.app.profile.claim_perfect_chest(1, "normal", [0])
	fixture.popups.reward(reward)
	return {"reward": reward, "balance": int(fixture.app.profile.data.coins), "boosters": fixture.app.profile.booster_count("undo"), "ad": _button(fixture.app.popup_layer, "双倍"), "claim": _button(fixture.app.popup_layer, "领取")}

func _run() -> void:
	load("res://scripts/core/lang.gd").use("zh")
	economy = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	var fixture := _fixture()
	var win := _make_win(fixture)
	fixture.app.ads.mode = "success"
	win.button.pressed.emit()
	win.button.pressed.emit()
	fixture.app.ads.callback.call(true)
	check(fixture.app.profile.data.coins == win.balance + win.amount, "win repeated press/duplicate callback adds exactly one original reward")
	check(fixture.app.ads.calls == 1 and fixture.app.saves == 1, "win success consumes offer once")
	await _dispose(fixture)

	fixture = _fixture()
	win = _make_win(fixture)
	win.button.pressed.emit()
	var failed_win: Callable = fixture.app.ads.callback
	failed_win.call(false)
	check(not win.button.disabled and fixture.app.profile.data.coins == win.balance, "failed win double gives no coins and allows retry")
	win.button.pressed.emit()
	failed_win.call(true)
	check(fixture.app.profile.data.coins == win.balance, "stale failed win callback cannot claim the retry")
	fixture.app.ads.callback.call(true)
	fixture.app.ads.callback.call(true)
	check(fixture.app.profile.data.coins == win.balance + win.amount and fixture.app.ads.calls == 2, "win retry can grant once after failure")
	await _dispose(fixture)

	fixture = _fixture()
	var chest := _make_chest(fixture)
	fixture.app.ads.mode = "success"
	chest.ad.pressed.emit()
	chest.ad.pressed.emit()
	fixture.app.ads.callback.call(true)
	check(fixture.app.profile.data.coins == chest.balance + int(chest.reward.coins), "chest repeated press/duplicate callback adds exactly one original coin reward")
	check(fixture.app.profile.booster_count("undo") == chest.boosters and chest.reward.boosters.is_empty(), "coin-only three-star reward stays booster-free after repeated completion")
	check(fixture.app.ads.calls == 1 and fixture.app.saves == 1, "chest success settles once")
	await _dispose(fixture)

	fixture = _fixture()
	chest = _make_chest(fixture)
	chest.ad.pressed.emit()
	var failed_chest: Callable = fixture.app.ads.callback
	chest.ad.pressed.emit()
	chest.claim.pressed.emit()
	check(fixture.app.ads.calls == 1 and fixture.app.saves == 0 and chest.ad.disabled and chest.claim.disabled, "pending chest ad blocks second ad request and manual claim")
	failed_chest.call(false)
	check(not chest.ad.disabled and not chest.claim.disabled and fixture.app.profile.data.coins == chest.balance, "failed chest ad restores both buttons without reward")
	chest.ad.pressed.emit()
	failed_chest.call(true)
	check(fixture.app.profile.data.coins == chest.balance, "stale failed chest callback cannot settle retry")
	fixture.app.ads.callback.call(true)
	fixture.app.ads.callback.call(true)
	check(fixture.app.profile.data.coins == chest.balance + int(chest.reward.coins) and fixture.app.saves == 1, "chest retry success adds original reward exactly once")
	await _dispose(fixture)

	fixture = _fixture()
	chest = _make_chest(fixture)
	chest.claim.pressed.emit()
	chest.claim.pressed.emit()
	chest.ad.pressed.emit()
	check(fixture.app.profile.data.coins == chest.balance and fixture.app.ads.calls == 0 and fixture.app.saves == 1, "manual claim settles once and cannot race a later stale ad click")
	await _dispose(fixture)

	fixture = _fixture()
	chest = _make_chest(fixture)
	chest.ad.pressed.emit()
	var abandoned: Callable = fixture.app.ads.callback
	abandoned.call(false)
	chest.claim.pressed.emit()
	abandoned.call(true)
	check(fixture.app.profile.data.coins == chest.balance and fixture.app.saves == 1, "manual claim after ad failure cannot receive a late reward")
	await _dispose(fixture)
	# Bought "remove ads": the real AdService grants at once, no video, and the
	# buttons read "free"; each offer still pays once, a new offer pays again.
	fixture = _fixture()
	var service := AdService.new()
	root.add_child(service)
	fixture.app.ads = service
	fixture.app.profile.data.no_ads = true
	var buyer_profile = fixture.app.profile
	service.ads_removed = func(): return bool(buyer_profile.data.no_ads)
	var finished: Array = []
	service.ad_finished.connect(func(placement, earned): finished.append([placement, earned]))
	win = _make_win(fixture)
	check(win.button != null and win.button.visible, "remove-ads buyer sees the win double offer with no ad SDK")
	var caption := ""
	for child in win.button.get_children():
		if child is Label:
			caption = child.text
	check(caption.begins_with("免费"), "remove-ads buyer's offer reads free, not watch ad")
	win.button.pressed.emit()
	win.button.pressed.emit()
	check(fixture.app.profile.data.coins == win.balance + win.amount and finished == [["win_double", true]], "remove-ads double pays once on a repeated press, without a video")
	fixture.popups.close_all()
	await process_frame
	win = _make_win(fixture)
	win.button.pressed.emit()
	check(fixture.app.profile.data.coins == win.balance + win.amount and finished.size() == 2, "a new win offers and pays a new free double")
	fixture.popups.close_all()
	await process_frame
	chest = _make_chest(fixture)
	chest.ad.pressed.emit()
	chest.ad.pressed.emit()
	chest.claim.pressed.emit()
	check(fixture.app.profile.data.coins == chest.balance + int(chest.reward.coins) and finished.size() == 3, "remove-ads chest double settles once")
	fixture.app.ads = FakeAds.new()
	await _dispose(fixture)
	service.queue_free()

	var report := {"checks": checks, "failures": failures.size(), "errors": failures, "environment": "Actual popup controls with Profile data and injected ad callbacks; no live ads, no real player save"}
	if report_path != "":
		var file := FileAccess.open(report_path, FileAccess.WRITE)
		file.store_string(JSON.stringify(report, "  "))
	print(JSON.stringify(report))
	quit(0 if failures.is_empty() else 1)
