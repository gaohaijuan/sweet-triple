extends SceneTree
## godot --headless --path . --script res://tests/progression_economy_tests.gd
## Uses isolated fixture files and the authored levels, never a player's save.

const Profile = preload("res://scripts/meta/profile.gd")
const App = preload("res://scripts/ui/app.gd")
const TIERS := [[1, 4, 4], [11, 60, 10], [21, 105, 15], [31, 150, 20], [41, 200, 20], [51, 250, 20], [61, 290, 20], [71, 330, 20], [81, 370, 20], [91, 410, 20]]
# Independent acceptance totals: starting coins + wins + all eligible chests.
# Each entry is [coins without doubling, coins with doubling, booster count].
const TOTALS := {
	50: {1: [8478, 16756, 11], 2: [9467, 18734, 13], 3: [12132, 24064, 15]},
	100: {1: [31868, 63536, 23], 2: [34197, 68194, 26], 3: [39962, 79724, 30]},
}

var economy: Dictionary
var house: Dictionary
var shell
var checks := 0
var failures: Array[String] = []
var summaries: Array = []
var paths: Array[String] = []
var report_path := ""

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("FAIL: ", label)

func fixture(label: String, definition: Dictionary = {}) -> Profile:
	var path := "user://progression-economy-043-%s.json" % label
	paths.append(path)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var p := Profile.new(economy if definition.is_empty() else definition, path)
	p.load_or_create(1_800_000_000)
	return p

func _init() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--report="):
			report_path = argument.trim_prefix("--report=")
	economy = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	house = JSON.parse_string(FileAccess.get_file_as_string("res://data/house.json"))
	shell = App.new()
	shell.levels = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels.json")).levels
	_tier_boundaries()
	_legacy_formula()
	_authored_totals()
	_legacy_save()
	_fifty_star_house_budget()
	_house_budget(false)
	_house_budget(true)
	shell.free()
	for path in paths:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var report := {"checks": checks, "failures": failures.size(), "errors": failures, "progression": summaries, "environment": "Real Profile, authored level difficulty, isolated test saves; no check-in, free gifts or player saves"}
	if not report_path.is_empty():
		var file := FileAccess.open(report_path, FileAccess.WRITE)
		if file:
			file.store_string(JSON.stringify(report, "  "))
		else:
			check(false, "write requested report")
	print(JSON.stringify(report))
	quit(1 if not failures.is_empty() else 0)

func _tier_boundaries() -> void:
	var p := fixture("boundaries")
	var snapshot: Dictionary = p.data.duplicate(true)
	for index in TIERS.size():
		var tier: Array = TIERS[index]
		var first := int(tier[0])
		var last := int(TIERS[index + 1][0]) - 1 if index + 1 < TIERS.size() else 100
		for level in [first, last]:
			for stars in range(0, 4):
				for difficulty in ["normal", "hard", "super"]:
					var multiplier := 1.5 if difficulty == "hard" else (2.0 if difficulty == "super" else 1.0)
					var expected := int((int(tier[1]) + int(tier[2]) * stars) * multiplier)
					var actual: int = p.win_reward(level, stars, difficulty)
					check(actual == expected, "level %d / %d stars / %s pays %d, got %d" % [level, stars, difficulty, expected, actual])
	check(p.data == snapshot, "reward preview never changes wallet, stars or progression")
	check(p.win_reward(-99, 3) == 16 and p.win_reward(0, 3) == 16, "levels below one preview introductory rewards")
	check(p.win_reward(101, 3) == 470 and p.win_reward(10000, 3, "super") == 940, "levels beyond one hundred use the last tier")
	var before: int = p.data.coins
	var actual: int = p.record_win(21, 2, "hard")
	check(actual == 202 and p.data.coins == before + actual, "record_win credits the computed tier reward once and truncates the multiplied result")
	check(p.data.unlocked == 22 and int(p.data.stars["21"]) == 2, "tiered wins preserve normal unlock and star settlement")

func _legacy_formula() -> void:
	var legacy: Dictionary = economy.duplicate(true)
	legacy.win_coins.erase("tiers")
	var p := fixture("missing-tiers", legacy)
	check(p.win_reward(99, 3, "hard") == 24 and p.record_win(99, 3, "super") == 32, "missing tiers retain legacy base/per_star at every level")
	legacy.win_coins.tiers = []
	var empty := fixture("empty-tiers", legacy)
	check(empty.win_reward(51, 2) == 12, "empty tiers retain legacy formula")
	legacy.win_coins.erase("tiers")
	legacy.win_coins.base = 5
	legacy.win_coins.per_star = 2
	var odd := fixture("integer-rounding", legacy)
	check(odd.win_reward(1, 0, "hard") == 7 and odd.win_reward(1, 1, "hard") == 10 and odd.win_reward(1, 3, "hard") == 16, "fractional hard rewards truncate only after multiplying")
	check(odd.win_reward(1, 3, "super") == 22 and odd.win_reward(1, 3, "unknown") == 11, "super multiplier and unknown-difficulty normal fallback remain compatible")

