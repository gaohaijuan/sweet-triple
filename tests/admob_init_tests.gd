extends SceneTree
## The ads SDK starts once, and nothing loads before it reports ready: two
## backends asking at once share the one start, and each preloads exactly
## one rewarded ad after the callback (gma_backend.gd, play-services-ads).

const Backend = preload("res://scripts/services/gma_backend.gd")
var failures := 0

class Probe extends Backend:
	var reward_loads := 0

	func _load_rewarded() -> void:
		reward_loads += 1

func check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		push_error(label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	Backend._sdk_ready = false
	Backend._waiting_for_sdk.clear()
	var store_backend := Probe.new()
	var other_backend := Probe.new()
	root.add_child(store_backend)
	root.add_child(other_backend)
	store_backend._start_ads()
	store_backend._start_ads()
	other_backend._start_ads()
	check(not store_backend.started and not other_backend.started, "SDK initialization is pending")
	check(store_backend.reward_loads == 0 and other_backend.reward_loads == 0, "no preloads before the SDK callback")
	Backend._on_sdk_initialized(null)
	Backend._on_sdk_initialized(null)
	store_backend._start_ads()
	check(store_backend.started and store_backend.reward_loads == 1, "the store backend preloads one rewarded ad")
	check(other_backend.started and other_backend.reward_loads == 1, "a second backend receives the same completion once")
	print("AdMob initialization: 4 checks, %d failures" % failures)
	store_backend.queue_free()
	other_backend.queue_free()
	await process_frame
	quit(1 if failures else 0)
