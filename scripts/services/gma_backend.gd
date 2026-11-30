extends Node
## Real ads through Google Mobile Ads, play-services-ads (on Google Play's
## Families Self-Certified Ads SDK list), and its consent SDK (UMP), reached
## through CandyAds (android_bridge/CandyAds.java, built into the Android
## build; 1.0.0 replaces the earlier plugin). Only loaded by AdService on
## Android where that bridge is present. Rewarded ads only.
##
## Start-up follows Google's order: ask UMP for the player's consent status,
## show its form where the law requires it (EEA, UK, Switzerland, regulated
## US states), then, only when the stored choice allows ads, set the request
## configuration and start the SDK, and keep one rewarded ad loaded ahead.
## The game's own terms are a separate step (Popups.privacy).
##
## Age (AdService.mode, Eligibility): an adult's requests carry no age
## treatment, as before. A covered teen's carry CHILD treatment and the G
## content cap, set before the SDK starts so the first request has them
## (read back and logged before every load); UMP is told the player is
## under the age of consent only where the region row says so. A teen
## additionally needs, where GDPR applies, consent to TCF purpose 1 (store
## or access information on a device); without it nothing loads and a
## loaded ad is dropped. Region coverage is checked again before loading,
## before showing and when the game comes back (eligible_now).
##
## QA builds (feature "qa") only: user://qa_ump.json picks UMP's debug region
## (this device registered as a UMP test device), turns this start's answer
## into a failure (the real request still runs to the end first), simulates
## offline ad loads, or resets the stored consent at the next start; every
## consent and loading step is logged, never with an ad, app or device id.

## Google's test rewarded unit, used by every QA and non-store build.
const TEST_REWARDED := "ca-app-pub-3940256099942544/5224354917"
const RETRY_SECONDS := 30.0
const QA_CONFIG := "user://qa_ump.json"
## UMP 4.0.0's DebugGeography values.
const QA_GEOGRAPHY := {"real": 0, "eea": 1, "us_state": 3, "other": 4}
## UMP's ConsentStatus and PrivacyOptionsRequirementStatus values.
const CONSENT_NAMES := ["UNKNOWN", "NOT_REQUIRED", "REQUIRED", "OBTAINED"]
const CONSENT_REQUIRED := 2
const PRIVACY_NAMES := ["UNKNOWN", "NOT_REQUIRED", "REQUIRED"]
const PRIVACY_REQUIRED := 2

signal rewarded_availability_changed
## A consent form was answered: the player may later change it in settings.
signal consent_form_closed

static var qa := OS.has_feature("qa")
static var qa_lines: Array[String] = []
static var _sdk_ready := false
static var _waiting_for_sdk: Array[Callable] = []

## The bridge (Engine singleton "CandyAds"; tests hand in a stand-in).
var bridge: Object
## {"treatment": "child", "max_rating": "G", "under_age": bool} for a covered
## teen, {} for an adult (AdService sets it before start).
var age_config := {}
## Whether a teen is still covered right now (AdService.teen_still_ok).
var eligible_now: Callable

var _rewarded_consent_updated := false
var _coin_showing := false
var rewarded_unit := TEST_REWARDED
var started := false
var _rewarded_ready := false
var _loading_rewarded := false
var _showing: Callable          # the result handler of the ad on screen
var _showing_number := -1       # its number from CandyAds (late events of others are ignored); 0 while asking
var _early_events: Array[String] = []   # events that came back before rewardedShow() returned the number
## Some ad sources report the reward a moment after the ad's close: a close
## without it waits this long before it counts as closed early.
var reward_grace_seconds := 2.0
## No word at all from the bridge this long after asking it to show: failed.
var show_timeout_seconds := 10.0
## Back in the game after the ad went up, but no close: closed this long after.
var resume_grace_seconds := 5.0
var _update_handlers: Array = []
var _form_handlers: Array = []
var _held: Array[Callable] = []
## "Preview purchases" is open (AdService.paused): consent forms, the SDK's
## start-up and ad loading wait, then carry on in order once it closes.
var paused := false:
	set(value):
		paused = value
		while not paused and not _held.is_empty():
			_held.pop_front().call()

func _init() -> void:
	if Engine.has_singleton("CandyAds"):
		bridge = Engine.get_singleton("CandyAds")

