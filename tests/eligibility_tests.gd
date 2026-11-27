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
	# This build opens no teen row (restricted ads come with the certified SDK).
	var shipped := Eligibility.load_rules()
	var opened: Array = shipped.get("rows", []).filter(func(r): return bool(r.get("13_15", false)) or bool(r.get("16_17", false)))
	check(opened.is_empty(), "this build opens no teen row (%s)" % [opened])
	for band in ["under_13", "13_15", "16_17", "unknown", ""]:
		check(not Eligibility.analytics_ok(band, "granted"), "statistics: none for %s" % band)
	check(Eligibility.analytics_ok("18_plus", "granted") and not Eligibility.analytics_ok("18_plus", "declined") and not Eligibility.analytics_ok("18_plus", ""), "statistics: 18 or older who turned them on")
	print("eligibility_tests: %d checks, %d failures" % [checks, failures.size()])
	for f in failures:
		print("FAIL ", f)
	quit(0 if failures.is_empty() else 1)