func _booster_total(p: Profile) -> int:
	var total := 0
	for kind in p.data.boosters:
		total += p.booster_count(kind)
	return total

## 1.2.3 adds house.seen / house.current (empty for an old save); drop them
## when they hold those defaults so older saves still compare field by field.
func _without_new_house_fields(d: Dictionary) -> Dictionary:
	var out := d.duplicate(true)
	if out.has("house") and out.house is Dictionary:
		if out.house.get("seen", null) == []:
			out.house.erase("seen")
		if out.house.get("current", null) == "":
			out.house.erase("current")
	return out

func _same_saved_values(first: Dictionary, second: Dictionary) -> bool:
	# JSON restores numeric Variants as floats. Compare the persisted values
	# after the same JSON conversion, while testing integer claim IDs separately.
	return JSON.parse_string(JSON.stringify(first)) == JSON.parse_string(JSON.stringify(second))

# The reward popup grants its base reward before opening; its successful
# double callback adds exactly one more copy of that reward through Profile.
func _double_reward(p: Profile, reward: Dictionary, doubled: bool) -> void:
	if not doubled or reward.is_empty():
		return
	p.add_coins(int(reward.get("coins", 0)))
	for kind in reward.get("boosters", {}):
		p.add_booster(kind, int(reward.boosters[kind]))

func _settle(p: Profile, level: int, stars: int, doubled: bool) -> void:
	var difficulty: String = shell.difficulty(level - 1)
	var coins: int = p.record_win(level, stars, difficulty)
	if doubled:
		p.add_coins(coins)
	_double_reward(p, p.claim_chapter_chest(level), doubled)
	if stars == 3:
		_double_reward(p, p.claim_perfect_chest(level, difficulty, [2, 2]), doubled)
	while p.can_open_chest():
		_double_reward(p, p.open_chest(2), doubled)

func _authored_totals() -> void:
	check(shell.levels.size() == 100, "acceptance totals cover all one hundred authored levels")
	var counts := {"normal": 0, "hard": 0, "super": 0}
	for level in range(1, 101):
		counts[shell.difficulty(level - 1)] += 1
		if level == 50:
			check(counts == {"normal": 34, "hard": 5, "super": 11}, "first fifty use authored difficulty tiers")
	check(counts == {"normal": 64, "hard": 15, "super": 21}, "all one hundred use authored difficulty tiers")
	for count in [50, 100]:
		for stars in range(1, 4):
			for doubled in [false, true]:
				var p := fixture("totals-%d-%d-%s" % [count, stars, str(doubled)])
				for level in range(1, count + 1):
					_settle(p, level, stars, doubled)
				var expected: Array = TOTALS[count][stars]
				var multiplier := 2 if doubled else 1
				var label := "%d levels / %d stars / double=%s" % [count, stars, str(doubled)]
				check(p.data.coins == expected[1 if doubled else 0], label + ": exact cumulative coins")
				check(_booster_total(p) == int(expected[2]) * multiplier, label + ": exact cumulative boosters")
				check(p.booster_count("move_out") == (count / 10) * multiplier and p.booster_count("shuffle") == ((count / 10) + (count * stars / 30)) * multiplier and p.booster_count("undo") == 0, label + ": chapter and random-shuffle booster composition")
				check(int(p.data.unlocked) == count + 1 and p.total_stars() == count * stars, label + ": progression and stars")
				check(p.data.chapter_chests.size() == count / 10 and p.data.perfect_chests.size() == (count if stars == 3 else 0) and int(p.data.chests_opened) == count * stars / 30, label + ": all eligible chests claimed once")
				summaries.append({"levels": count, "stars": stars, "double": doubled, "coins": p.data.coins, "boosters": _booster_total(p)})

