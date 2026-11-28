extends SceneTree
## The certified-SDK ad backend (gma_backend.gd, 1.0.0) against a stand-in
## CandyAds bridge: the consent request first, the form where required, the
## SDK started only when ads may be requested, with the request
## configuration set before it starts and read back before every load. An
## adult's requests carry no age treatment; a covered teen's carry CHILD and
## the G cap, UMP gets the region's under-age flag, and where GDPR applies
## nothing loads without TCF purpose 1 consent. A loaded ad is dropped when
## coverage is lost; a reward counts only when earned and then closed.

const Backend = preload("res://scripts/services/gma_backend.gd")

## Records every call; answers like CandyAds.
class FakeBridge extends Node:
	signal ump_updated(result: String)
	signal ump_form_loaded(result: String)
	signal ump_form_closed(result: String)
	signal privacy_form_closed(result: String)
	signal ads_ready(readback: String)
	signal rewarded_loaded(readback: String)
	signal rewarded_failed(code: String)
	signal rewarded_event(event: String)
	var calls: Array = []
	var status := {"consent": 3, "privacy": 1, "can_request": true, "form": false, "gdpr": 0, "purpose1": ""}
	var update_result := "ok"
	var config := "treatment=UNSPECIFIED rating=unset tfcd=-1 tfua=-1"
	var auto_ready := true
	func umpUpdate(under_age: bool, geography: int, device: String) -> void:
		calls.append(["umpUpdate", under_age])
		ump_updated.emit(update_result)
	func umpStatus() -> String: return JSON.stringify(status)
	func umpLoadForm() -> void:
		calls.append(["umpLoadForm"])
		ump_form_loaded.emit("ok")
	func umpShowForm() -> void:
		calls.append(["umpShowForm"])
		status.consent = 3
		status.can_request = true
		ump_form_closed.emit("")
	func umpShowPrivacyOptions() -> void: calls.append(["umpShowPrivacyOptions"])
	func umpReset() -> void: calls.append(["umpReset"])
	func adsInitialize(treatment: String, rating: String) -> String:
		calls.append(["adsInitialize", treatment, rating])
		if treatment == "child":
			config = "treatment=CHILD rating=%s tfcd=-1 tfua=-1" % rating
		if auto_ready:
			ads_ready.emit(config)
		return "set " + config
	func adsConfiguration() -> String: return config
	func rewardedLoad(unit: String) -> void: calls.append(["rewardedLoad"])
	func rewardedDiscard() -> void: calls.append(["rewardedDiscard"])
	var shows := 0
	func rewardedShow() -> int:
		calls.append(["rewardedShow"])
		shows += 1
		return shows
	func openAdInspector() -> void: pass
	func named(n: String) -> Array: return calls.filter(func(c): return c[0] == n)

var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok: failures.append(what)

func _frames(n := 2) -> void:
	for i in n:
		await process_frame

func _backend(fake: FakeBridge, config := {}) -> Node:
	Backend._sdk_ready = false
	Backend._waiting_for_sdk.clear()
	var b = Backend.new()
	b.bridge = fake
	b.age_config = config
	root.add_child(fake)
	root.add_child(b)
	return b

func _show(b, fake: FakeBridge, events: Array) -> String:
	var result := [""]
	b.show_rewarded(func(ok): result[0] = "earned" if ok else "not_earned")
	for e in events:
		fake.rewarded_event.emit("%d %s" % [fake.shows, e])
	return result[0]