func _ready() -> void:
	_connect_bridge()

func _connect_bridge() -> void:
	if bridge == null:
		return
	for pair in [["ump_updated", _on_ump_updated], ["ump_form_loaded", _on_form_loaded], ["ump_form_closed", _on_form_closed],
			["privacy_form_closed", _on_privacy_closed], ["ads_ready", _on_ads_ready_signal], ["rewarded_loaded", _on_rewarded_loaded],
			["rewarded_failed", _on_rewarded_failed], ["rewarded_event", _on_rewarded_event]]:
		if not bridge.is_connected(pair[0], pair[1]):
			bridge.connect(pair[0], pair[1])

## True while the preview is open; `step` then runs once it closes.
func _held_back(step: Callable) -> bool:
	if paused and step not in _held:
		_held.append(step)
	return paused

func _teen() -> bool:
	return String(age_config.get("treatment", "")) != ""

func _eligible() -> bool:
	return not eligible_now.is_valid() or bool(eligible_now.call())

func start() -> void:
	start_rewarded_only(TEST_REWARDED)

func start_rewarded_test() -> void:
	start_rewarded_only(TEST_REWARDED)

## Rewarded ads only (every store placement).
func start_rewarded_only(unit: String) -> void:
	rewarded_unit = unit
	_request_consent(_on_rewarded_consent, _on_rewarded_consent_failed)

## Asks UMP for the player's consent status (QA builds: with the debug region,
## a reset, or a simulated failure).
func _request_consent(answered: Callable, failed: Callable) -> void:
	var settings := qa_settings()
	if settings.get("reset", false):
		settings.erase("reset")
		qa_save(settings)
		_reset_consent()
		_log("consent_reset")
	_log("refresh region=%s under_age=%s" % [settings.get("geography", "real"), bool(age_config.get("under_age", false))])
	var simulate := String(settings.get("simulate", "none"))
	if simulate != "none":
		# This start's request still runs to the end, so UMP holds its answer;
		# only then is the outcome handled as a failure.
		_update_consent(_consent_request(settings),
			func():
				_log("refresh_simulated %s real=ok" % simulate)
				failed.call(null),
			func(error):
				_log("refresh_simulated %s real=failed" % simulate)
				failed.call(error))
		return
	_update_consent(_consent_request(settings), answered, failed)

func _consent_request(settings: Dictionary) -> Dictionary:
	var request := {"under_age": bool(age_config.get("under_age", false)), "geography": 0, "device": ""}
	var geography := int(QA_GEOGRAPHY.get(String(settings.get("geography", "real")), 0))
	if geography != 0:
		request.geography = geography
		# This device as a UMP test device: the hash of its Android id, never shown.
		request.device = OS.get_unique_id().md5_text().to_upper()
	return request

func _update_consent(request: Dictionary, answered: Callable, failed: Callable) -> void:
	if bridge == null:
		failed.call("no_bridge")
		return
	_update_handlers.append([answered, failed])
	bridge.umpUpdate(bool(request.under_age), int(request.geography), String(request.device))

func _on_ump_updated(result: String) -> void:
	if _update_handlers.is_empty():
		return
	var handlers: Array = _update_handlers.pop_front()
	if result == "ok":
		handlers[0].call()
	else:
		handlers[1].call(result)

func _reset_consent() -> void:
	if bridge:
		bridge.umpReset()

func _status() -> Dictionary:
	if bridge == null:
		return {}
	var parsed = JSON.parse_string(String(bridge.umpStatus()))
	return parsed if parsed is Dictionary else {}

func _consent_status() -> int:
	return int(_status().get("consent", 0))

func _privacy_status() -> int:
	return int(_status().get("privacy", 0))

func _form_available() -> bool:
	return bool(_status().get("form", false))

func _load_form(loaded: Callable, failed: Callable) -> void:
	if bridge == null:
		failed.call("no_bridge")
		return
	_form_handlers.append(["load", loaded, failed])
	bridge.umpLoadForm()

func _on_form_loaded(result: String) -> void:
	var at := _form_handlers.find_custom(func(h): return h[0] == "load")
	if at < 0:
		return
	var handlers: Array = _form_handlers.pop_at(at)
	if result == "ok":
		handlers[1].call(true)
	else:
		handlers[2].call(result)

