extends Node
## Real ads through Google AdMob (addons/admob, Poing Studios plugin). Only
## loaded by AdService on Android when the plugin's native side is present;
## the plugin's classes print errors on other platforms, so nothing else in
## the game refers to them.
##
## Start-up follows Google's order: ask the consent SDK (UMP) for the
## player's consent status, show its form where the law requires it (EEA,
## UK, Switzerland, regulated US states), then, only when the stored choice
## allows ads, initialise the ads SDK and keep one rewarded and one
## interstitial ad loaded ahead. That gate is the Android UMP SDK's own
## canRequestAds(), read only once this start's request has finished: when
## it fails (offline, say) an earlier valid choice still counts; without one,
## ads stay off until a later start. The game's own terms are a separate step
## (Popups.privacy) and never stand in for this.
##
## QA builds (feature "qa") only: user://qa_ump.json picks UMP's debug region
## (this device registered as a UMP test device), turns this start's answer
## into a failure (the real request still runs to the end first), simulates
## offline ad loads, or resets the stored consent at the next start; every
## consent and loading step is logged, never with an ad, app or device id.
## The QA APK is debuggable, so a device script can write that file with
## `adb shell run-as <package> cp ... files/qa_ump.json` before a cold start
## (Godot 4.7 ignores launch-intent arguments on the exported launcher).

## Google's test ad units, used until data/ads.json names real ones.
const TEST_REWARDED := "ca-app-pub-3940256099942544/5224354917"
const TEST_INTERSTITIAL := "ca-app-pub-3940256099942544/1033173712"
const RETRY_SECONDS := 30.0
const QA_CONFIG := "user://qa_ump.json"
## UMP 4.0.0's DebugGeography values; the bridge passes the number through
## (its own enum stops at NOT_EEA).
const QA_GEOGRAPHY := {"real": 0, "eea": 1, "us_state": 3, "other": 4}

signal rewarded_availability_changed
## A consent form was answered: the player may later change it in settings.
signal consent_form_closed

static var qa := OS.has_feature("qa")
static var qa_lines: Array[String] = []
## The UMP SDK's ConsentInformation (a JavaObject), reached once.
static var _ump_information = null
static var _native_noted := false

var _rewarded_only := false
var _rewarded_consent_updated := false
var _coin_showing := false
var rewarded_unit := TEST_REWARDED
var interstitial_unit := TEST_INTERSTITIAL
var started := false
static var _sdk_ready := false
static var _waiting_for_sdk: Array[Callable] = []

var _rewarded: RewardedAd
var _interstitial: InterstitialAd
var _loading_rewarded := false
var _loading_interstitial := false
var _held: Array[Callable] = []
## "Preview purchases" is open (AdService.paused): consent forms, the SDK's
## start-up and ad loading wait, then carry on in order once it closes.
var paused := false:
	set(value):
		paused = value
		while not paused and not _held.is_empty():
			_held.pop_front().call()

## True while the preview is open; `step` then runs once it closes.
func _held_back(step: Callable) -> bool:
	if paused and step not in _held:
		_held.append(step)
	return paused

func start() -> void:
	if FileAccess.file_exists("res://data/ads.json"):
		var cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/ads.json"))
		if cfg is Dictionary:
			rewarded_unit = String(cfg.get("rewarded", "")) if String(cfg.get("rewarded", "")) != "" else TEST_REWARDED
			interstitial_unit = String(cfg.get("interstitial", "")) if String(cfg.get("interstitial", "")) != "" else TEST_INTERSTITIAL
	_request_consent(_on_consent_info, _on_consent_failed)

func start_rewarded_test() -> void:
	start_rewarded_only(TEST_REWARDED)

## Rewarded-only placements never load an interstitial.
func start_rewarded_only(unit: String) -> void:
	_rewarded_only = true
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
	_log("refresh region=%s" % settings.get("geography", "real"))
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

func _consent_request(settings: Dictionary) -> ConsentRequestParameters:
	var request := ConsentRequestParameters.new()
	var geography := int(QA_GEOGRAPHY.get(String(settings.get("geography", "real")), 0))
	if geography != 0:
		var debug := ConsentDebugSettings.new()
		debug.debug_geography = geography as DebugGeography.Values
		# This device as a UMP test device: the hash of its Android id, never shown.
		debug.test_device_hashed_ids.append(OS.get_unique_id().md5_text().to_upper())
		request.consent_debug_settings = debug
	return request

func _update_consent(request: ConsentRequestParameters, answered: Callable, failed: Callable) -> void:
	UserMessagingPlatform.consent_information.update(request, answered, failed)

