extends Node
## One interface for Android AdMob ads.
##
## A store build (feature tag "store", the "Google Play" preset) uses the
## production units in data/ads_store.json and only ever loads rewarded ads:
## no interstitial is requested or shown. Every other build keeps Google's
## test units from data/ads.json.
##
## Age (13+ worldwide release): nothing of the ads SDK or Google's consent
## SDK (UMP) starts until the player has answered the neutral age question.
## 18 or older: the adult path. 13-15 or 16-17 where the region rules cover
## that band (Eligibility, data/teen_rules.json): restricted ads, CHILD
## treatment and the G cap set before the SDK starts. Everyone else, and
## anyone not asked yet, gets no consent request, no SDK start-up and no ad;
## the game plays on for free. Ads come from play-services-ads (Google
## Play's Families Self-Certified Ads SDK list) through CandyAds, which does
## nothing on its own at launch: every UMP and ads call comes from
## gma_backend.gd, which is only created here.

const DailyCoinAds = preload("res://scripts/services/daily_coin_ads.gd")
const STORE_CONFIG := "res://data/ads_store.json"
const QA_REWARDED := "ca-app-pub-3940256099942544/5224354917"   # Google's test unit

signal ad_finished(placement: String, rewarded: bool)
## The player answered a consent form (they can change it in settings later).
signal consent_form_closed

var overlay_parent: Control
var busy := false
## Returns true when the player bought "remove ads": rewarded ads then grant
## at once and interstitials are skipped.
var ad_free := Callable()
var backend: Node
var _booster_test := false
var store := OS.has_feature("store")
## Windows preview builds have no ad SDK: this stand-in plays the "ad" so
## every rewarded button can be seen and tried there. Never set on Android.
## Callable(placement: String, done: Callable(result: String)).
var preview := Callable()
## Bought "remove ads": every rewarded offer grants at once, no video
## (the purchase flag only, not a build without ads).
var ads_removed := Callable()
## "Preview purchases" is open: no ad is loaded or played. Ad Skip bought in
## the preview still pays at once; any other offer pays nothing. A video the
## player watched before it opened is theirs: its result waits and settles on
## their own save once the preview closes.
var paused := false:
	set(value):
		paused = value
		if backend:
			backend.paused = value
		while not paused and not _held.is_empty():
			_held.pop_front().call()
var _held: Array[Callable] = []
var _was_muted := false
var _muting := false
## Real ads could run here (Android, the plugin present, ads on in this build).
var _can_start := false
## How ads run for this player: "adult" (consent request, then ads),
## "teen" (restricted: TEEN treatment, content cap T; Eligibility) or "none".
var mode := "none"
## Whether a teen is still covered right now (SIM and network re-read);
## checked before a teen ad loads or shows and when the game comes back.
var teen_still_ok: Callable
## A covered teen's request settings from the region row:
## {"treatment": "child", "max_rating": "G", "under_age": bool}.
var teen_config := {}

## Select the platform backend without requesting or showing an ad at startup;
## `ads_mode` ("adult" or "teen"; true = "adult") lets it start now, else it
## waits for the age answer.
func setup(enabled := true, ads_mode: Variant = false) -> void:
	mode = ("adult" if ads_mode else "none") if ads_mode is bool else String(ads_mode)
	_booster_test = OS.is_debug_build() and OS.has_feature("admob_rewarded_test")
	var decision := start_decision(OS.get_name() == "Android" and Engine.has_singleton("CandyAds"), enabled or _booster_test, mode != "none")
	_can_start = decision != "off"
	if decision == "start":
		_create_backend()
	_age_line("start %s mode=%s" % [decision, mode])
	if OS.has_feature("qa") and Engine.has_singleton("CandyAds"):
		print("ADS launch init_provider_present=%s" % Engine.get_singleton("CandyAds").initProviderPresent())

## "off": no real ads in this build or on this device; "wait_age": not until
## the player says 18 or older; "start": consent request and ads now.
static func start_decision(platform_ok: bool, enabled: bool, age_ok: bool) -> String:
	if not platform_ok or not enabled:
		return "off"
	return "start" if age_ok else "wait_age"

## Whether the age question matters here (real ads could run).
func age_gate_applies() -> bool:
	return _can_start

## The player answered 18 or older: consent request and ads start now.
func start_for_adult() -> void:
	mode = "adult"
	if _can_start and backend == null:
		_create_backend()
	_age_line("answered 18_plus")

## A teen whose region and age band are covered: restricted ads start now.
func start_for_teen() -> void:
	mode = "teen"
	if _can_start and backend == null:
		_create_backend()
	_age_line("answered teen mode=teen")

## Back from the background: a teen no longer covered keeps no cached ad.
func recheck() -> void:
	if mode == "teen" and backend and backend.has_method("revoke") and teen_still_ok.is_valid() and not bool(teen_still_ok.call()):
		backend.revoke("resume")

## Any other answer (younger, or "prefer not to say"): nothing starts.
func note_answer(band: String) -> void:
	_age_line("answered %s" % band)

func _create_backend() -> void:
	backend = load("res://scripts/services/gma_backend.gd").new()
	if mode == "teen":
		backend.age_config = teen_config
		backend.eligible_now = func(): return not teen_still_ok.is_valid() or bool(teen_still_ok.call())
	add_child(backend)
	backend.consent_form_closed.connect(func(): consent_form_closed.emit())
	_start_backend()

## QA builds: the age step in the device log, beside the UMP lines.
func _age_line(step: String) -> void:
	if OS.has_feature("qa"):
		print("AGE %s ads_backend=%s" % [step, "created" if backend != null else "none"])