func _on_form_closed(result: String) -> void:
	var at := _form_handlers.find_custom(func(h): return h[0] == "show")
	if at >= 0:
		_form_handlers.pop_at(at)[1].call(result)

## UMP's own canRequestAds(): the stored choice, from this start's request
## or an earlier one, allows ads. A teen also needs, where GDPR applies,
## consent to TCF purpose 1. Without the bridge, false.
func can_request_ads() -> bool:
	var status := _status()
	if not bool(status.get("can_request", false)):
		return false
	if _teen() and int(status.get("gdpr", -1)) == 1 and String(status.get("purpose1", "")) != "1":
		return false
	return true

func _on_rewarded_consent() -> void:
	if _held_back(_on_rewarded_consent):
		return
	_rewarded_consent_updated = true
	_log("refresh_ok form_available=%s" % _form_available())
	if _consent_status() == CONSENT_REQUIRED and _form_available():
		_load_form(
			func(form): _show_form(form, func(_error): _refresh_rewarded_consent()),
			func(_error):
				_log("form_load_failed")
				_refresh_rewarded_consent())
	else:
		_refresh_rewarded_consent()

## The request failed (offline, say): only an earlier valid choice lets ads run.
func _on_rewarded_consent_failed(_error) -> void:
	if _held_back(_on_rewarded_consent_failed.bind(_error)):
		return
	_rewarded_consent_updated = true
	_log("refresh_failed")
	_refresh_rewarded_consent()

func _rewarded_only_can_request() -> bool:
	return _rewarded_consent_updated and can_request_ads() and _eligible()

## This start's consent answer is in and it rules ads out (a UK 13-15 player
## who declined, say): rewarded entries hide instead of failing on tap (1.1.9).
func ads_blocked() -> bool:
	return _rewarded_consent_updated and not _rewarded_only_can_request()

## QA builds: the Ad Inspector needs the SDK running; it never starts the
## SDK itself, so it is offered only once ads were allowed and started (1.1.9).
func ad_inspector_available() -> bool:
	return qa and bridge != null and started and _rewarded_only_can_request()

func _refresh_rewarded_consent() -> void:
	_log("status")
	if _rewarded_only_can_request():
		if not started:
			_start_ads()
		else:
			_load_rewarded()
	else:
		_log("ads_paused")
		_drop_loaded("paused")
	rewarded_availability_changed.emit()

## A consent form that finishes loading while the preview is open shows after it.
func _show_form(form, dismissed: Callable) -> void:
	if _held_back(_show_form.bind(form, dismissed)):
		return
	_log("form_shown")
	_form_handlers.append(["show", func(error):
		_log("form_dismissed")
		consent_form_closed.emit()
		dismissed.call(error)])
	if bridge:
		bridge.umpShowForm()

func _start_ads() -> void:
	if started or _held_back(_start_ads):
		return
	_log("sdk_init")
	if _sdk_ready:
		_on_ads_ready()
		return
	if _on_ads_ready in _waiting_for_sdk:
		return
	_waiting_for_sdk.append(_on_ads_ready)
	if _waiting_for_sdk.size() == 1 and bridge:
		var treatment := String(age_config.get("treatment", ""))
		var rating := String(age_config.get("max_rating", ""))
		_qa_line("ADS config_set %s (before the SDK starts)" % String(bridge.adsInitialize(treatment, rating)))

func _on_ads_ready_signal(readback: String) -> void:
	_qa_line("ADS sdk_ready readback %s" % readback)
	_on_sdk_initialized(null)

static func _on_sdk_initialized(_status) -> void:
	_sdk_ready = true
	var pending := _waiting_for_sdk.duplicate()
	_waiting_for_sdk.clear()
	for callback in pending:
		if callback.is_valid():
			callback.call()

func _on_ads_ready() -> void:
	if not is_inside_tree() or _held_back(_on_ads_ready):
		return
	_log("sdk_ready")
	started = true
	_load_rewarded()

