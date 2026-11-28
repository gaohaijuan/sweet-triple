extends Node
## Real ads through Google AdMob (addons/admob, Poing Studios plugin). Only
## loaded by AdService on Android when the plugin's native side is present;
## the plugin's classes print errors on other platforms, so nothing else in
## the game refers to them.
##
## Start-up follows Google's order: ask the consent SDK (UMP) for the
## player's consent status, show its form where the law requires it (EEA,
## UK, Switzerland), then initialise the ads SDK and keep one rewarded and
## one interstitial ad loaded ahead.

## Google's test ad units, used until data/ads.json names real ones.
const TEST_REWARDED := "ca-app-pub-3940256099942544/5224354917"
const TEST_INTERSTITIAL := "ca-app-pub-3940256099942544/1033173712"
const RETRY_SECONDS := 30.0

signal rewarded_availability_changed

var _rewarded_only := false
var _rewarded_consent_updated := false
var _coin_showing := false
var rewarded_unit := TEST_REWARDED
var interstitial_unit := TEST_INTERSTITIAL
var started := false

var _rewarded: RewardedAd
var _interstitial: InterstitialAd
var _loading_rewarded := false
var _loading_interstitial := false

func start() -> void:
	if FileAccess.file_exists("res://data/ads.json"):
		var cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/ads.json"))
		if cfg is Dictionary:
			rewarded_unit = String(cfg.get("rewarded", "")) if String(cfg.get("rewarded", "")) != "" else TEST_REWARDED
			interstitial_unit = String(cfg.get("interstitial", "")) if String(cfg.get("interstitial", "")) != "" else TEST_INTERSTITIAL
	UserMessagingPlatform.consent_information.update(ConsentRequestParameters.new(), _on_consent_info, func(_e): _start_ads())

func start_rewarded_test() -> void:
	start_rewarded_only(TEST_REWARDED)

## Rewarded-only placements never load an interstitial.
func start_rewarded_only(unit: String) -> void:
	_rewarded_only = true
	rewarded_unit = unit
	UserMessagingPlatform.consent_information.update(
		ConsentRequestParameters.new(), _on_rewarded_consent, func(_error): pass)

func _on_rewarded_consent() -> void:
	_rewarded_consent_updated = true
	var info := UserMessagingPlatform.consent_information
	if info.get_consent_status() == ConsentInformation.ConsentStatus.REQUIRED and info.get_is_consent_form_available():
		UserMessagingPlatform.load_consent_form(
			func(form: ConsentForm): form.show(func(_error): _refresh_rewarded_consent()),
			func(_error): _refresh_rewarded_consent())
	else:
		_refresh_rewarded_consent()

func _rewarded_only_can_request() -> bool:
	if not _rewarded_consent_updated:
		return false
	var status := UserMessagingPlatform.consent_information.get_consent_status()
	return status in [ConsentInformation.ConsentStatus.NOT_REQUIRED, ConsentInformation.ConsentStatus.OBTAINED]

func _refresh_rewarded_consent() -> void:
	if _rewarded_only_can_request():
		if not started:
			_start_ads()
		else:
			_load_rewarded()
	elif _rewarded != null:
		_rewarded.destroy()
		_rewarded = null
	rewarded_availability_changed.emit()

func _on_consent_info() -> void:
	if not UserMessagingPlatform.consent_information.get_is_consent_form_available():
		_start_ads()
		return
	UserMessagingPlatform.load_consent_form(func(form: ConsentForm):
		if UserMessagingPlatform.consent_information.get_consent_status() == ConsentInformation.ConsentStatus.REQUIRED:
			form.show(func(_e): _start_ads())
		else:
			_start_ads()
	, func(_e): _start_ads())

func _start_ads() -> void:
	if started:
		return
	started = true
	MobileAds.initialize()
	_load_rewarded()
	if not _rewarded_only:
		_load_interstitial()

## Whether the settings page should offer "Privacy options" (only where
## the consent SDK says the player must be able to change their choice).
func privacy_options_required() -> bool:
	return UserMessagingPlatform.consent_information.get_privacy_options_requirement_status() == ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED

func show_privacy_options() -> void:
	UserMessagingPlatform.show_privacy_options_form(func(_error):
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
	_loading_rewarded = true
	var cb := RewardedAdLoadCallback.new()
	cb.on_ad_loaded = func(ad: RewardedAd):
		_loading_rewarded = false
		if _rewarded_only and not _rewarded_only_can_request():
			ad.destroy()
		else:
			_rewarded = ad
		rewarded_availability_changed.emit()
	cb.on_ad_failed_to_load = func(_e):
		_loading_rewarded = false
		get_tree().create_timer(RETRY_SECONDS).timeout.connect(_load_rewarded)
	RewardedAdLoader.new().load(rewarded_unit, AdRequest.new(), cb)

func _load_interstitial() -> void:
	if not started or _loading_interstitial or _interstitial != null:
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
