extends SceneTree

const AdService = preload("res://scripts/services/ad_service.gd")
const GmaBackend = preload("res://scripts/services/gma_backend.gd")
const FakeAds = preload("res://tests/fake_candy_ads.gd")
const Popups = preload("res://scripts/ui/popups.gd")
const Profile = preload("res://scripts/meta/profile.gd")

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

## Presses the button with an ad loaded; returns that showing's number.
func _start_ad(button: BaseButton, backend: Node) -> int:
	backend._rewarded_ready = true
	button.pressed.emit()
	return backend.bridge.shows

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
		"environment": "Godot headless with actual shortage popup, profile, AdService and the play-services-ads backend, using injected CandyAds events",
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
	var backend := GmaBackend.new()
	var fake := FakeAds.new()
	backend.bridge = fake
	# A close without the reward waits this window for a late one (1.0.5).
	backend.reward_grace_seconds = 0.2
	root.add_child(fake)
	backend._rewarded_consent_updated = true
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
	fake.queue_free()
	app.ads = null
	popups = null
	app = null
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

	var fake: Node = backend.bridge
	var cancelled := _start_ad(button, backend)
	_check(fake.shows == 1 and service.busy and button.disabled, "button starts one native playback and is disabled while pending")
	button.pressed.emit()
	_check(fake.shows == 1, "a duplicate button press does not start another ad")
	fake.play("closed", cancelled)
	await process_frame
	_check(service.busy and _ad_events.is_empty(), "a close without the reward waits briefly for a late one")
	await create_timer(0.4).timeout
	_check(_unchanged(app, initial_left) and _ad_events == [false], "early dismiss gives no item and consumes no quota")
	_check(not service.busy and not button.disabled, "early dismiss releases playback and allows retry")
	_check(AudioServer.is_bus_mute(0) == initial_mute, "early dismiss restores the original game audio state")

	var failed := _start_ad(button, backend)
	_check(fake.shows == 2 and service.busy, "a new request starts after early dismiss")
	fake.play("earned", cancelled)
	fake.play("closed", cancelled)
	_check(_unchanged(app, initial_left) and service.busy and _ad_events == [false], "late callbacks from the dismissed ad cannot settle the active retry")
	fake.play("show_failed 0", failed)
	fake.play("closed", failed)
	await process_frame
	_check(_unchanged(app, initial_left) and _ad_events == [false, false], "show failure gives no item, consumes no quota and emits one result")
	_check(not service.busy and not button.disabled, "failed playback releases and permits retry")

	var completed := _start_ad(button, backend)
	_check(fake.shows == 3 and service.busy, "a third request starts after failure")
	fake.play("earned", completed)
	fake.play("earned", completed)
	_check(service.busy and _unchanged(app, initial_left), "the reward event alone does not settle before the ad closes")
	fake.play("closed", completed)
	fake.play("closed", completed)
	fake.play("show_failed 0", completed)
	await process_frame
	_check(app.profile.booster_count("shuffle") == 1 and _grants == 1, "completed playback grants exactly one shuffle item")
	_check(app.profile.ads_left("booster", app.now()) == initial_left - 1 and app.saves == 1, "completed playback records one ledger use and one save")
	_check(_ad_events == [false, false, true], "duplicate SDK events do not emit extra completion results")
	_check(not service.busy and not popups.is_open() and AudioServer.is_bus_mute(0) == initial_mute, "successful playback closes the popup and restores game audio")