## The configuration the next request inherits matches this player's: a
## teen's must read back CHILD (or nothing loads).
func _config_ok() -> bool:
	if bridge == null:
		return false
	var readback := String(bridge.adsConfiguration())
	_qa_line("ADS readback before_load %s" % readback)
	if not _teen():
		return true
	return readback.contains("treatment=" + String(age_config.treatment).to_upper()) and readback.contains("rating=" + String(age_config.get("max_rating", "")))

## Whether the settings page should offer "Privacy options" (only where
## the consent SDK says the player must be able to change their choice).
func privacy_options_required() -> bool:
	return _privacy_status() == PRIVACY_REQUIRED

func show_privacy_options() -> void:
	_log("privacy_options_shown")
	if bridge:
		bridge.umpShowPrivacyOptions()

func _on_privacy_closed(_result: String) -> void:
	_log("privacy_options_closed")
	_refresh_rewarded_consent()

## Back from the background, or coverage changed: a loaded ad that may no
## longer be shown is dropped.
func revoke(why: String) -> void:
	if _rewarded_only_can_request():
		return
	_drop_loaded(why)
	rewarded_availability_changed.emit()

func _drop_loaded(why: String) -> void:
	if _rewarded_ready:
		_rewarded_ready = false
		if bridge:
			bridge.rewardedDiscard()
		_qa_line("ADS loaded_ad_dropped %s" % why)

func can_show_coin_rewarded() -> bool:
	return _rewarded_ready and not _coin_showing and _rewarded_only_can_request()

## Ads are allowed here but the next video is still loading (or waiting to
## retry): the daily-coins button says "loading", not "unavailable" (1.1.9).
func coin_rewarded_loading() -> bool:
	return started and not _rewarded_ready and not _coin_showing and _rewarded_only_can_request()

func show_coin_rewarded(done: Callable) -> void:
	if not can_show_coin_rewarded():
		done.call("unavailable")
		return
	_coin_showing = true
	_show_loaded_rewarded(func(result: String):
		_coin_showing = false
		done.call(result)
		rewarded_availability_changed.emit())

func has_rewarded() -> bool:
	return _rewarded_ready and _rewarded_only_can_request()

## Shows the loaded rewarded ad; done receives the result after dismissal.
func show_rewarded(done: Callable) -> void:
	if not has_rewarded():
		if not _rewarded_only_can_request():
			_drop_loaded("not_allowed_at_show")
		_load_rewarded()
		done.call(false)
		return
	_show_loaded_rewarded(func(result: String): done.call(result == "earned"))

## Settles exactly once, on every way an ad can end: "earned" when the
## reward was earned and the ad closed (the reward may come up to
## reward_grace_seconds after the close); "cancelled" when it closed without
## one; "failed" when it could not show, the bridge failed, or nothing at all
## came back within show_timeout_seconds. Back in the game with no close, the
## ad counts as closed after resume_grace_seconds. Later events are ignored.
func _show_loaded_rewarded(done: Callable) -> void:
	_rewarded_ready = false
	var st := {"earned": false, "closed": false, "heard": false, "settled": false}
	var settle := func(result: String):
		if st.settled:
			return
		st.settled = true
		_showing = Callable()
		_showing_number = -1
		_early_events.clear()
		_qa_line("ADS closed result=%s" % result)
		_load_rewarded()
		done.call(result)
	var closed := func():
		if st.closed:
			return
		st.closed = true
		if st.earned:
			settle.call("earned")
		else:
			_after(reward_grace_seconds, func(): settle.call("earned" if st.earned else "cancelled"))
	_showing = func(event: String):
		if st.settled:
			return
		match event:
			"shown":
				st.heard = true
				_qa_line("ADS shown")
			"earned":
				st.heard = true
				st.earned = true
				_qa_line("ADS reward_earned")
				if st.closed:
					settle.call("earned")
			"closed":
				st.heard = true
				closed.call()
			"resumed":
				# The game is in front again: the ad is gone even if its close
				# never comes.
				if st.heard and not st.closed:
					_after(resume_grace_seconds, func(): closed.call())
			"timeout":
				if not st.heard:
					settle.call("failed")
			_:
				settle.call("failed")
	if bridge == null:
		settle.call("failed")
		return
	_showing_number = 0
	_early_events.clear()
	var number = bridge.rewardedShow()
	if st.settled:
		return
	_showing_number = int(number) if (number is int or number is float) and int(number) > 0 else -1
	if _showing_number < 0:
		settle.call("failed")
		return
	var early := _early_events.duplicate()
	_early_events.clear()
	for event in early:
		_on_rewarded_event(event)
	if not st.settled:
		_after(show_timeout_seconds, func(): if _showing.is_valid(): _showing.call("timeout"))

