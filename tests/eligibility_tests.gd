extends SceneTree
## Who may see ads (Eligibility): the region is known only when the SIM and
## the current network agree on one country (no SIM, two SIMs, a missing or
## conflicting country, or roaming: unknown); 18 or older takes the adult
## path anywhere; a teen band takes restricted ads only where the region's
## row opens that whole band; under 13, "prefer not to say" and no answer
## never get ads. Play statistics only for 18 or older who turned them on.

const Eligibility = preload("res://scripts/services/eligibility.gd")

var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok: failures.append(what)

func _run() -> void:
	var cases := [
		[{}, "", "no_signal"],
		[{"error": "no_telephony"}, "", "no_signal"],
		[{"sim": "gb", "network": "gb", "sims": 2}, "", "multi_sim"],
		[{"sim": "", "network": "gb", "sims": 0}, "", "missing"],
		[{"sim": "gb", "network": "", "sims": 1}, "", "missing"],
		[{"sim": "gb", "network": "fr", "sims": 1}, "", "conflict"],
		[{"sim": "gb", "network": "gb", "sims": 1, "roaming": true}, "", "conflict"],
		[{"sim": "gb", "network": "gb", "sims": 1, "roaming": false}, "gb", "sim_network"],
	]
	for c in cases:
		var r := Eligibility.region(c[0])
		check(r.country == c[1] and r.why == c[2], "region %s -> %s/%s (got %s)" % [c[0], c[1], c[2], r])
	var open := {"rows": [{"countries": ["gb"], "13_15": true, "16_17": true}, {"countries": ["dk"], "13_15": false, "16_17": true}]}
	for country in ["", "gb", "us"]:
		check(Eligibility.ads_mode("18_plus", country, {}) == "adult", "18 or older: the adult path (%s)" % country)
	for band in ["under_13", "unknown", ""]:
		check(Eligibility.ads_mode(band, "gb", open) == "none", "%s: never ads" % band)
	check(Eligibility.ads_mode("13_15", "gb", open) == "teen" and Eligibility.ads_mode("16_17", "gb", open) == "teen", "an open row: restricted ads for both bands")
	check(Eligibility.ads_mode("13_15", "dk", open) == "none" and Eligibility.ads_mode("16_17", "dk", open) == "teen", "a row open for 16-17 only (Denmark: consent from 15)")
	check(Eligibility.ads_mode("16_17", "us", open) == "none", "a region without a row: none")
	check(Eligibility.ads_mode("16_17", "", open) == "none", "an unknown region: none")
	check(Eligibility.ads_mode("13_15", "gb", {}) == "none", "no rules: none")
	# The shipped rules (1.0.0): the UK opens both bands; Denmark's 13-15
	# crosses its consent age of 15 and stays closed; every open row carries
	# CHILD, G and its sources.
	var shipped := Eligibility.load_rules()
	check(Eligibility.ads_mode("13_15", "gb", shipped) == "teen" and Eligibility.ads_mode("16_17", "gb", shipped) == "teen", "UK: both bands get restricted ads")
	check(Eligibility.teen_config("13_15", "gb", shipped) == {"treatment": "child", "max_rating": "G", "under_age": false}, "UK: CHILD treatment, G cap, UMP not told under the consent age (13 there)")
	check(Eligibility.ads_mode("13_15", "dk", shipped) == "none", "Denmark 13-15: no request (consent age 15)")
	var dk: Array = shipped.get("rows", []).filter(func(r): return "dk" in r.get("countries", []))
	check(not dk.is_empty() and Eligibility.ads_mode("16_17", "dk", shipped) == ("teen" if bool(dk[0].get("16_17", false)) else "none"), "Denmark 16-17: as its row says")
	for country in ["us", "de", "fr", "in", "kr", "br", "jp", "cn"]:
		check(Eligibility.ads_mode("13_15", country, shipped) == "none" and Eligibility.ads_mode("16_17", country, shipped) == "none", "%s: no row, no teen ads" % country)
	for row in shipped.get("rows", []):
		if bool(row.get("13_15", false)) or bool(row.get("16_17", false)):
			check(row.get("treatment") == "child" and row.get("max_rating") == "G" and not row.get("basis", []).is_empty(), "open row %s: CHILD, G and its sources" % row.get("id"))
	for band in ["under_13", "13_15", "16_17", "unknown", ""]:
		check(not Eligibility.analytics_ok(band, "granted"), "statistics: none for %s" % band)
	check(Eligibility.analytics_ok("18_plus", "granted") and not Eligibility.analytics_ok("18_plus", "declined") and not Eligibility.analytics_ok("18_plus", ""), "statistics: 18 or older who turned them on")
	print("eligibility_tests: %d checks, %d failures" % [checks, failures.size()])
	for f in failures:
		print("FAIL ", f)
	quit(0 if failures.is_empty() else 1)
