extends Node
## A stand-in for the CandyAds bridge in tests: UMP answers "ads allowed";
## showing an ad records it, and the test plays that ad's events
## (`play("earned")`, `play("closed")`, `play("show_failed 0")`).

signal ump_updated(result: String)
signal ump_form_loaded(result: String)
signal ump_form_closed(result: String)
signal privacy_form_closed(result: String)
signal ads_ready(readback: String)
signal rewarded_loaded(readback: String)
signal rewarded_failed(code: String)
signal rewarded_event(event: String)

var status := {"consent": 3, "privacy": 1, "can_request": true, "form": false, "gdpr": 0, "purpose1": ""}
var shows := 0
var loads := 0
var discards := 0

func umpUpdate(_under_age: bool, _geography: int, _device: String) -> void: pass
func umpStatus() -> String: return JSON.stringify(status)
func umpLoadForm() -> void: pass
func umpShowForm() -> void: pass
func umpShowPrivacyOptions() -> void: pass
func umpReset() -> void: pass
func adsInitialize(_treatment: String, _rating: String) -> String: return ""
func adsConfiguration() -> String: return "treatment=UNSPECIFIED rating=unset tfcd=-1 tfua=-1"
func rewardedLoad(_unit: String) -> void: loads += 1
func rewardedDiscard() -> void: discards += 1
func rewardedShow() -> int:
	shows += 1
	return shows
func openAdInspector() -> void: pass
func initProviderPresent() -> bool: return false

## An event of the ad shown `number` (the latest by default).
func play(event: String, number := -1) -> void:
	rewarded_event.emit("%d %s" % [shows if number < 0 else number, event])