func _start_backend() -> void:
	if _booster_test:
		backend.start_rewarded_test()
	elif store:
		# A QA build of the store package plays Google's test ads only.
		# Adults use the unit whose AdMob mediation group also asks Unity Ads
		# (bidding); covered teens use a unit served by AdMob alone, because the
		# Unity adapter does not yet carry the age-restricted (CHILD) treatment.
		var unit := QA_REWARDED if OS.has_feature("qa") and not qa_production_units() else store_unit(mode)
		if unit == "":
			backend.queue_free()
			backend = null
			return
		backend.start_rewarded_only(unit)
	else:
		backend.start()

## The production ad ids, or {} when the file is missing or they do not
## belong together (a test unit or another publisher's unit never ships).
static func store_config() -> Dictionary:
	if not FileAccess.file_exists(STORE_CONFIG):
		return {}
	var cfg = JSON.parse_string(FileAccess.get_file_as_string(STORE_CONFIG))
	if not cfg is Dictionary:
		return {}
	var app_id := String(cfg.get("app_id", "")).strip_edges()
	var unit := String(cfg.get("rewarded", "")).strip_edges()
	if not DailyCoinAds._valid_rewarded_config(app_id, unit, false):
		return {}
	var out := {"app_id": app_id, "rewarded": unit}
	var teen := String(cfg.get("rewarded_teen", "")).strip_edges()
	if teen != unit and DailyCoinAds._valid_rewarded_config(app_id, teen, false):
		out["rewarded_teen"] = teen
	return out

## QA mediation check only: a QA build made with the production App ID (and
## the production package) may load the production units when
## user://qa_ump.json says "units": "production", on registered test devices,
## to see Unity Ads bid through the AdMob mediation group.
static func qa_production_units() -> bool:
	return OS.has_feature("qa") and OS.has_feature("qa_mediation") \
		and String(load("res://scripts/services/gma_backend.gd").qa_settings().get("units", "")) == "production"

## The production rewarded unit for this ads mode: "teen" gets the AdMob-only
## unit (never the mediated one; none at all if it is missing), else the adult
## unit.
static func store_unit(ads_mode: String) -> String:
	var cfg := store_config()
	if ads_mode == "teen":
		return String(cfg.get("rewarded_teen", ""))
	return String(cfg.get("rewarded", ""))

## Whether settings should show "Privacy options" (consent may be changed).
func privacy_options_required() -> bool:
	return backend != null and backend.privacy_options_required()

func show_privacy_options() -> void:
	if backend:
		backend.show_privacy_options()

func _skip() -> bool:
	return ad_free.is_valid() and bool(ad_free.call())

func _removed() -> bool:
	return ads_removed.is_valid() and bool(ads_removed.call())

func can_offer_rewarded(placement := "") -> bool:
	if _removed() or paused:
		return true
	if backend == null:
		return preview.is_valid()
	# Consent answered and ads ruled out: no entry that could only fail.
	if backend.has_method("ads_blocked") and backend.ads_blocked():
		return false
	return backend != null and (not _booster_test or placement == "booster")

## Reward only the native playback completion. A hidden or stale button
## cannot yield a free reward when the ad backend is unavailable.
func show_rewarded(placement: String, done: Callable) -> void:
	if busy or not can_offer_rewarded(placement):
		done.call(false)
		return
	if _removed():
		# A preview reward is no ad event.
		if not paused:
			ad_finished.emit(placement, true)
		_age_line("reward placement=%s result=free_ad_skip" % placement)
		done.call(true)
		return
	if paused:
		_toast("预览模式不播放广告")
		done.call(false)
		return
	if backend == null:
		_preview(placement, done)
		return
	_real(placement, done)

func _preview(placement: String, done: Callable) -> void:
	busy = true
	preview.call(placement, func(result: String):
		busy = false
		_settle(func():
			ad_finished.emit(placement, result == "earned")
			done.call(result == "earned")))

## Interstitial between levels; done always runs afterwards.
func show_interstitial(done: Callable) -> void:
	if busy or store or paused or _booster_test or _skip() or backend == null:
		done.call()
		return
	busy = true
	_mute(true)
	backend.show_interstitial(func():
		_mute(false)
		busy = false
		ad_finished.emit("interstitial", false)
		done.call())

func _real(placement: String, done: Callable) -> void:
	if not backend.has_rewarded():
		backend.show_rewarded(func(_e): pass)
		_toast("广告加载失败,请稍后再试")
		done.call(false)
		return
	busy = true
	_mute(true)
	backend.show_rewarded(func(earned: bool):
		_mute(false)
		busy = false
		_age_line("reward placement=%s mode=%s earned=%s" % [placement, mode, earned])
		_settle(func():
			ad_finished.emit(placement, earned)
			done.call(earned)))

func _settle(result: Callable) -> void:
	if paused:
		_held.append(result)
	else:
		result.call()

## Game sound off while an ad plays its own.
func _mute(on: bool) -> void:
	if on and not _muting:
		_was_muted = AudioServer.is_bus_mute(0)
		_muting = true
		AudioServer.set_bus_mute(0, true)
	elif not on and _muting:
		AudioServer.set_bus_mute(0, _was_muted)
		_muting = false

func _exit_tree() -> void:
	_mute(false)

func _toast(text: String) -> void:
	if is_instance_valid(overlay_parent) and overlay_parent.has_method("toast"):
		overlay_parent.toast(text)
