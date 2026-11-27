extends SceneTree

const Backend = preload("res://scripts/services/admob_backend.gd")
var failures := 0

class Probe extends Backend:
	var reward_loads := 0
	var interstitial_loads := 0

	func _load_rewarded() -> void:
		reward_loads += 1

	func _load_interstitial() -> void:
		interstitial_loads += 1

func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		push_error(label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var store_backend := Probe.new()
	store_backend._rewarded_only = true
	var full_backend := Probe.new()
	root.add_child(store_backend)
	root.add_child(full_backend)
	store_backend._start_ads()
	store_backend._start_ads()
	full_backend._start_ads()
	check(not store_backend.started and not full_backend.started, "SDK initialization is pending")
	check(store_backend.reward_loads == 0 and full_backend.interstitial_loads == 0, "no preloads before the SDK callback")
	Backend._on_sdk_initialized(null)
	Backend._on_sdk_initialized(null)
	store_backend._start_ads()
	check(store_backend.started and store_backend.reward_loads == 1 and store_backend.interstitial_loads == 0, "store preloads only one rewarded ad")
	check(full_backend.started and full_backend.reward_loads == 1 and full_backend.interstitial_loads == 1, "second backend receives the same completion once")
	print("AdMob initialization: 4 checks, %d failures" % failures)
	store_backend.queue_free()
	full_backend.queue_free()
	await process_frame
	quit(1 if failures else 0)
