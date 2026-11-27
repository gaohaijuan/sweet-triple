extends RefCounted
## Candy House's own Android bridge (android_bridge/CandyBridge.java, built
## into the Gradle build by the build scripts): the SIM and network
## countries for the age and region rules, and the GameAnalytics install ID
## read without starting that SDK. On every other platform, and in a build
## without it, every call answers empty.

const NAME := "CandyBridge"

static func available() -> bool:
	return Engine.has_singleton(NAME)

static func _bridge() -> Object:
	return Engine.get_singleton(NAME) if available() else null

## {"sim", "network", "sims", "slots", "roaming"} or {} without the bridge.
static func region_signals() -> Dictionary:
	var b := _bridge()
	if b == null:
		return {}
	var parsed = JSON.parse_string(String(b.regionSignals()))
	return parsed if parsed is Dictionary else {}

static func ga_no_ad_id() -> bool:
	var b := _bridge()
	return bool(b.gameAnalyticsNoAdId()) if b else false

## The install ID GameAnalytics last used here ("" when it never ran).
static func ga_stored_id() -> String:
	var b := _bridge()
	if b == null:
		return ""
	var parsed = JSON.parse_string(String(b.gameAnalyticsStoredId()))
	if not parsed is Dictionary:
		return ""
	var random := String(parsed.get("random", ""))
	return random if not random.is_empty() else String(parsed.get("last", ""))
