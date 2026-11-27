extends Node
## Play data for tuning after launch, through GameAnalytics (addons/GameAnalytics,
## official Godot SDK). Only a store build with keys in data/analytics.json
## (written into the build copy only, never into the repository) sends
## anything; the Windows preview writes the same events to
## user://analytics_preview.log so they can be checked; every other build,
## and a device without the SDK (it ships for 64-bit Android only), does nothing.
##
## Nothing reaches GameAnalytics unless the player said 18 or older and
## turned statistics on themselves (an optional switch on the first-launch
## popup, and in settings); turning it off stops it at once and it never
## starts again until turned back on (GameAnalytics' developer policy:
## consent before any data is sent). Before it starts its advertising-ID
## tracking is turned off (CandyBridge); it uses a random install ID, sends
## no automatic error reports, and never the player's age range.
##
## Events:
##   level_NNN start / complete (score = stars) / fail       progression
##   level:lost:<reason>, level:revive, level:boosters, economy:coins   design
##   booster:<kind>[:gift], house:<slot>:<item>, ad_free:<placement>   design
##   rewarded video show / reward_received                    ad events
##   in-app purchases with Play's price and currency          business

const CONFIG := "res://data/analytics.json"
const NativeBridge = preload("res://scripts/services/native_bridge.gd")

## The SDK started; `user_id` is the install ID to keep for a deletion request.
signal started(user_id: String)
const PREVIEW_LOG := "user://analytics_preview.log"

var _ga: Object = null       # the SDK once started
var _sdk: Object = null      # the SDK, not started until the player allows it
var _keys: Array = []
var _version := ""
var _on := false
var _preview := false

## `allowed`: the player agreed to the current policy and left the switch on.
func setup(version: String, allowed := false) -> void:
	if OS.has_feature("windows_preview"):
		_preview = true
		_on = allowed
		_write("session %s" % version)
		return
	if not OS.has_feature("store") or not Engine.has_singleton("GameAnalytics"):
		return
	var cfg = JSON.parse_string(FileAccess.get_file_as_string(CONFIG)) if FileAccess.file_exists(CONFIG) else null
	if not cfg is Dictionary:
		return
	var game_key := String(cfg.get("game_key", "")).strip_edges()
	var secret_key := String(cfg.get("secret_key", "")).strip_edges()
	if game_key.is_empty() or secret_key.is_empty():
		return
	use_sdk(Engine.get_singleton("GameAnalytics"), version, game_key, secret_key, allowed)

## The SDK and its keys (tests hand in a stand-in); starts it when allowed.
func use_sdk(sdk: Object, version: String, game_key: String, secret_key: String, allowed: bool) -> void:
	_sdk = sdk
	_version = version
	_keys = [game_key, secret_key]
	allow(allowed)

## Whether this build can send statistics (the settings switch shows then).
func available() -> bool:
	return _sdk != null or _preview

## The player's choice: agreeing at first launch, or the settings switch.
## The first `allow(true)` starts the SDK; later ones turn sending on or off.
func allow(on: bool) -> void:
	_on = on
	if _preview:
		_write("statistics %s" % ("on" if on else "off"))
		return
	if _sdk == null:
		return
	if on and _ga == null:
		_ga = _sdk
		if OS.has_feature("qa"):
			# QA builds: the SDK prints each event it sends (logcat), so the
			# fields and identifiers can be checked on a device.
			_ga.setEnabledInfoLog(true)
			_ga.setEnabledVerboseLog(true)
		_qa_line("advertising_id_tracking off=%s" % no_ad_id.call())
		_ga.useRandomizedId(true)
		_ga.setEnabledErrorReporting(false)
		_ga.configureBuild(_version)
		_ga.init(_keys[0], _keys[1])
		_qa_line("init build=%s" % _version)
		started.emit(user_id())
	elif _ga != null:
		_ga.setEnabledEventSubmission(on)
		_qa_line("submission %s" % ("on" if on else "off"))

## Turns GameAnalytics' advertising-ID tracking off before it starts (the
## bridge reaches its Java side; tests hand in a stand-in).
var no_ad_id: Callable = func(): return NativeBridge.ga_no_ad_id()

func enabled() -> bool:
	return (_ga != null or _preview) and _on

## The random ID GameAnalytics keeps for this install ("" before it starts),
## for a player who asks for their data to be deleted.
func user_id() -> String:
	return String(_ga.getUserId()) if _ga != null else ""

## QA builds: each step in the device log, beside the AGE and UMP lines.
func _qa_line(step: String) -> void:
	if OS.has_feature("qa"):
		print("ANALYTICS %s" % step)

## "Preview purchases" is running: nothing played there is reported.
var muted := false

func level_start(level: int) -> void:
	_progress("start", level, -1)

## `boosters` counts the uses in this round; `coins` is the wallet afterwards.
func level_complete(level: int, stars: int, boosters: int, coins: int) -> void:
	_progress("complete", level, stars)
	_design("level:boosters:%s" % _level(level), boosters)
	_design("economy:coins:%s" % _level(level), coins)

## The board was lost (tray full, candle, stuck); the player may still revive.
func level_lost(level: int, reason: String) -> void:
	_design("level:lost:%s:%s" % [reason, _level(level)])

func level_revived(level: int) -> void:
	_design("level:revive:%s" % _level(level))

## The attempt ended without a win: restart or leave after a loss.
func level_fail(level: int) -> void:
	_progress("fail", level, -1)

func booster_used(kind: String, gifted: bool) -> void:
	_design("booster:%s%s" % [kind, ":gift" if gifted else ""])

func house_placed(slot: String, item: String) -> void:
	_design("house:%s:%s" % [slot, item])

## One rewarded offer settled. `free` is a remove-ads buyer's instant reward.
func rewarded(placement: String, earned: bool, free := false) -> void:
	if free:
		_design("ad_free:%s" % placement)
		return
	_ad("show", placement)
	if earned:
		_ad("reward_received", placement)

func purchase(product_id: String, offer: Dictionary) -> void:
	if muted:
		return
	var currency := String(offer.get("price_currency_code", "USD"))
	var cents := int(round(float(offer.get("price_amount_micros", 0)) / 10000.0))
	if _preview and _on:
		_write("purchase %s %d %s" % [product_id, cents, currency])
	elif _ga and _on:
		_ga.addBusinessEvent(currency, cents, "iap", product_id, "shop", {})

static func _level(level: int) -> String:
	return "level_%03d" % level

func _progress(status: String, level: int, score: int) -> void:
	if muted:
		return
	var options := {"score": score} if score >= 0 else {}
	if _preview and _on:
		_write("progression %s %s %s" % [status, _level(level), options])
	elif _ga and _on:
		_ga.addProgressionEvent(status, _level(level), "", "", options)

func _design(event_id: String, value: Variant = null) -> void:
	if muted:
		return
	var options := {"value": float(value)} if value != null else {}
	if _preview and _on:
		_write("design %s %s" % [event_id, options])
	elif _ga and _on:
		_ga.addDesignEvent(event_id, options)

func _ad(action: String, placement: String) -> void:
	if muted:
		return
	if _preview and _on:
		_write("ad %s rewarded_video %s" % [action, placement])
	elif _ga and _on:
		_ga.addAdEvent(action, "rewarded_video", "admob", placement, {})

func _write(line: String) -> void:
	var f := FileAccess.open(PREVIEW_LOG, FileAccess.READ_WRITE if FileAccess.file_exists(PREVIEW_LOG) else FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line("%s %s" % [Time.get_datetime_string_from_system(), line])