func _run() -> void:
	# Adult: no age treatment; consent, then start, then one ad loaded ahead.
	var fake := FakeBridge.new()
	var b = _backend(fake)
	b.start_rewarded_only("unit")
	await _frames()
	check(fake.calls[0] == ["umpUpdate", false], "adult: the consent request comes first, not under the consent age (%s)" % [fake.calls])
	check(fake.named("adsInitialize") == [["adsInitialize", "", ""]], "adult: the SDK starts with no age treatment and no cap")
	check(fake.named("rewardedLoad").size() == 1, "adult: one ad is loaded ahead")
	fake.rewarded_loaded.emit(fake.config)
	check(b.has_rewarded(), "adult: the loaded ad is ready")
	check(_show(b, fake, ["shown", "earned", "closed"]) == "earned", "adult: earned, then closed: the reward")
	check(fake.named("rewardedLoad").size() == 2, "the next ad is loaded after one closes")
	fake.rewarded_loaded.emit(fake.config)
	check(_show(b, fake, ["shown", "closed"]) == "not_earned", "closed before the reward: nothing")
	fake.rewarded_loaded.emit(fake.config)
	check(_show(b, fake, ["show_failed 3"]) == "not_earned", "could not show: nothing, and the player plays on")
	check(_show(b, fake, []) == "not_earned", "nothing loaded: no reward, no wait")
	b.queue_free(); fake.queue_free()
	await _frames()

	# A covered UK teen: CHILD and G set before the SDK starts, read back before loading.
	fake = FakeBridge.new()
	fake.status = {"consent": 3, "privacy": 2, "can_request": true, "form": false, "gdpr": 1, "purpose1": "1"}
	b = _backend(fake, {"treatment": "child", "max_rating": "G", "under_age": false})
	b.start_rewarded_only("unit")
	await _frames()
	var order: Array = fake.calls.map(func(c): return c[0])
	check(order.slice(0, 3) == ["umpUpdate", "adsInitialize", "rewardedLoad"], "teen: consent, then the SDK with its configuration, then the load (%s)" % [order])
	check(fake.named("adsInitialize") == [["adsInitialize", "child", "G"]], "teen: CHILD treatment and the G cap before the SDK starts")
	check(fake.calls[0] == ["umpUpdate", false], "teen in the UK: UMP not told under the consent age (13 there)")
	fake.rewarded_loaded.emit(fake.config)
	check(_show(b, fake, ["shown", "earned", "closed"]) == "earned", "teen: the full ad watched pays")
	fake.rewarded_loaded.emit(fake.config)
	check(_show(b, fake, ["shown", "closed"]) == "not_earned", "teen: closed early, nothing, play goes on")
	b.queue_free(); fake.queue_free()
	await _frames()

	# Where GDPR applies a teen needs TCF purpose 1 consent: without it nothing loads.
	for purpose in ["0", ""]:
		fake = FakeBridge.new()
		fake.status = {"consent": 3, "privacy": 2, "can_request": true, "form": false, "gdpr": 1, "purpose1": purpose}
		b = _backend(fake, {"treatment": "child", "max_rating": "G", "under_age": false})
		b.start_rewarded_only("unit")
		await _frames()
		check(fake.named("adsInitialize").is_empty() and fake.named("rewardedLoad").is_empty() and not b.has_rewarded(), "teen without purpose 1 consent (%s): no SDK start, no load" % (purpose if purpose != "" else "none stored"))
		b.queue_free(); fake.queue_free()
		await _frames()
	# canRequestAds false: nothing, adult or teen.
	for config in [{}, {"treatment": "child", "max_rating": "G", "under_age": false}]:
		fake = FakeBridge.new()
		fake.status.can_request = false
		b = _backend(fake, config)
		b.start_rewarded_only("unit")
		await _frames()
		check(fake.named("adsInitialize").is_empty() and fake.named("rewardedLoad").is_empty(), "consent does not allow ads (%s): nothing starts" % ("teen" if config else "adult"))
		b.queue_free(); fake.queue_free()
		await _frames()

	# The region row's under-age flag reaches UMP.
	fake = FakeBridge.new()
	fake.status.can_request = false
	b = _backend(fake, {"treatment": "child", "max_rating": "G", "under_age": true})
	b.start_rewarded_only("unit")
	await _frames()
	check(fake.calls[0] == ["umpUpdate", true], "under the local consent age: UMP is told so")
	b.queue_free(); fake.queue_free()
	await _frames()

	# A teen configuration that does not read back as set: nothing loads.
	fake = FakeBridge.new()
	fake.auto_ready = false
	b = _backend(fake, {"treatment": "child", "max_rating": "G", "under_age": false})
	b.start_rewarded_only("unit")
	await _frames()
	fake.config = "treatment=UNSPECIFIED rating=unset tfcd=-1 tfua=-1"
	fake.ads_ready.emit(fake.config)
	await _frames()
	check(fake.named("rewardedLoad").is_empty(), "teen: a configuration read back without CHILD/G blocks the load")
	b.queue_free(); fake.queue_free()
	await _frames()

	# Coverage lost (SIM or network changed): the loaded ad is dropped, never shown.
	fake = FakeBridge.new()
	var covered := [true]
	b = _backend(fake, {"treatment": "child", "max_rating": "G", "under_age": false})
	b.eligible_now = func(): return covered[0]
	b.start_rewarded_only("unit")
	await _frames()
	fake.rewarded_loaded.emit(fake.config)
	check(b.has_rewarded(), "covered: the ad is ready")
	covered[0] = false
	b.revoke("resume")
	check(fake.named("rewardedDiscard").size() == 1 and not b.has_rewarded(), "coverage lost on resume: the loaded ad is dropped")
	check(_show(b, fake, ["shown", "earned", "closed"]) == "not_earned" and fake.named("rewardedShow").is_empty(), "and nothing is shown")
	var loads: int = fake.named("rewardedLoad").size()
	b._load_rewarded()
	check(fake.named("rewardedLoad").size() == loads, "and nothing more loads")
	b.queue_free(); fake.queue_free()
	await _frames()

	# A consent form where required, then the start.
	fake = FakeBridge.new()
	fake.status = {"consent": 2, "privacy": 2, "can_request": false, "form": true, "gdpr": 1, "purpose1": ""}
	b = _backend(fake)
	var closed := [0]
	b.consent_form_closed.connect(func(): closed[0] += 1)
	b.start_rewarded_only("unit")
	await _frames()
	check(fake.named("umpLoadForm").size() == 1 and fake.named("umpShowForm").size() == 1 and closed[0] == 1, "consent required: the form is loaded and shown")
	check(fake.named("adsInitialize").size() == 1, "and after it is answered the SDK starts")
	check(b.privacy_options_required(), "privacy options are offered where UMP requires them")
	b.queue_free(); fake.queue_free()
	await _frames()

	# The request fails (offline): an earlier valid choice still counts.
	for allowed in [true, false]:
		fake = FakeBridge.new()
		fake.update_result = "failed 2"
		fake.status.can_request = allowed
		b = _backend(fake)
		b.start_rewarded_only("unit")
		await _frames()
		check(fake.named("adsInitialize").size() == (1 if allowed else 0), "request failed, earlier choice %s: SDK %s" % ["allows ads" if allowed else "none", "starts" if allowed else "stays off"])
		b.queue_free(); fake.queue_free()
		await _frames()

	# "Preview purchases" open: every step waits, then runs once.
	fake = FakeBridge.new()
	b = _backend(fake)
	b.paused = true
	b.start_rewarded_only("unit")
	await _frames()
	check(fake.named("adsInitialize").is_empty() and fake.named("rewardedLoad").is_empty(), "preview open: nothing starts")
	b.paused = false
	await _frames()
	check(fake.named("adsInitialize").size() == 1 and fake.named("rewardedLoad").size() == 1, "preview closed: the start and the load run once")
	b.queue_free(); fake.queue_free()
	await _frames()

	# A late event from an earlier ad never settles the one on screen.
	fake = FakeBridge.new()
	b = _backend(fake)
	b.start_rewarded_only("unit")
	await _frames()
	fake.rewarded_loaded.emit(fake.config)
	check(_show(b, fake, ["shown", "closed"]) == "not_earned", "first ad closed early")
	fake.rewarded_loaded.emit(fake.config)
	var late := [""]
	b.show_rewarded(func(ok): late[0] = "earned" if ok else "not_earned")
	fake.rewarded_event.emit("%d earned" % (fake.shows - 1))
	fake.rewarded_event.emit("%d closed" % (fake.shows - 1))
	check(late[0] == "", "late events from the first ad do not settle the second")
	fake.rewarded_event.emit("%d earned" % fake.shows)
	fake.rewarded_event.emit("%d closed" % fake.shows)
	fake.rewarded_event.emit("%d closed" % fake.shows)
	check(late[0] == "earned", "the second settles on its own events, once")
	b.queue_free(); fake.queue_free()
	await _frames()

	print("gma_backend_tests: %d checks, %d failures" % [checks, failures.size()])
	for f in failures:
		print("FAIL ", f)
	quit(0 if failures.is_empty() else 1)
