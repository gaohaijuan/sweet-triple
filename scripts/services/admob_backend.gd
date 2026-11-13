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
	_load_interstitial()

## Whether the settings page should offer "Privacy options" (only where
## the consent SDK says the player must be able to change their choice).
func privacy_options_required() -> bool:
	return UserMessagingPlatform.consent_information.get_privacy_options_requirement_status() == ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED

func show_privacy_options() -> void:
	UserMessagingPlatform.show_privacy_options_form(func(_e): pass)

func has_rewarded() -> bool:
	return _rewarded != null

## Shows the loaded rewarded ad; `done(earned)` runs once it is closed.
func show_rewarded(done: Callable) -> void:
	if _rewarded == null:
		_load_rewarded()
		done.call(false)
		return
	var ad := _rewarded
	_rewarded = null
	var earned := [false]
	var listener := OnUserEarnedRewardListener.new()
	listener.on_user_earned_reward = func(_item): earned[0] = true
	ad.full_screen_content_callback.on_ad_dismissed_full_screen_content = func():
		ad.destroy()
		_load_rewarded()
		done.call(earned[0])
	ad.full_screen_content_callback.on_ad_failed_to_show_full_screen_content = func(_e):
		ad.destroy()
		_load_rewarded()
		done.call(false)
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
	if not started or _loading_rewarded or _rewarded != null:
		return
	_loading_rewarded = true
	var cb := RewardedAdLoadCallback.new()
	cb.on_ad_loaded = func(ad: RewardedAd):
		_loading_rewarded = false
		_rewarded = ad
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
