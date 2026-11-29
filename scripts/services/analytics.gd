extends Node
## Play data for tuning after launch, through Firebase Analytics / GA4
## (android_bridge/CandyAnalytics.java, 1.1.5; GameAnalytics before). Only a
## store build with the bridge (it is built with google-services.json, kept
## outside the repository) sends anything; the Windows preview writes the
## same events to user://analytics_preview.log so they can be checked; every
## other build does nothing.
##
## Nothing is collected unless the player said 18 or older and turned
## statistics on themselves (an optional switch on the first-launch popup,
## and in settings). Collection is off in the manifest and every consent
## type denied until then; turning the switch off (or losing eligibility)
## stops it at once. Only analytics_storage is ever granted; no user ID, no
## advertising ID, never the player's age range.
##
## Events (GA4 names where one exists; level_name like "L007"):
##   level_start {level_name}            level_end {level_name, success, ...}
##   tutorial_begin / tutorial_complete  level_lost / level_revive {level_name, ...}
##   rewarded_ad_complete / rewarded_ad_skipped {placement}   the ad's own result
##   reward_granted {placement, source}  the reward actually credited (ad or Ad Skip)
##   booster_use {booster, gifted}       select_content {content_type, item_id}
##   purchase_granted {product_id}       (Play's in_app_purchase is logged by Firebase)
## ad_impression is not logged here: AdMob linked to Firebase logs it, with revenue.

const NAME := "CandyAnalytics"

## Collection started; `user_id` is Firebase's app instance ID once known
## (kept for a deletion request), "" until Firebase has handed it over.
signal started(user_id: String)
const PREVIEW_LOG := "user://analytics_preview.log"

var _sdk: Object = null      # the bridge (tests hand in a stand-in)
var _version := ""
var _on := false
var _running := false
var _preview := false

## `allowed`: the player agreed to the current policy and left the switch on.
func setup(version: String, allowed := false) -> void:
	if OS.has_feature("windows_preview"):
		_preview = true
		_on = allowed
		_write("session %s" % version)
		return
	if not OS.has_feature("store") or not Engine.has_singleton(NAME):
		return
	use_sdk(Engine.get_singleton(NAME), version, allowed)

## The bridge (tests hand in a stand-in). Not allowed: collection is turned
## off explicitly too (Firebase keeps the last setting across starts).
func use_sdk(sdk: Object, version: String, allowed: bool) -> void:
	_sdk = sdk
	_version = version
	if allowed:
		allow(true)
	else:
		_on = false
		_sdk.stop()
		_qa_line("collection off (not allowed at start)")

## Whether this build can send statistics (the settings switch shows then).
func available() -> bool:
	return _sdk != null or _preview

## The player's choice: agreeing at first launch, or the settings switch,
## or eligibility changing (age answer). On: consent, then collection.
## Off: collection off and consent denied, at once.
func allow(on: bool) -> void:
	_on = on
	if _preview:
		_write("statistics %s" % ("on" if on else "off"))
		return
	if _sdk == null:
		return
	if on and not _running:
		_running = bool(_sdk.start())
		_qa_line("collection on=%s build=%s" % [_running, _version])
		if _running:
			_wait_for_id()
	elif not on and _running:
		_sdk.stop()
		_running = false
		_qa_line("collection off")

## Firebase hands over the app instance ID shortly after collection starts.
func _wait_for_id() -> void:
	for i in 20:
		var id := user_id()
		if not id.is_empty():
			started.emit(id)
			return
		if not is_inside_tree():
			return
		await get_tree().create_timer(0.5).timeout
		if not _running:
			return
	started.emit("")

func enabled() -> bool:
	return (_running or _preview) and _on

## Firebase's app instance ID ("" before collection started), for a player
## who asks for their data to be deleted.
func user_id() -> String:
	return String(_sdk.appInstanceId()) if _sdk != null and _running else ""

## QA builds: each step in the device log, beside the AGE and UMP lines.
func _qa_line(step: String) -> void:
	if OS.has_feature("qa"):
		print("ANALYTICS %s" % step)

## "Preview purchases" is running: nothing played there is reported.
var muted := false

static func level_name(level: int) -> String:
	return "L%03d" % level

func level_start(level: int, tutorial := false) -> void:
	_event("level_start", {"level_name": level_name(level)})
	if tutorial:
		_event("tutorial_begin", {})

## `boosters` counts the uses in this round; `coins` is the wallet afterwards.
func level_complete(level: int, stars: int, boosters: int, coins: int) -> void:
	_event("level_end", {"level_name": level_name(level), "success": true, "stars": stars, "boosters_used": boosters, "coins": coins})
	_reasons.erase(level)

func tutorial_complete() -> void:
	_event("tutorial_complete", {})

var _reasons := {}

## The board was lost (tray full, candle, stuck); the player may still revive.
func level_lost(level: int, reason: String) -> void:
	_reasons[level] = reason
	_event("level_lost", {"level_name": level_name(level), "reason": reason})

func level_revived(level: int) -> void:
	_event("level_revive", {"level_name": level_name(level)})

## The attempt ended without a win: restart or leave after a loss.
func level_fail(level: int) -> void:
	var params := {"level_name": level_name(level), "success": false}
	if _reasons.has(level):
		params.reason = _reasons[level]
	_reasons.erase(level)
	_event("level_end", params)

func booster_used(kind: String, gifted: bool) -> void:
	_event("booster_use", {"booster": kind, "gifted": gifted})

func house_placed(slot: String, item: String) -> void:
	_event("select_content", {"content_type": "house_" + slot, "item_id": item})

## One rewarded ad finished: whether the ad SDK reported the reward earned.
## A remove-ads buyer's instant reward is no ad (reward_granted only).
func rewarded(placement: String, earned: bool, free := false) -> void:
	if free:
		return
	_event("rewarded_ad_complete" if earned else "rewarded_ad_skipped", {"placement": placement})

## The reward of a rewarded offer was actually credited to the player.
func reward_granted(placement: String, ad_skip := false) -> void:
	_event("reward_granted", {"placement": placement, "source": "ad_skip" if ad_skip else "ad"})

func purchase(product_id: String, _offer: Dictionary) -> void:
	_event("purchase_granted", {"product_id": product_id})

## GA4 limits: names up to 40 characters, up to 25 parameters, string values
## up to 100 characters; booleans as 1/0.
static func clean(params: Dictionary) -> Dictionary:
	var out := {}
	for k in params:
		if out.size() >= 25:
			break
		var key := String(k).left(40)
		var v = params[k]
		if v is bool:
			out[key] = 1 if v else 0
		elif v is int or v is float:
			out[key] = v
		else:
			out[key] = String(v).left(100)
	return out

func _event(event_name: String, params: Dictionary) -> void:
	if muted or not _on:
		return
	var p := clean(params)
	if _preview:
		_write("event %s %s" % [event_name.left(40), JSON.stringify(p)])
	elif _running:
		_sdk.logEvent(event_name.left(40), JSON.stringify(p))

func _write(line: String) -> void:
	var f := FileAccess.open(PREVIEW_LOG, FileAccess.READ_WRITE if FileAccess.file_exists(PREVIEW_LOG) else FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line("%s %s" % [Time.get_datetime_string_from_system(), line])