## "<number> <event> [detail]": only the ad on screen settles. A failure the
## bridge could not number (an older bridge without an activity) can only be
## the ad being asked for now.
func _on_rewarded_event(event: String) -> void:
	if not _showing.is_valid():
		return
	var head := event.get_slice(" ", 0)
	if _showing_number == 0:
		_early_events.append(event)
		return
	if not head.is_valid_int():
		_showing.call("failed")
	elif int(head) == _showing_number:
		_showing.call(event.get_slice(" ", 1))

## `step` after `seconds` of game time (at once when out of the tree).
func _after(seconds: float, step: Callable) -> void:
	if is_inside_tree() and seconds > 0.0:
		get_tree().create_timer(seconds).timeout.connect(step)
	else:
		step.call()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED and _showing.is_valid() and _showing_number > 0:
		_showing.call("resumed")

## Rewarded-only builds never load an interstitial; the player is never kept waiting.
func show_interstitial(done: Callable) -> void:
	done.call()

func _load_rewarded() -> void:
	if not started or _loading_rewarded or _rewarded_ready or not _rewarded_only_can_request():
		return
	if _held_back(_load_rewarded):
		return
	if not _config_ok():
		_log("rewarded_load_blocked config_mismatch")
		return
	_log("rewarded_load")
	_loading_rewarded = true
	if String(qa_settings().get("simulate", "none")) == "offline":
		_loading_rewarded = false
		_log("rewarded_load_failed simulated_offline")
		get_tree().create_timer(RETRY_SECONDS).timeout.connect(_load_rewarded)
		return
	bridge.rewardedLoad(rewarded_unit)

func _on_rewarded_loaded(readback: String) -> void:
	_loading_rewarded = false
	if not _rewarded_only_can_request():
		_log("rewarded_loaded discarded")
		if bridge:
			bridge.rewardedDiscard()
	else:
		_log("rewarded_loaded")
		_qa_line("ADS request_config_at_load %s" % readback)
		_rewarded_ready = true
	rewarded_availability_changed.emit()

func _on_rewarded_failed(_code: String) -> void:
	_loading_rewarded = false
	_log("rewarded_load_failed")
	if is_inside_tree():
		get_tree().create_timer(RETRY_SECONDS).timeout.connect(_load_rewarded)

# ---------------------------------------------------------------- QA builds

static func qa_settings() -> Dictionary:
	if not qa or not FileAccess.file_exists(QA_CONFIG):
		return {}
	var settings = JSON.parse_string(FileAccess.get_file_as_string(QA_CONFIG))
	return settings if settings is Dictionary else {}

static func qa_save(settings: Dictionary) -> void:
	if not qa:
		return
	var f := FileAccess.open(QA_CONFIG, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings))

## QA builds: Google's Ad Inspector (requests, age signals).
func open_ad_inspector() -> void:
	if ad_inspector_available():
		bridge.openAdInspector()

## One step of the consent and loading order, with the statuses UMP reports
## then (QA builds only; no ad unit, app or device id is ever written).
func _log(step: String) -> void:
	if not qa:
		return
	var status := _status()
	var c := int(status.get("consent", 0))
	var o := int(status.get("privacy", 0))
	_qa_line("UMP %s consentStatus=%s privacyOptions=%s canRequestAds=%s gdpr=%s purpose1=%s teen=%s" % [step,
		CONSENT_NAMES[c] if c >= 0 and c < CONSENT_NAMES.size() else str(c),
		PRIVACY_NAMES[o] if o >= 0 and o < PRIVACY_NAMES.size() else str(o),
		bool(status.get("can_request", false)), status.get("gdpr", -1), status.get("purpose1", ""), _teen()])

static func _qa_line(line: String) -> void:
	if not qa:
		return
	print(line)
	qa_lines.append("%.1f %s" % [Time.get_ticks_msec() / 1000.0, line])
	if qa_lines.size() > 60:
		qa_lines.pop_front()
