extends SceneTree
## Google Play store build ads: production ids only in the store config,
## rewarded-only start, no interstitial, one reward per completed view and
## none on cancel or failure. Runs headless with injected SDK callbacks; the
## store feature tag is simulated with AdService.store.

const AdService = preload("res://scripts/services/ad_service.gd")
const AdMobBackend = preload("res://scripts/services/admob_backend.gd")
const DailyCoinAds = preload("res://scripts/services/daily_coin_ads.gd")

const APP_ID := "ca-app-pub-9619339310682073~9949029160"
const REWARDED := "ca-app-pub-9619339310682073/6117595368"
const TEST_PUBLISHER := "ca-app-pub-3940256099942544"

class FakeRewardedAd extends RewardedAd:
	var shows := 0
	var reward_listener: OnUserEarnedRewardListener

	func _init(uid: int) -> void:
		super(uid)

	func register_callbacks() -> void:
		pass

	func show(listener := OnUserEarnedRewardListener.new()) -> void:
		shows += 1
		reward_listener = listener

	func destroy() -> void:
		full_screen_content_callback = FullScreenContentCallback.new()

## Records how AdService starts its backend and whether it asks for interstitials.
class StartProbe extends Node:
	var calls: Array[String] = []

	func start() -> void:
		calls.append("start")

	func start_rewarded_test() -> void:
		calls.append("test")

	func start_rewarded_only(unit: String) -> void:
		calls.append("rewarded_only:" + unit)

	func show_interstitial(done: Callable) -> void:
		calls.append("interstitial")
		done.call()

var _checks := 0
var _failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)

func _run() -> void:
	_config_checks()
	_start_checks()
	await _reward_checks()
	_daily_coin_checks()
	var mock_factory = load("res://addons/admob/internal/mock/mock_admob_factory.gd")
	for mock: Node in mock_factory._mocks.values():
		if not mock.is_inside_tree():
			mock.free()
	mock_factory._mocks.clear()
	var report := {"checks": _checks, "failures": _failures.size(), "errors": _failures,
		"environment": "Godot headless, store ad config and AdService with injected rewarded SDK callbacks; no live ads"}
	print(JSON.stringify(report))
	quit(0 if _failures.is_empty() else 1)

func _config_checks() -> void:
	var cfg := AdService.store_config()
	_check(cfg.get("app_id", "") == APP_ID, "store config carries the production App ID")
	_check(cfg.get("rewarded", "") == REWARDED, "store config carries the production rewarded unit")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(AdService.STORE_CONFIG))
	_check(raw.get("package", "") == "com.candyhouse.game" and raw.get("platform", "") == "android", "production ids are for the Android global package only")
	_check(not raw.has("interstitial"), "the store config names no interstitial unit")
	var test_cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/ads.json"))
	_check(String(test_cfg.get("app_id", "")).begins_with(TEST_PUBLISHER), "test builds keep Google's test App ID")
	_check(not String(test_cfg.get("rewarded", "")).contains("9619339310682073"), "test builds never name the production unit")
	_check(not DailyCoinAds._valid_rewarded_config(APP_ID, TEST_PUBLISHER + "/5224354917", false), "a test unit is refused in a release build")
	_check(not DailyCoinAds._valid_rewarded_config(TEST_PUBLISHER + "~3347511713", REWARDED, false), "units from another publisher are refused")
	var billing: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/store.json"))
	_check(billing.get("play_billing_enabled", false) == true and billing.get("package_name", "") == "com.candyhouse.game", "Play Billing is on for com.candyhouse.game")
	var key := CryptoKey.new()
	var pem := "-----BEGIN PUBLIC KEY-----\n%s\n-----END PUBLIC KEY-----" % String(billing.get("public_key", ""))
	_check(key.load_from_string(pem, true) == OK, "the Play licence public key loads as an RSA public key")
	var presets := ConfigFile.new()
	var store_preset := ""
	if presets.load("res://export_presets.cfg") == OK:
		for section in presets.get_sections():
			if section.ends_with(".options") or presets.get_value(section, "name", "") != "Google Play":
				continue
			store_preset = section
	_check(store_preset != "", "the Google Play export preset exists")
	if store_preset != "":
		_check(String(presets.get_value(store_preset, "custom_features", "")).split(",").has("store"), "the Google Play preset sets the store feature")
		_check(presets.get_value(store_preset + ".options", "package/unique_name", "") == "com.candyhouse.game", "the Google Play preset builds com.candyhouse.game")