func _reset_consent() -> void:
	UserMessagingPlatform.consent_information.reset()

func _consent_status() -> int:
	return UserMessagingPlatform.consent_information.get_consent_status()

func _privacy_status() -> int:
	return UserMessagingPlatform.consent_information.get_privacy_options_requirement_status()

func _form_available() -> bool:
	return UserMessagingPlatform.consent_information.get_is_consent_form_available()

func _load_form(loaded: Callable, failed: Callable) -> void:
	UserMessagingPlatform.load_consent_form(loaded, failed)

## UMP's own canRequestAds(), read from the Android SDK (the bridge has no
## call for it): the stored choice, from this start's request or an earlier
## one, allows ads. Wherever the SDK cannot be reached, it is false.
func can_request_ads() -> bool:
	return _native_can_request_ads()

func _native_can_request_ads() -> bool:
	var info = _ump_consent_information()
	if info == null:
		return false
	var answer = info.canRequestAds()
	if qa and not _native_noted:
		_native_noted = true
		_qa_line("UMP native canRequestAds returns %s" % type_string(typeof(answer)))
	return java_bool(answer)

func _ump_consent_information():
	if _ump_information == null and Engine.has_singleton("AndroidRuntime"):
		var runtime = Engine.get_singleton("AndroidRuntime")
		var ump = JavaClassWrapper.wrap("com.google.android.ump.UserMessagingPlatform")
		var context = runtime.getApplicationContext() if runtime != null else null
		if ump != null and context != null:
			_ump_information = ump.getConsentInformation(context)
	return _ump_information

## A Java boolean comes back through JavaClassWrapper as an int (1 or 0), and
## comparing an int with true is an error in Godot 4, so both forms are read.
static func java_bool(answer) -> bool:
	return (answer is bool and answer) or (answer is int and answer != 0)

