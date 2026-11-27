extends Node
## Play data for tuning after launch, through GameAnalytics (addons/GameAnalytics,
## official Godot SDK). Only a store build with keys in data/analytics.json
## sends anything; the Windows preview writes the same events to
## user://analytics_preview.log so they can be checked; every other build,
## and a device without the SDK (it ships for 64-bit Android only), does nothing.
##
## Events:
##   level_NNN start / complete (score = stars) / fail       progression
##   level:lost:<reason>, level:revive, level:boosters, economy:coins   design
##   booster:<kind>[:gift], house:<slot>:<item>, ad_free:<placement>   design
##   rewarded video show / reward_received                    ad events
##   in-app purchases with Play's price and currency          business

const CONFIG := "res://data/analytics.json"
const PREVIEW_LOG := "user://analytics_preview.log"

var _ga: Object = null
var _preview := false

func setup(version: String) -> void:
	if OS.has_feature("windows_preview"):
		_preview = true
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
	_ga = Engine.get_singleton("GameAnalytics")
	_ga.configureBuild(version)
	_ga.init(game_key, secret_key)

func enabled() -> bool:
	return _ga != null or _preview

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
	if _preview:
		_write("purchase %s %d %s" % [product_id, cents, currency])
	elif _ga:
		_ga.addBusinessEvent(currency, cents, "iap", product_id, "shop", {})

static func _level(level: int) -> String:
	return "level_%03d" % level

func _progress(status: String, level: int, score: int) -> void:
	if muted:
		return
	var options := {"score": score} if score >= 0 else {}
	if _preview:
		_write("progression %s %s %s" % [status, _level(level), options])
	elif _ga:
		_ga.addProgressionEvent(status, _level(level), "", "", options)

func _design(event_id: String, value: Variant = null) -> void:
	if muted:
		return
	var options := {"value": float(value)} if value != null else {}
	if _preview:
		_write("design %s %s" % [event_id, options])
	elif _ga:
		_ga.addDesignEvent(event_id, options)

func _ad(action: String, placement: String) -> void:
	if muted:
		return
	if _preview:
		_write("ad %s rewarded_video %s" % [action, placement])
	elif _ga:
		_ga.addAdEvent(action, "rewarded_video", "admob", placement, {})

func _write(line: String) -> void:
	var f := FileAccess.open(PREVIEW_LOG, FileAccess.READ_WRITE if FileAccess.file_exists(PREVIEW_LOG) else FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line("%s %s" % [Time.get_datetime_string_from_system(), line])
