extends SceneTree

const AdService = preload("res://scripts/services/ad_service.gd")
const AdMobBackend = preload("res://scripts/services/admob_backend.gd")
const Popups = preload("res://scripts/ui/popups.gd")
const Profile = preload("res://scripts/meta/profile.gd")

class FakeRewardedAd extends RewardedAd:
	var shows := 0
	var destroys := 0
	var reward_listener: OnUserEarnedRewardListener

	func _init(uid: int) -> void:
		super(uid)

	func register_callbacks() -> void:
		pass

	func show(listener := OnUserEarnedRewardListener.new()) -> void:
		shows += 1
		reward_listener = listener

	func destroy() -> void:
		destroys += 1
		full_screen_content_callback = FullScreenContentCallback.new()
		reward_listener = null

	func callbacks() -> Dictionary:
		return {
			"earn": reward_listener.on_user_earned_reward,
			"dismiss": full_screen_content_callback.on_ad_dismissed_full_screen_content,
			"fail": full_screen_content_callback.on_ad_failed_to_show_full_screen_content,
		}

class FakeSound extends RefCounted:
	func play(_kind: String) -> void:
		pass

class PopupApp extends RefCounted:
	var profile: Profile
	var ads: Node
	var sound := FakeSound.new()
	var popup_layer := Control.new()
	var economy: Dictionary
	var saves := 0

	func _init(economy_data: Dictionary) -> void:
		economy = economy_data
		profile = Profile.new(economy, "user://rewarded-admob-booster-test-unused.json")
		profile.data = profile._fresh(now())
		profile.data.boosters.shuffle = 0
		popup_layer.size = Vector2(1080, 1920)

	func now() -> int:
		return 1800000000

	func save() -> void:
		saves += 1

var _checks := 0
var _failures: Array[String] = []
var _ad_events: Array[bool] = []
var _grants := 0
var _report_path := ""

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--report="):
			_report_path = argument.trim_prefix("--report=")
	call_deferred("_run")

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)

func _find_ad_button(node: Node) -> BaseButton:
	if node is BaseButton:
		for child in node.get_children():
			if child is Label and child.text.contains("看广告") and child.text.contains("免费获得"):
				return node
	for child in node.get_children():
		var found := _find_ad_button(child)
		if found != null:
			return found
	return null

func _start_ad(button: BaseButton, backend: Node, identifier: int) -> FakeRewardedAd:
	var ad := FakeRewardedAd.new(identifier)
	backend._rewarded = ad
	button.pressed.emit()
	return ad

func _unchanged(app: PopupApp, initial_left: int) -> bool:
	return (
		app.profile.booster_count("shuffle") == 0
		and app.profile.ads_left("booster", app.now()) == initial_left
		and app.saves == 0
		and _grants == 0
	)

func _write_report() -> void:
	var report := {
		"checks": _checks,
		"failures": _failures.size(),
		"errors": _failures,
		"environment": "Godot headless with actual shortage popup, profile, AdService and AdMob backend, using injected rewarded SDK callbacks",
	}
	if not _report_path.is_empty():
		var file := FileAccess.open(_report_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(report, "  "))
	print(JSON.stringify(report))
	quit(0 if _failures.is_empty() else 1)

func _run() -> void:
	load("res://scripts/core/lang.gd").use("zh")
	var economy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	var app := PopupApp.new(economy)
	var service := AdService.new()
	var backend := AdMobBackend.new()
	root.add_child(app.popup_layer)
	root.add_child(service)
	service.add_child(backend)
	service.backend = backend
	service.overlay_parent = app.popup_layer
	service.set("_booster_test", true)
	service.ad_finished.connect(func(placement: String, earned: bool):
		_check(placement == "booster", "the event identifies the booster placement")
		_ad_events.append(earned))
	app.ads = service
	var popups := Popups.new(app)
	await _exercise_reward_paths(app, popups, service, backend)
	popups.close_all()
	service.queue_free()
	app.popup_layer.queue_free()
	await process_frame
	app.ads = null
	popups = null
	app = null
	# Static plugin lookups made before SceneTree starts create detached editor mocks.
	var mock_factory = load("res://addons/admob/internal/mock/mock_admob_factory.gd")
	for mock: Node in mock_factory._mocks.values():
		if not mock.is_inside_tree():
			mock.free()
	mock_factory._mocks.clear()
	_write_report.call_deferred()

func _exercise_reward_paths(app: PopupApp, popups: Popups, service: Node, backend: Node) -> void:
	popups.booster_shortage("shuffle", func(): _grants += 1)
	await process_frame
	var button := _find_ad_button(app.popup_layer)
	_check(button != null and button.visible, "the real booster shortage ad button is visible")
	if button == null:
		return

	var initial_left := app.profile.ads_left("booster", app.now())
	_check(initial_left > 0 and _unchanged(app, initial_left), "initial inventory and ad quota are known")
	var initial_mute := AudioServer.is_bus_mute(0)

	var cancelled := _start_ad(button, backend, 1)
	_check(cancelled.shows == 1 and service.busy and button.disabled, "button starts one native playback and is disabled while pending")
	if cancelled.reward_listener == null:
		return
	var cancelled_callbacks := cancelled.callbacks()
	button.pressed.emit()
	_check(cancelled.shows == 1, "a duplicate button press does not start another ad")
	cancelled_callbacks.dismiss.call()
	await process_frame
	_check(_unchanged(app, initial_left) and _ad_events == [false], "early dismiss gives no item and consumes no quota")
	_check(not service.busy and not button.disabled and cancelled.destroys == 1, "early dismiss releases playback and allows retry")
	_check(AudioServer.is_bus_mute(0) == initial_mute, "early dismiss restores the original game audio state")

	var failed := _start_ad(button, backend, 2)
	_check(failed.shows == 1 and service.busy, "a new request starts after early dismiss")
	if failed.reward_listener == null:
		return
	var failed_callbacks := failed.callbacks()
	cancelled_callbacks.earn.call(null)
	cancelled_callbacks.dismiss.call()
	cancelled_callbacks.clear()
	_check(_unchanged(app, initial_left) and service.busy and _ad_events == [false], "late callbacks from the dismissed ad cannot settle the active retry")
	failed_callbacks.fail.call(null)
	failed_callbacks.dismiss.call()
	failed_callbacks.clear()
	await process_frame
	_check(_unchanged(app, initial_left) and _ad_events == [false, false], "show failure gives no item, consumes no quota and emits one result")
	_check(not service.busy and not button.disabled and failed.destroys == 1, "failed playback releases and permits retry")

	var completed := _start_ad(button, backend, 3)
	_check(completed.shows == 1 and service.busy, "a third request starts after failure")
	if completed.reward_listener == null:
		return
	var completed_callbacks := completed.callbacks()
	completed_callbacks.earn.call(null)
	completed_callbacks.earn.call(null)
	_check(service.busy and _unchanged(app, initial_left), "the reward event alone does not settle before the ad closes")
	completed_callbacks.dismiss.call()
	completed_callbacks.dismiss.call()
	completed_callbacks.fail.call(null)
	completed_callbacks.clear()
	await process_frame
	_check(app.profile.booster_count("shuffle") == 1 and _grants == 1, "completed playback grants exactly one shuffle item")
	_check(app.profile.ads_left("booster", app.now()) == initial_left - 1 and app.saves == 1, "completed playback records one ledger use and one save")
	_check(_ad_events == [false, false, true] and completed.destroys == 1, "duplicate SDK events do not emit extra completion results")
	_check(not service.busy and not popups.is_open() and AudioServer.is_bus_mute(0) == initial_mute, "successful playback closes the popup and restores game audio")

