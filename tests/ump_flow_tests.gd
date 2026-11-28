extends SceneTree
## Consent before ads (UMP in the certified-SDK backend, gma_backend.gd): ads start only when the
## stored choice allows them, as the UMP SDK's own canRequestAds() says once
## this start's request has finished; where the law asks, the form comes
## first; a failed or offline request falls back on an earlier valid choice
## or keeps ads off. QA builds: debug region (EEA, other, regulated US
## state), a simulated failure or offline start that still lets the real
## request finish, a consent reset, and a log of every step in order that
## never holds an id. After a form the player is told
## once where to change the choice. Real gma_backend with UMP and the ads
## SDK (CandyAds) stood in for; the App part in a dedicated --qa-root.

const Backend = preload("res://scripts/services/gma_backend.gd")
const UNKNOWN := 0
const NOT_REQUIRED := 1
const REQUIRED := 2
const OBTAINED := 3

## The CandyAds bridge's consent form calls (shown, then closed by the test).
class FormBridge extends Node:
	signal ump_form_closed(result: String)
	var shown := 0
	func umpShowForm() -> void: shown += 1
	func adsInitialize(_t: String, _r: String) -> String: return "" 

class Probe extends Backend:
	var status := UNKNOWN
	## What UMP's canRequestAds() answers: -1 follows the status as UMP does.
	var native := -1
	var native_reads := 0
	var options := 0
	var form_available := false
	var requests: Array = []
	var resets := 0
	var reward_loads := 0
	func _update_consent(request: Dictionary, answered: Callable, failed: Callable) -> void:
		requests.append([request, answered, failed])
	func _reset_consent() -> void: resets += 1
	func _status() -> Dictionary:
		native_reads += 1
		return {"consent": status, "privacy": options, "form": form_available, "gdpr": 0, "purpose1": "",
			"can_request": status in [NOT_REQUIRED, OBTAINED] if native == -1 else native == 1}
	func _load_form(loaded: Callable, _failed: Callable) -> void: loaded.call(true)
	func _load_rewarded() -> void:
		_log("rewarded_load")
		reward_loads += 1

## CandyAds answering umpStatus() with `answer`.
class StatusBridge extends Node:
	var answer := "{}"
	func umpStatus() -> String: return answer

class StubBackend extends Node:
	var paused := false
	func has_rewarded() -> bool: return true
	func show_rewarded(done: Callable) -> void: done.call(true)
	func privacy_options_required() -> bool: return true
	func show_privacy_options() -> void: pass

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

func _probe(_rewarded_only := true) -> Probe:
	var p := Probe.new()
	root.add_child(p)
	return p

func _qa(settings: Dictionary) -> void:
	if settings.is_empty():
		if FileAccess.file_exists(Backend.QA_CONFIG):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(Backend.QA_CONFIG))
	else:
		Backend.qa_save(settings)

## The steps logged since `from`, without their times and statuses.
func _steps(from: int) -> Array:
	return Backend.qa_lines.slice(from).map(func(l: String): return l.get_slice(" ", 2))