func _legacy_save() -> void:
	var old_economy: Dictionary = economy.duplicate(true)
	old_economy.win_coins.erase("tiers")
	var old := fixture("legacy-save", old_economy)
	old.data.coins = 777
	old.data.boosters = {"undo": 8, "move_out": 6, "shuffle": 12, "extra_slot": 2, "magnet": 5}
	old.data.unlocked = 37
	old.data.stars = {"1": 3, "10": 2, "36": 1}
	old.data.perfect_chests = [1]
	old.data.chapter_chests = [10]
	old.data.house = {"placed": {"living": {"sofa": {"item": "sofa_cream", "color": 2}}}, "owned": ["sofa_cream"], "rewarded": []}
	old.save()
	check(FileAccess.file_exists(old.path), "legacy fixture can be saved in the isolated test user directory")
	if not FileAccess.file_exists(old.path):
		return
	var resumed := Profile.new(economy, old.path)
	resumed.load_or_create(1_800_000_010)
	check(_same_saved_values(_without_new_house_fields(resumed.data), old.data), "loading a 0.4.2 save preserves every saved field without retroactive coins")
	check(resumed.claim_perfect_chest(1, "normal", []).is_empty() and resumed.claim_chapter_chest(10).is_empty() and resumed.data.coins == 777, "old claimed chests cannot be reclaimed after tier upgrade")
	var coins: int = resumed.record_win(37, 2, shell.difficulty(36))
	check(coins == 190 and resumed.data.coins == 967 and resumed.data.unlocked == 38, "old save continues at level thirty-seven using its new reward")
	check(int(resumed.data.stars["1"]) == 3 and int(resumed.data.stars["36"]) == 1 and resumed.data.boosters == old.data.boosters and _without_new_house_fields(resumed.data).house == old.data.house, "continuing keeps past stars, inventory and furniture")
	resumed.save()
	var reopened := Profile.new(economy, old.path)
	reopened.load_or_create(1_800_000_020)
	check(reopened.data.coins == 967 and reopened.data.unlocked == 38 and _same_saved_values(reopened.data, resumed.data), "subsequent reload does not reset or backfill progression rewards")

func _fifty_star_house_budget() -> void:
	var p := fixture("fifty-three-star-house")
	for level in range(1, 51):
		_settle(p, level, 3, false)
	check(p.data.coins == 12132, "fifty three-star wins and all chests without doubling earn approximately twelve thousand coins")
	var room: Dictionary = house.rooms[0]
	var total_price := 0
	for slot in room.slots:
		# The dearest style on sale (an unpriced new style is not for sale).
		var priced: Array = slot.items.filter(func(it): return it.get("price") != null)
		var item: Dictionary = priced[priced.size() - 1]
		total_price += int(item.price)
		check(p.house_place(room.id, slot.id, item), "fifty three-star wins fund highest-price %s without other spending" % slot.id)
	check(total_price == 12090 and p.data.coins == 42, "highest-price room is just affordable at fifty with a forty-two-coin reserve")
	check(p.house_progress(room) == Vector2i(10, 10) and p.house_reward_ready(room), "all ten slots are filled before any room completion bonus")
	summaries.append({"scenario": "fifty three-star wins without doubling or other spending", "house_price": total_price, "reserve_before_house_reward": p.data.coins})

func _house_budget(doubled: bool) -> void:
	var p := fixture("house-budget-%s" % str(doubled))
	var bought := 0
	for level in range(1, 101):
		if level > 10:
			var kind := ""
			for candidate in ["move_out", "shuffle", "undo"]:
				if p.booster_count(candidate) > 0:
					kind = candidate
					break
			if kind.is_empty():
				check(p.buy_booster("shuffle"), "budget can buy a shuffle before level %d / double=%s" % [level, str(doubled)])
				bought += 1
				kind = "shuffle"
			check(p.use_booster(kind), "budget consumes one booster before level %d / double=%s" % [level, str(doubled)])
		_settle(p, level, 3 if level <= 10 else 2, doubled)
		if level == 50:
			check(p.data.coins == (16674 if doubled else 5437), "fifty-level mixed-run balance reflects actual booster purchases")
			check(p.can_afford(12090) == doubled, "at fifty, mixed run funds highest-price room only when rewards were doubled")
	check(bought == (42 if doubled else 66), "hundred-level mixed two-star run buys only missing boosters")
	check(p.data.coins == (62614 if doubled else 24657), "hundred-level mixed budget includes actual booster spending and timely chests")
	var before: int = p.data.coins
	var total_price := 0
	var room: Dictionary = house.rooms[0]
	# Everything on sale: 30 pieces (in 1.2.1 the mint bow curtain took the
	# mint gingham one's place and its 160 price).
	for slot in room.slots:
		for item in slot.items:
			if item.get("price") == null:
				continue
			total_price += int(item.price)
			check(p.house_place(room.id, slot.id, item), "hundred-level mixed run can collect %s / double=%s" % [item.id, str(doubled)])
	check(total_price == 19870 and p.data.coins == before - 19870 and p.data.coins == (42744 if doubled else 4787), "collecting all thirty decorations leaves a positive reserve before completion rewards")
	check(p.data.house.owned.size() == 30 and p.house_progress(room) == Vector2i(10, 10), "hundred-level mixed run owns all thirty items and fills all ten slots")
	var remaining: int = p.data.coins
	var reward := p.claim_house_reward(room)
	check(int(reward.get("coins", 0)) == 500 and p.data.coins == remaining + 500 and p.claim_house_reward(room).is_empty(), "room completion grants its unchanged reward once after all purchases")
	summaries.append({"scenario": "first ten three-star, next ninety two-star, one booster per later level", "double": doubled, "boosters_bought": bought, "house_price": total_price, "reserve_before_house_reward": remaining})
