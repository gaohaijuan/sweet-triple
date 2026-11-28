extends RefCounted
## Who may see ads, and how, from the age answer and, for teens, the region
## rules (data/teen_rules.json, one row per region group and age band, each
## with its basis; closed unless the row says otherwise).
## - 18 or older: the adult path (consent request, then ads) as before.
## - 13-15 or 16-17: restricted ads (TEEN treatment, content cap T) only
##   where the SIM country and the current network country agree on one
##   region whose row opens that whole band; no SIM, two SIMs, a missing or
##   conflicting country, or roaming: no ads.
## - 12 or under, "prefer not to say", not answered: no ads.
## The countries are read on the device, never stored or sent.

const RULES := "res://data/teen_rules.json"
const TEEN_BANDS := ["13_15", "16_17"]

static func load_rules() -> Dictionary:
	if not FileAccess.file_exists(RULES):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(RULES))
	return parsed if parsed is Dictionary else {}

## The one country the SIM and the network agree on, or "" with the reason.
static func region(signals: Dictionary) -> Dictionary:
	if signals.is_empty() or signals.has("error"):
		return {"country": "", "why": "no_signal"}
	if int(signals.get("sims", 0)) > 1:
		return {"country": "", "why": "multi_sim"}
	var sim := String(signals.get("sim", ""))
	var network := String(signals.get("network", ""))
	if sim.is_empty() or network.is_empty():
		return {"country": "", "why": "missing"}
	if sim != network or bool(signals.get("roaming", false)):
		return {"country": "", "why": "conflict"}
	return {"country": sim, "why": "sim_network"}

## "adult", "teen" or "none".
static func ads_mode(band: String, country: String, rules: Dictionary) -> String:
	if band == "18_plus":
		return "adult"
	if band in TEEN_BANDS and teen_open(band, country, rules):
		return "teen"
	return "none"

## Whether the region's row opens this whole age band.
static func teen_open(band: String, country: String, rules: Dictionary) -> bool:
	if country.is_empty() or not band in TEEN_BANDS:
		return false
	for row in rules.get("rows", []):
		if row is Dictionary and country in row.get("countries", []):
			return bool(row.get(band, false))
	return false

## A covered teen's ad settings from the region row: the age treatment and
## content cap for every request (CHILD and G unless the row is stricter
## still), and whether UMP is told the player is under the age of consent.
static func teen_config(band: String, country: String, rules: Dictionary) -> Dictionary:
	for row in rules.get("rows", []):
		if row is Dictionary and country in row.get("countries", []):
			return {"treatment": String(row.get("treatment", "child")), "max_rating": String(row.get("max_rating", "G")),
				"under_age": bool(row.get("under_age_of_consent", {}).get(band, true))}
	return {"treatment": "child", "max_rating": "G", "under_age": true}

## Play statistics: only a player who said 18 or older and turned them on.
static func analytics_ok(band: String, choice: String) -> bool:
	return band == "18_plus" and choice == "granted"