func _run() -> void:
	Backend.qa = true
	_qa({})

	# Outside the EEA: no form, then the SDK, then one rewarded ad.
	var mark := Backend.qa_lines.size()
	var p := _probe()
	p.start_rewarded_only("unit")
	check(p.requests.size() == 1 and int(p.requests[0][0].geography) == 0 and String(p.requests[0][0].device) == "", "the real region by default: no debug settings")
	p.status = NOT_REQUIRED
	p.requests[0][1].call()
	check(not p.started and p.reward_loads == 0, "no ad before the SDK reports ready")
	Backend._on_sdk_initialized(null)
	check(p.started and p.reward_loads == 1, "then one rewarded ad loads (this backend has no interstitial)")
	check(_steps(mark) == ["refresh", "refresh_ok", "status", "sdk_init", "sdk_ready", "rewarded_load"], "logged in order: refresh, answer, status, SDK, ready, load")

	# Where the law asks (EEA, regulated US state): the form first.
	mark = Backend.qa_lines.size()
	var eea := _probe()
	var form_bridge := FormBridge.new()
	root.add_child(form_bridge)
	eea.bridge = form_bridge
	form_bridge.ump_form_closed.connect(eea._on_form_closed)
	var closed := [0]
	eea.consent_form_closed.connect(func(): closed[0] += 1)
	eea.start_rewarded_only("unit")
	eea.status = REQUIRED
	eea.form_available = true
	eea.requests[0][1].call()
	check(form_bridge.shown == 1 and not eea.started and eea.reward_loads == 0, "the consent form shows before any ad")
	eea.status = OBTAINED
	eea.options = 2
	form_bridge.ump_form_closed.emit("")
	check(closed[0] == 1 and eea.started and eea.reward_loads == 1, "answered: the form-closed signal once, then ads")
	check(_steps(mark) == ["refresh", "refresh_ok", "form_shown", "form_dismissed", "status", "sdk_init", "sdk_ready", "rewarded_load"], "logged in order with the form")
	check(eea.privacy_options_required(), "privacy options are then required (settings shows the row)")

	# A failed or offline request: an earlier valid choice counts, none keeps ads off.
	var fresh := _probe()
	fresh.start_rewarded_only("unit")
	fresh.requests[0][2].call(null)
	check(not fresh.started and fresh.reward_loads == 0 and not fresh.has_rewarded(), "failed with no earlier choice: ads stay off")
	check(Backend.qa_lines.back().contains("ads_paused"), "and the log says so")
	var known := _probe()
	known.status = OBTAINED
	known.start_rewarded_only("unit")
	known.requests[0][2].call(null)
	check(known.started and known.reward_loads == 1, "failed with an earlier valid choice: ads run")
	var full := _probe(false)
	full.start()
	full.requests[0][2].call(null)
	check(not full.started, "test builds too: no SDK start without a valid choice (it used to start anyway)")
	var full_ok := _probe(false)
	full_ok.start()
	full_ok.status = NOT_REQUIRED
	full_ok.requests[0][1].call()
	check(full_ok.started and full_ok.reward_loads == 1, "and with one they start as before (rewarded only)")

	# QA: the debug region, this device as a UMP test device.
	for region in [["eea", 1], ["other", 4], ["us_state", 3]]:
		_qa({"geography": region[0]})
		var q := _probe()
		q.start_rewarded_only("unit")
		var request: Dictionary = q.requests[0][0]
		check(int(request.geography) == region[1] and String(request.device).length() == 32, "QA region %s is UMP's %d, on this device" % region)
	# The gate is the SDK's canRequestAds(), and only after this start's request.
	var early := _probe()
	early.native = 1
	early.start_rewarded_only("unit")
	check(not early.started and not early.can_show_coin_rewarded() and early.reward_loads == 0, "no ads before this start's request has finished, whatever the SDK held")
	early.requests[0][2].call(null)
	check(early.started and early.reward_loads == 1, "after it (failed): the SDK's earlier valid choice lets ads run")
	var denied := _probe()
	denied.native = 0
	denied.start_rewarded_only("unit")
	denied.status = OBTAINED
	denied.requests[0][1].call()
	check(not denied.started and denied.reward_loads == 0 and denied.native_reads > 0, "UMP saying no wins over the consent status")
	var full_native := _probe(false)
	full_native.native = 0
	full_native.status = NOT_REQUIRED
	full_native.start()
	full_native.requests[0][1].call()
	check(not full_native.started, "test builds read the SDK too")
	var bare := Backend.new()
	check(bare.can_request_ads() == false, "off Android, with no bridge to ask, ads stay off")
	bare.free()
	# CandyAds reports UMP's statuses as JSON; anything unreadable keeps ads off.
	for case in [['{"can_request":true}', true], ['{"can_request":false}', false], ['{}', false], ['not json', false], ['{"error":"NullPointerException"}', false]]:
		var sb := Backend.new()
		var answer := StatusBridge.new()
		answer.answer = case[0]
		sb.bridge = answer
		check(sb.can_request_ads() == case[1], "UMP status %s reads as %s" % case)
		sb.free()
		answer.free()
	# Every logged step now names true or false, never null.
	var logged := _probe()
	logged.native = 1
	logged.start_rewarded_only("unit")
	check(Backend.qa_lines.back().contains("canRequestAds=true"), "the log reads canRequestAds=true")

	# QA: a simulated failure or offline start lets this start's real request
	# finish first, then takes the failure path.
	for mode in ["failure", "offline"]:
		for real_ok in [true, false]:
			_qa({"simulate": mode})
			var s := _probe()
			s.start_rewarded_only("unit")
			check(s.requests.size() == 1, "QA %s: the real request is sent" % mode)
			s.status = NOT_REQUIRED if real_ok else UNKNOWN
			s.native = 0
			if real_ok:
				s.requests[0][1].call()
			else:
				s.requests[0][2].call(null)
			check(not s.started and s.reward_loads == 0, "QA %s: answered %s, handled as failed: no earlier choice keeps ads off" % [mode, real_ok])
			# The log keeps its last 60 lines, so look at this run's few.
			var recent := Backend.qa_lines.slice(maxi(0, Backend.qa_lines.size() - 6))
			check(recent.any(func(l: String): return l.contains("UMP refresh_simulated %s real=%s" % [mode, "ok" if real_ok else "failed"])), "QA %s: the log names the real outcome" % mode)
	_qa({"simulate": "failure"})
	var s_known := _probe()
	s_known.start_rewarded_only("unit")
	s_known.native = 1
	s_known.requests[0][1].call()
	check(s_known.started and s_known.reward_loads == 1, "QA failure with an earlier valid choice: ads run, as a real failure would")
	_qa({})
	# QA: the consent reset runs once, at the next start.
	_qa({"reset": true})
	var r := _probe()
	r.start_rewarded_only("unit")
	var r2 := _probe()
	r2.start_rewarded_only("unit")
	check(r.resets == 1 and r2.resets == 0 and not Backend.qa_settings().has("reset"), "QA consent reset runs once")
	# The log never holds an id.
	var hashed := OS.get_unique_id().md5_text().to_upper()
	var clean := true
	for line in Backend.qa_lines:
		clean = clean and not line.contains("ca-app-pub") and not line.contains("unit") and not line.contains(hashed) and not line.contains(OS.get_unique_id())
	check(clean and Backend.qa_lines.size() > 20, "the QA log holds no ad, app or device id")

	# A store build: no QA file, debug setting, reset or log.
	_qa({"geography": "eea", "reset": true, "simulate": "failure"})
	Backend.qa = false
	mark = Backend.qa_lines.size()
	var store := _probe()
	store.start_rewarded_only("unit")
	check(Backend.qa_settings().is_empty() and store.requests.size() == 1 and int(store.requests[0][0].geography) == 0 and store.resets == 0, "outside QA builds the QA file does nothing")
	check(Backend.qa_lines.size() == mark, "and nothing is logged")
	Backend.qa = true
	_qa({})

	# After a consent form, the player is told once where to change it.
	var app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": qa_root.path_join("tip-profile.json"), "page": "home", "lang": "zh"}
	root.add_child(app)
	await process_frame
	app.popups.close_all()
	var stub := StubBackend.new()
	app.ads.add_child(stub)
	app.ads.backend = stub
	app.ads.consent_form_closed.emit()
	await process_frame
	var tip: Control = app.popups.open.back() if not app.popups.open.is_empty() else null
	var said := false
	if tip:
		for l in tip.find_children("*", "Label", true, false):
			said = said or l.text.contains("设置 > 隐私选项")
	check(app.popups.open.size() == 1 and said, "a tip names Settings > Privacy options")
	var disk = JSON.parse_string(FileAccess.get_file_as_string(app.profile.path))
	check(bool(disk.get("privacy_tip_seen", false)), "and is remembered")
	app.popups.close_all()
	app.ads.consent_form_closed.emit()
	await process_frame
	check(app.popups.open.is_empty(), "only once")
	app.queue_free()
	for n in [p, eea, fresh, known, full, full_ok, r, r2, store, form_bridge]:
		n.queue_free()
	await process_frame
	print(JSON.stringify({"checks": checks, "failures": failures.size(), "errors": failures}))
	quit(0 if failures.is_empty() else 1)