func _on_rewarded_consent() -> void:
	if _held_back(_on_rewarded_consent):
		return
	_rewarded_consent_updated = true
	_log("refresh_ok form_available=%s" % _form_available())
	if _consent_status() == ConsentInformation.ConsentStatus.REQUIRED and _form_available():
		_load_form(
			func(form: ConsentForm): _show_form(form, func(_error): _refresh_rewarded_consent()),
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
	return _rewarded_consent_updated and can_request_ads()

func _refresh_rewarded_consent() -> void:
	_log("status")
	if _rewarded_only_can_request():
		if not started:
			_start_ads()
		else:
			_load_rewarded()
	else:
		_log("ads_paused")
		if _rewarded != null:
			_rewarded.destroy()
			_rewarded = null
	rewarded_availability_changed.emit()

## A consent form that finishes loading while the preview is open shows after it.
func _show_form(form: ConsentForm, dismissed: Callable) -> void:
	if _held_back(_show_form.bind(form, dismissed)):
		return
	_log("form_shown")
	form.show(func(error):
		_log("form_dismissed")
		consent_form_closed.emit()
		dismissed.call(error))

func _on_consent_info() -> void:
	if _held_back(_on_consent_info):
		return
	_log("refresh_ok form_available=%s" % _form_available())
	if not _form_available():
		_start_if_allowed()
		return
	_load_form(func(form: ConsentForm):
		if _consent_status() == ConsentInformation.ConsentStatus.REQUIRED:
			_show_form(form, func(_e): _start_if_allowed())
		else:
			_start_if_allowed()
	, func(_e): _start_if_allowed())

func _on_consent_failed(_error) -> void:
	if _held_back(_on_consent_failed.bind(_error)):
		return
	_log("refresh_failed")
	_start_if_allowed()

func _start_if_allowed() -> void:
	_log("status")
	if can_request_ads():
		_start_ads()
	else:
		_log("ads_paused")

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
	if _waiting_for_sdk.size() == 1:
		var listener := OnInitializationCompleteListener.new()
		listener.on_initialization_complete = _on_sdk_initialized
		MobileAds.initialize(listener)

static func _on_sdk_initialized(_status: InitializationStatus) -> void:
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
	if not _rewarded_only:
		_load_interstitial()

## Whether the settings page should offer "Privacy options" (only where
## the consent SDK says the player must be able to change their choice).
func privacy_options_required() -> bool:
	return _privacy_status() == ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED

func show_privacy_options() -> void:
	_log("privacy_options_shown")
	UserMessagingPlatform.show_privacy_options_form(func(_error):
		_log("privacy_options_closed")
		if _rewarded_only:
			_refresh_rewarded_consent())

func can_show_coin_rewarded() -> bool:
	return _rewarded_only and _rewarded != null and not _coin_showing and _rewarded_only_can_request()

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
	return _rewarded != null

## Shows the loaded rewarded ad; done receives the result after dismissal.
func show_rewarded(done: Callable) -> void:
	if _rewarded == null:
		_load_rewarded()
		done.call(false)
		return
	_show_loaded_rewarded(func(result: String): done.call(result == "earned"))

func _show_loaded_rewarded(done: Callable) -> void:
	var ad := _rewarded
	_rewarded = null
	var earned := [false]
	var settled := [false]
	var finish := func(result: String):
		if settled[0]:
			return
		settled[0] = true
		ad.full_screen_content_callback = FullScreenContentCallback.new()
		ad.destroy()
		_load_rewarded()
		done.call(result)
	var listener := OnUserEarnedRewardListener.new()
	listener.on_user_earned_reward = func(_item): earned[0] = true
	ad.full_screen_content_callback.on_ad_dismissed_full_screen_content = func():
		finish.call("earned" if earned[0] else "cancelled")
	ad.full_screen_content_callback.on_ad_failed_to_show_full_screen_content = func(_error):
		finish.call("failed")
	ad.show(listener)

## Shows the loaded interstitial if there is one; `done` runs afterwards
## (at once when none is ready: the player is never kept waiting).
func show_interstitial(done: Callable) -> void:
	if _interstitial == null:
		_load_interstitial()
		done.call()
		return
	var ad := _interstitial
	_interstitial = null
	ad.full_screen_content_callback.on_ad_dismissed_full_screen_content = func():
		ad.destroy()
		_load_interstitial()
		done.call()
	ad.full_screen_content_callback.on_ad_failed_to_show_full_screen_content = func(_e):
		ad.destroy()
		_load_interstitial()
		done.call()
	ad.show()

func _load_rewarded() -> void:
	if not started or _loading_rewarded or _rewarded != null or (_rewarded_only and not _rewarded_only_can_request()):
		return
	if _held_back(_load_rewarded):
		return
	_log("rewarded_load")
	_loading_rewarded = true
	if String(qa_settings().get("simulate", "none")) == "offline":
		_loading_rewarded = false
		_log("rewarded_load_failed simulated_offline")
		get_tree().create_timer(RETRY_SECONDS).timeout.connect(_load_rewarded)
		return
	var cb := RewardedAdLoadCallback.new()
	cb.on_ad_loaded = func(ad: RewardedAd):
		_loading_rewarded = false
		if _rewarded_only and not _rewarded_only_can_request():
			_log("rewarded_loaded discarded")
			ad.destroy()
		else:
			_log("rewarded_loaded")
			_rewarded = ad
		rewarded_availability_changed.emit()
	cb.on_ad_failed_to_load = func(_e):
		_loading_rewarded = false
		_log("rewarded_load_failed")
		get_tree().create_timer(RETRY_SECONDS).timeout.connect(_load_rewarded)
	RewardedAdLoader.new().load(rewarded_unit, AdRequest.new(), cb)

func _load_interstitial() -> void:
	if not started or _rewarded_only or _loading_interstitial or _interstitial != null or _held_back(_load_interstitial):
		return
	_loading_interstitial = true
	var cb := InterstitialAdLoadCallback.new()
	cb.on_ad_loaded = func(ad: InterstitialAd):
		_loading_interstitial = false
		_interstitial = ad
	cb.on_ad_failed_to_load = func(_e):
		_loading_interstitial = false
		get_tree().create_timer(RETRY_SECONDS).timeout.connect(_load_interstitial)
	InterstitialAdLoader.new().load(interstitial_unit, AdRequest.new(), cb)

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

## One step of the consent and loading order, with the statuses UMP reports
## then (QA builds only; no ad unit, app or device id is ever written).
func _log(step: String) -> void:
	if not qa:
		return
	var consent: Array = ConsentInformation.ConsentStatus.keys()
	var options: Array = ConsentInformation.PrivacyOptionsRequirementStatus.keys()
	var c := _consent_status()
	var o := _privacy_status()
	var allowed := can_request_ads()
	_qa_line("UMP %s consentStatus=%s privacyOptions=%s canRequestAds=%s" % [step,
		consent[c] if c >= 0 and c < consent.size() else str(c),
		options[o] if o >= 0 and o < options.size() else str(o), allowed])

static func _qa_line(line: String) -> void:
	print(line)
	qa_lines.append("%.1f %s" % [Time.get_ticks_msec() / 1000.0, line])
	if qa_lines.size() > 60:
		qa_lines.pop_front()
