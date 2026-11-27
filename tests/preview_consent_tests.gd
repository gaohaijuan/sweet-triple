extends SceneTree
## AdMob start-up while "Preview purchases" is open (AdMobBackend.paused): a
## consent answer from the UMP request sent at launch, the SDK's own start
## and its "initialised" callback all wait for the preview to close, then the
## usual consent flow carries on, once, in order. Rewarded-only placements
## still load no interstitial.

const Backend = preload("res://scripts/services/admob_backend.gd")

class Probe extends Backend:
	var consent_ok := true
	var refreshes := 0
	var reward_loads := 0
	var interstitial_loads := 0

	func _rewarded_only_can_request() -> bool:
		return _rewarded_consent_updated and consent_ok

	func _refresh_rewarded_consent() -> void:
		refreshes += 1
		super()

	func _load_rewarded() -> void:
		reward_loads += 1

	func _load_interstitial() -> void:
		interstitial_loads += 1

var checks := 0
var failures: Array[String] = []

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok: failures.append(what)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var ads := Probe.new()
	ads._rewarded_only = true
	root.add_child(ads)

	# The preview opens while the launch-time consent request is on its way.
	ads.paused = true
	ads._on_rewarded_consent()
	check(not ads._rewarded_consent_updated and ads.refreshes == 0, "a consent answer landing in the preview is held (no form, no refresh)")
	ads._start_ads()
	check(Backend._waiting_for_sdk.is_empty() and not ads.started, "the ads SDK is not started during the preview")
	ads.paused = false
	check(ads._rewarded_consent_updated and ads.refreshes == 1, "after the preview the consent answer is handled once")
	check(Backend._waiting_for_sdk.size() == 1 and not ads.started, "then the SDK start is asked for, once")
	ads.paused = false
	check(ads.refreshes == 1 and Backend._waiting_for_sdk.size() == 1, "closing twice replays nothing")

	# The SDK reports ready while a second preview is open.
	ads.paused = true
	Backend._on_sdk_initialized(null)
	check(not ads.started and ads.reward_loads == 0, "an SDK ready callback in the preview loads nothing")
	ads.paused = false
	check(ads.started and ads.reward_loads == 1 and ads.interstitial_loads == 0, "after it one rewarded ad loads, no interstitial")

	# Without consent the flow stops where it always did.
	var other := Probe.new()
	other._rewarded_only = true
	other.consent_ok = false
	root.add_child(other)
	other.paused = true
	other._on_rewarded_consent()
	other.paused = false
	check(other._rewarded_consent_updated and other.refreshes == 1 and not other.started and other.reward_loads == 0, "without consent nothing starts after the preview either")

	ads.queue_free()
	other.queue_free()
	await process_frame
	print(JSON.stringify({"checks": checks, "failures": failures.size(), "errors": failures}))
	quit(0 if failures.is_empty() else 1)