func _start_checks() -> void:
	var service := AdService.new()
	var probe := StartProbe.new()
	root.add_child(service)
	service.add_child(probe)
	service.backend = probe
	service.store = true
	service._start_backend()
	_check(probe.calls == ["rewarded_only:" + REWARDED], "a store build starts rewarded-only with the production unit")
	var finished := [0]
	service.show_interstitial(func(): finished[0] += 1)
	_check(finished[0] == 1 and not probe.calls.has("interstitial"), "a store build never shows an interstitial and still continues")
	var test_service := AdService.new()
	var test_probe := StartProbe.new()
	root.add_child(test_service)
	test_service.add_child(test_probe)
	test_service.backend = test_probe
	test_service.store = false
	test_service._start_backend()
	_check(test_probe.calls == ["start"], "other builds keep their own start path")
	service.queue_free()
	test_service.queue_free()
	# Windows preview: no SDK, a stand-in popup decides the result.
	var desk := AdService.new()
	root.add_child(desk)
	_check(not desk.can_offer_rewarded("checkin_double"), "without an SDK or a preview no ad button shows")
	var answer := ["cancelled"]
	desk.preview = func(_placement: String, finish: Callable): finish.call(answer[0])
	var got: Array = []
	_check(desk.can_offer_rewarded("checkin_double"), "the Windows preview shows rewarded buttons")
	desk.show_rewarded("checkin_double", func(ok: bool): got.append(ok))
	answer[0] = "earned"
	desk.show_rewarded("checkin_double", func(ok: bool): got.append(ok))
	_check(got == [false, true] and not desk.busy, "the preview rewards only a claimed ad")
	desk.queue_free()

func _reward_checks() -> void:
	var service := AdService.new()
	var backend := AdMobBackend.new()
	root.add_child(service)
	service.add_child(backend)
	service.backend = backend
	service.store = true
	backend._rewarded_only = true
	backend.rewarded_unit = REWARDED
	var results: Array = []
	var done := func(earned: bool): results.append(earned)

	var cancelled := FakeRewardedAd.new(1)
	backend._rewarded = cancelled
	service.show_rewarded("booster", done)
	cancelled.full_screen_content_callback.on_ad_dismissed_full_screen_content.call()
	await process_frame
	_check(results == [false] and not service.busy, "closing early gives no reward")

	var failed := FakeRewardedAd.new(2)
	backend._rewarded = failed
	service.show_rewarded("booster", done)
	failed.full_screen_content_callback.on_ad_failed_to_show_full_screen_content.call(null)
	await process_frame
	_check(results == [false, false] and not service.busy, "a failed show gives no reward")

	backend._rewarded = null
	service.show_rewarded("booster", done)
	_check(results == [false, false, false], "no loaded ad gives no reward")

	var completed := FakeRewardedAd.new(3)
	backend._rewarded = completed
	service.show_rewarded("booster", done)
	var earn: Callable = completed.reward_listener.on_user_earned_reward
	var dismiss: Callable = completed.full_screen_content_callback.on_ad_dismissed_full_screen_content
	earn.call(null)
	earn.call(null)
	dismiss.call()
	dismiss.call()
	await process_frame
	_check(results == [false, false, false, true], "a completed view gives exactly one reward")
	_check(backend._interstitial == null and not backend._loading_interstitial, "no interstitial was requested")
	service.queue_free()

## Remove-ads buyers take the shop's daily coins without a video, within the daily limit.
func _daily_coin_checks() -> void:
	var economy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	var Profile = load("res://scripts/meta/profile.gd")
	var path := "user://store-ads-test-daily-%d.json" % Time.get_ticks_usec()
	var profile = Profile.new(economy, path)
	profile.data = profile._fresh(1800000000)
	var task := DailyCoinAds.new()
	root.add_child(task)
	task.setup(profile, true, false)
	_check(task.state() == DailyCoinAds.State.UNAVAILABLE, "without an ad SDK the daily coins wait for an ad")
	profile.data.no_ads = true
	var credited := [0]
	task.credited.connect(func(): credited[0] += 1)
	var start: int = profile.data.coins
	var limit := task.limit()
	for i in limit + 2:
		task.activate()
	_check(credited[0] == limit and profile.data.coins == start + limit * task.amount(), "remove-ads takes each daily coin once, no video, up to the limit")
	_check(task.state() == DailyCoinAds.State.FULL, "the limit still ends the day's free coins")
	task.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
