extends SceneTree
## Profile and economy tests: godot --headless --path . --script res://tests/meta_tests.gd

const Profile = preload("res://scripts/meta/profile.gd")
const Lang = preload("res://scripts/core/lang.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Store = preload("res://scripts/services/purchase_service.gd")

var failures := 0
var checks := 0
var economy: Dictionary

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ", what)

func fresh(now := 1_800_000_000) -> Profile:
	var p := Profile.new(economy, "user://test_profile.json")
	if FileAccess.file_exists(p.path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p.path))
	p.load_or_create(now)
	return p

func _init() -> void:
	economy = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	_coins_and_boosters()
	_lives()
	_wins_and_chests()
	_checkin()
	_ads()
	_purchases()
	_persistence()
	_comeback_gifts()
	_perfect_chests()
	_house()
	_early_rewards_and_purchase_compatibility()
	_language()
	_play_store()
	print("checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

func _coins_and_boosters() -> void:
	var p := fresh()
	check(p.data.coins == 200, "new player starts with 200 coins")
	check(p.booster_count("shuffle") == 0, "new player has no free starting boosters")
	check(not p.spend(201) and p.data.coins == 200, "cannot overspend")
	check(p.buy_booster("shuffle") and p.data.coins == 50 and p.booster_count("shuffle") == 1, "buy shuffle for 150")
	check(p.use_booster("shuffle") and p.booster_count("shuffle") == 0, "use a booster")
	p.data.coins = 565
	check(p.buy_bundle() and p.data.coins == 0 and p.booster_count("undo") == 3, "bundle gives 3 of each")
	check(not p.buy_booster("undo"), "cannot buy without coins")

func _lives() -> void:
	var t := 1_800_000_000
	var p := fresh(t)
	check(p.lives(t) == 5, "starts with full lives")
	p.lose_life(t, 3)
	p.lose_life(t, 10)
	check(p.lives(t) == 5, "levels 1-10 do not cost lives")
	p.lose_life(t, 11)
	check(p.lives(t) == 4, "losing level 11 costs a life")
	check(p.next_life_in(t) == 1800, "next life in 30 minutes")
	check(p.lives(t + 1799) == 4 and p.lives(t + 1800) == 5, "life regenerates after 30 minutes")
	for i in 5:
		p.lose_life(t + 1800, 12)
	check(p.lives(t + 1800) == 0, "can run out of lives")
	check(p.lives(t + 1800 + 2 * 1800 + 5) == 2, "two lives after an hour")
	check(p.next_life_in(t + 1800 + 2 * 1800 + 5) == 1800 - 5, "timer keeps the remainder")
	p.data.coins = 300
	check(p.refill_lives(t + 1800 + 3605) and p.lives(t + 1800 + 3605) == 5 and p.data.coins == 100, "refill for 200 coins")
	check(not p.refill_lives(t + 9999), "no refill when full")
	p.add_life(t + 9999, 3)
	check(p.lives(t + 9999) == 5, "add_life is capped")

func _wins_and_chests() -> void:
	var p := fresh()
	var c := p.record_win(1, 3)
	check(c == 16 and p.data.coins == 216, "3-star normal win pays 16")
	check(p.record_win(2, 1, "hard") == 12, "1-star hard win pays 12")
	check(p.record_win(3, 2, "super") == 24, "2-star super win pays 24")
	check(p.data.unlocked == 4, "wins unlock the next level")
	p.record_win(1, 1)
	check(int(p.data.stars["1"]) == 3, "best stars are kept")
	check(p.total_stars() == 6 and not p.can_open_chest(), "6 stars, chest closed")
	for i in range(4, 12):
		p.record_win(i, 3)
	check(p.total_stars() == 30 and p.can_open_chest(), "30 stars open a chest")
	var r := p.open_chest(1)
	check(r.coins == 40 and r.boosters.has("move_out") and not p.can_open_chest(), "chest pays and resets")
	check(p.chest_progress() == Vector2i(0, 30), "progress restarts at 0/30")

func _checkin() -> void:
	var day := 86400
	var t := 1_800_000_000
	var p := fresh(t)
	check(p.checkin_today(t) == 0, "first check-in is day 1")
	var coins: int = p.data.coins
	p.claim_checkin(t)
	check(p.data.coins == coins + 50 and p.checkin_today(t) == -1, "day 1 pays 50, once a day")
	check(p.checkin_today(t + day) == 1, "next day is day 2")
	p.claim_checkin(t + day, true)
	check(p.data.coins == coins + 50 + 160, "double claim pays twice")
	check(p.checkin_today(t + 3 * day) == 0, "a missed day restarts the streak")
	for i in 7:
		p.claim_checkin(t + (10 + i) * day)
	check(p.checkin_today(t + 17 * day) == 0, "after day 7 the cycle restarts")

func _ads() -> void:
	var t := 1_800_000_000
	var p := fresh(t)
	var today := Profile.day_key(t)
	check(p.daily_coin_ads_left(today) == 3, "3 free-coin ads a day")
	for i in 3:
		check(p.claim_daily_coin_ad(today), "completed ad saves its coins and slot")
	check(p.daily_coin_ads_left(today) == 0 and not p.claim_daily_coin_ad(today), "fourth claim is rejected")
	check(p.daily_coin_ads_left(Profile.day_key(t + 86400)) == 3, "daily reward quota resets on next day")
	check(not p.interstitial_due(5, t), "no interstitial before level 8")
	p.data.levels_since_ad = 0
	check(not p.interstitial_due(8, t) and not p.interstitial_due(9, t) and p.interstitial_due(10, t + 1000), "at most one interstitial per 3 levels")
	check(not p.interstitial_due(11, t + 1010) and not p.interstitial_due(12, t + 1020) and not p.interstitial_due(13, t + 1030), "90 s minimum gap")
	p.data.no_ads = true
	p.data.levels_since_ad = 10
	check(not p.interstitial_due(30, t + 99999), "no interstitials after buying no-ads")
	var q := fresh(t)
	check(not q.ad_free(), "ads on by default")
	q.ads_off = true
	q.data.levels_since_ad = 10
	check(q.ad_free() and not q.interstitial_due(30, t + 99999), "a build without ads: ad offers free, no interstitials")
	check(not q.data.no_ads, "a build without ads does not mark remove-ads as bought")

func _purchases() -> void:
	var t := 1_800_000_000
	var p := fresh(t)
	check(p.grant_purchase("coins_3300", t) and p.data.coins == 3500, "coin pack adds coins")
	check(p.grant_purchase("coins_3300", t), "coin packs can be bought again")
	check(p.grant_purchase("starter", t) and p.booster_count("undo") == 5 and p.booster_count("magnet") == 2 and p.booster_count("extra_slot") == 2, "starter pack gives boosters")
	check(not p.iap_available("starter", t), "starter pack only once")
	var shut := fresh(t)
	shut.iap_off = true
	check(not shut.iap_available("starter", t) and not shut.iap_available("coins_3300", t), "a build without purchases offers no packs")
	var q := fresh(t)
	check(q.iap_available("starter", t + 40 * 86400), "starter pack never expires")
	# Limited pack: opens when level 5 is reached, ¥0.1, for 3 days from then.
	check(not q.iap_available("limited", t), "limited pack hidden before level 5")
	q.data.unlocked = 4
	check(q.start_offers(t).is_empty(), "limited pack still hidden at level 4")
	q.data.unlocked = 5
	var t5 := t + 5 * 86400
	check(q.start_offers(t5) == ["limited"] and q.start_offers(t5 + 10).is_empty(), "limited pack opens once at level 5")
	check(q.iap_available("limited", t5 + 2 * 86400) and q.iap_days_left("limited", t5 + 86400) == 2, "limited pack runs 3 days from level 5")
	check(not q.iap_available("limited", t5 + 3 * 86400), "limited pack gone after 3 days")
	check(q.offer_first_show("limited") and not q.offer_first_show("limited"), "limited pack pops up by itself once")
	check(float(q.iap("limited").price) < 1.0, "limited pack costs under a yuan")
	var r := fresh(t)
	r.data.unlocked = 5
	r.start_offers(t)
	var c0: int = r.data.coins
	check(r.grant_purchase("limited", t + 100) and r.data.coins == c0 + 200 and not r.iap_available("limited", t + 200), "limited pack buys once")
	check(q.grant_purchase("no_ads", t) and q.data.no_ads, "no-ads purchase")
	# A store payment completing after the limited window still pays out.
	var late := fresh(t)
	late.data.unlocked = 5
	late.start_offers(t)
	check(not late.iap_available("limited", t + 5 * 86400) and late.grant_paid("limited") and not late.grant_paid("limited"), "paid limited pack granted once even after its window")
	var re := fresh(t)
	var rc: int = re.data.coins
	check(re.restore_purchase("no_ads") and re.data.no_ads and re.data.coins == rc and not re.restore_purchase("no_ads"), "restore brings back no-ads only")
	check(re.restore_purchase("starter") and re.data.coins == rc and not re.iap_available("starter", t), "restored starter pack hidden, no coins again")

func _persistence() -> void:
	var t := 1_800_000_000
	var p := fresh(t)
	p.data.coins = 777
	p.add_booster("magnet", 2)
	p.record_win(5, 2)
	p.save()
	var q := Profile.new(economy, "user://test_profile.json")
	q.load_or_create(t + 10)
	check(q.data.coins == p.data.coins and q.booster_count("magnet") == 2 and int(q.data.unlocked) == 6, "profile survives save and load")

func _comeback_gifts() -> void:
	var p := fresh()
	check(p.gift_count(7) == 0, "no gift before any failure")
	p.note_failure(7)
	check(p.gift_count(7) == 1, "one gift after the first failure")
	p.note_failure(7)
	p.note_failure(7)
	check(p.gift_count(7) == 1, "consecutive failures still grant at most one use")
	check(p.gift_count(8) == 0, "gifts belong to the failed level")
	p.note_failure(8)
	check(p.gift_count(8) == 1 and p.gift_count(7) == 0, "failing another level starts over")
	p.record_win(8, 2)
	check(p.gift_count(8) == 0, "a win clears the gifts")
	# Baseline 61: matched to how the level was lost, once per level ever.
	var mrng := RandomNumberGenerator.new()
	for pair in [["tray", "move_out", 31], ["candle", "undo", 32], ["stuck", "shuffle", 33]]:
		p.note_failure(pair[2], pair[0])
		var g: Dictionary = p.claim_retry_gift(pair[2], mrng)
		check(g == {pair[1]: 1}, "a %s loss brings %s" % [pair[0], pair[1]])
		p.note_failure(pair[2], pair[0])
		check(p.gift_count(pair[2]) == 0, "level %d is gifted only once" % pair[2])
	# Hidden easing: tiers after 2 and 4 losses in a row, cleared by a win.
	p.note_failure(40, "tray")
	check(p.easing_tier(40) == 0, "one loss does not ease")
	p.note_failure(40, "tray")
	check(p.easing_tier(40) == 1, "two losses ease one tier")
	p.note_failure(40, "tray")
	p.note_failure(40, "tray")
	check(p.easing_tier(40) == 2 and p.easing_tier(41) == 0, "four losses ease two tiers, on that level only")
	p.record_win(40, 1)
	check(p.easing_tier(40) == 0, "a win clears the easing")
	# The "+1 slot" card hint: a full-tray loss points at it (level 4's free use is in-game now, #8).
	var q := fresh()
	check(q.slot_guide(4) == "" and q.slot_guide(3) == "", "no start-prompt hint without a full-tray loss")
	q.note_failure(7, "candle")
	check(q.slot_guide(7) == "", "a candle loss does not point at +1 slot")
	q.note_failure(7, "tray")
	check(q.slot_guide(7) == "hint" and q.slot_guide(8) == "", "a full-tray loss points at +1 slot on that level")
	check(not p.level_costs_life(10) and p.level_costs_life(11) and p.in_protection(10) and not p.in_protection(11), "levels 1-10 are the grace period")
	var rng := RandomNumberGenerator.new()
	for n in 3:
		var kinds: Array = Profile.pick_gifts(n, rng)
		var unique := {}
		for k in kinds:
			unique[k] = true
		check(kinds.size() == mini(n, 1) and unique.size() == mini(n, 1), "%d requested gifts cap at one" % n)
	var before := p.booster_count("undo")
	p.note_failure(9)
	check(p.booster_count("undo") == before, "gifts never enter the inventory")
	var gift: Dictionary = p.claim_retry_gift(9, rng)
	check(gift.size() == 1 and gift.values() == [1], "failed-level retry gets one temporary use")
	check(p.claim_retry_gift(9, rng).is_empty(), "retry ticket is consumed before play and cannot be claimed twice")
	check(p.booster_count("undo") == before, "claimed gift also stays outside inventory")
	p.save()
	var resumed := Profile.new(economy, "user://test_profile.json")
	resumed.load_or_create(1_800_000_000)
	check(resumed.claim_retry_gift(9, rng).is_empty(), "reopening cannot reclaim an already-started retry gift")
	p.data.boosters = {"undo": 8, "move_out": 6, "shuffle": 12, "extra_slot": 2, "magnet": 5}
	p.data.failures = {"level": 9, "count": 12}
	p.save()
	var legacy := Profile.new(economy, "user://test_profile.json")
	legacy.load_or_create(1_800_000_000)
	check(legacy.data.boosters == p.data.boosters, "upgrade preserves mixed purchased and earned inventory")
	check(legacy.gift_count(9) == 0, "historical failure counts do not create new retry gifts")

func _perfect_chests() -> void:
	var p := fresh()
	p.record_win(4, 2)
	check(not p.perfect_chest_ready(4), "no chest below three stars")
	p.record_win(4, 3)
	check(p.perfect_chest_ready(4), "three stars leave a chest")
	var coins: int = p.data.coins
	var r := p.claim_perfect_chest(4, "normal", [1])
	check(r.coins == 24 and p.data.coins == coins + 24 and r.boosters.is_empty() and p.booster_count("move_out") == 0, "normal three-star reward: 24 coins without boosters")
	check(p.claim_perfect_chest(4, "normal", [1]).is_empty() and not p.perfect_chest_ready(4), "a chest opens once")
	p.record_win(12, 3)
	var r2 := p.claim_perfect_chest(12, "super", [0, 0])
	check(r2.coins == 60 and r2.boosters.is_empty() and p.booster_count("undo") == 0, "super three-star reward: 60 coins without boosters")

func _house() -> void:
	var house: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/house.json"))
	var room: Dictionary = house.rooms[0]
	check(room.slots.size() == 10 and house.colors.size() == 8, "living room has 10 slots and 8 colours")
	for s in room.slots:
		# Three styles each; the mint bow curtain (1.2.1, 160) took the place
		# and price of the retired mint gingham one.
		var want := 3
		var rising := true
		var priced: Array = s.items.filter(func(it): return it.get("price") != null)
		for i in range(1, priced.size()):
			rising = rising and int(priced[i - 1].price) < int(priced[i].price)
		check(s.items.size() == want and rising, "%s: %d items, prices rising" % [s.id, want])
	var p := fresh()
	var sofa: Dictionary = room.slots[3]
	p.data.coins = 1200
	check(not p.house_set_color("living", "sofa", 2), "cannot colour an empty slot")
	check(p.house_place("living", "sofa", sofa.items[0]) and p.data.coins == 870, "buy the basic sofa for 330")
	check(p.house_set_color("living", "sofa", 2) and p.house_slot("living", "sofa").color == 2, "recolour is free")
	check(p.house_place("living", "sofa", sofa.items[1]) and p.data.coins == 90, "buy the berry sofa for 780")
	check(p.house_slot("living", "sofa").color == 2, "swapping keeps the colour")
	check(p.house_place("living", "sofa", sofa.items[0]) and p.data.coins == 90, "switching back to an owned sofa is free")
	check(not p.house_place("living", "sofa", sofa.items[2]) and p.data.coins == 90 and p.house_slot("living", "sofa").item == "sofa_cream", "cannot buy the castle sofa without coins")
	check(p.house_progress(room) == Vector2i(1, 10), "one of ten slots filled")
	check(p.claim_house_reward(room).is_empty(), "no reward before the room is done")
	p.data.coins = 100000
	for s in room.slots:
		p.house_place("living", s.id, s.items[0])
	var before: int = p.data.coins
	var undo := p.booster_count("undo")
	check(p.house_reward_ready(room), "full room is ready for its reward")
	check(not p.claim_house_reward(room).is_empty() and p.data.coins == before + 500 and p.booster_count("undo") == undo + 1, "reward pays 500 coins and boosters")
	check(p.claim_house_reward(room).is_empty() and p.data.coins == before + 500, "reward pays once")
	p.save()
	var q := Profile.new(economy, "user://test_profile.json")
	q.load_or_create(1_800_000_000)
	check(q.house_slot("living", "sofa").item == "sofa_cream" and q.house_owns("sofa_berry") and q.house_progress(room).x == 10, "house survives save and load")

func _language() -> void:
	var p := fresh()
	check(p.data.settings.lang == "" and not p.data.settings.lang_chosen, "new players follow the device language")
	Lang.use("")
	check(Lang.code == Lang.system(), "default follows the system")
	var cases := {
		"zh-CN": ["zh", "设置"], "zh-Hant-HK": ["zh_TW", "設定"],
		"en-US": ["en", "Settings"], "es-MX": ["es_419", "Configuración"],
		"pt-BR": ["pt_BR", "Configurações"], "ja-JP": ["ja", "設定"],
		"ko-KR": ["ko", "설정"], "fr-CA": ["fr", "Paramètres"], "de-DE": ["de", "Einstellungen"],
		"id-ID": ["id", "Pengaturan"], "vi-VN": ["vi", "Cài đặt"],
		"ru-RU": ["ru", "Настройки"], "tr-TR": ["tr", "Ayarlar"], "it-IT": ["it", "Impostazioni"]
	}
	for tag in cases:
		var expected: Array = cases[tag]
		Lang.use(Lang.system(tag))
		check(Lang.code == expected[0] and Lang.t("设置") == expected[1], "%s translates settings" % tag)
		var heading := Lang.t("第 %d 关") % 3
		check(heading.contains("3"), "%s level placeholder works" % tag)
	p.data.settings.lang = "pt_BR"
	p.data.settings.lang_chosen = true
	check(p.save(), "language is written")
	var reloaded := Profile.new(economy, p.path)
	reloaded.load_or_create(1800000000)
	check(reloaded.data.settings.lang == "pt_BR" and reloaded.data.settings.lang_chosen, "language persists across a restart")
	Lang.use("unknown")
	check(Lang.code == "en", "unsupported locale falls back to English")

func _play_store() -> void:
	Lang.use("en")
	Store.offers.clear()
	check(Kit.price_text({"id": "limited", "price": 0.1}) == "Buy", "the store does not show a hard-coded price")
	for price in ["0,99 €", "R$ 4,90", "₩1,500", "¥160"]:
		Store.offers["coins_600"] = {"formatted_price": price}
		check(Kit.price_text({"id": "coins_600"}) == price, "Play price displayed verbatim")
	Store.offers.clear()


## The first ten levels retain their introductory rewards in 0.4.3. Purchase
## prices, chest rewards and saved ownership remain compatible with 0.4.2.
func _early_rewards_and_purchase_compatibility() -> void:
	for difficulty in ["normal", "hard", "super"]:
		var multiplier := 1.5 if difficulty == "hard" else (2.0 if difficulty == "super" else 1.0)
		for stars in range(0, 4):
			var p := fresh()
			var actual := p.record_win(1, stars, difficulty)
			check(actual == int((4.0 + 4.0 * stars) * multiplier), "%s/%d stars: introductory win reward remains unchanged" % [difficulty, stars])
			check(p.data.coins == 200 + actual, "%s/%d stars: only returned reward reaches wallet" % [difficulty, stars])
	var expected_prices := {"undo": 100, "move_out": 200, "shuffle": 150, "extra_slot": 200, "magnet": 150}
	for kind in expected_prices:
		var p := fresh()
		var price := int(expected_prices[kind])
		p.data.coins = price - 1
		check(not p.buy_booster(kind) and p.data.coins == price - 1 and p.booster_count(kind) == 0, "%s cannot be bought below new price" % kind)
		p.data.coins = price
		check(p.buy_booster(kind) and p.data.coins == 0 and p.booster_count(kind) == 1, "%s charges new price and grants one use" % kind)
	var perfect_rewards := {"normal": 24, "hard": 40, "super": 60}
	for difficulty in perfect_rewards:
		var p := fresh()
		p.record_win(1, 3, difficulty)
		var before: int = p.data.coins
		var reward := p.claim_perfect_chest(1, difficulty, [0, 1])
		check(int(reward.coins) == int(perfect_rewards[difficulty]) and p.data.coins == before + int(reward.coins), "%s perfect chest keeps its 0.4.2 coin reward" % difficulty)
		check(reward.boosters.is_empty(), "%s per-level three-star reward reports no boosters" % difficulty)
		for kind in economy.start_boosters:
			check(p.booster_count(kind) == 0, "%s per-level three-star reward never adds %s" % [difficulty, kind])
		before = p.data.coins
		check(p.claim_perfect_chest(1, difficulty, [0, 1]).is_empty() and p.data.coins == before, "%s perfect chest cannot be collected twice" % difficulty)
	var chapter := fresh()
	chapter.record_win(10, 3)
	var before: int = chapter.data.coins
	var chapter_reward := chapter.claim_chapter_chest(10)
	check(chapter_reward.coins == 60 and chapter.data.coins == before + 60, "chapter chest keeps its 60-coin reward")
	check(chapter_reward.boosters.size() == 2 and int(chapter_reward.boosters.get("move_out", 0)) == 1 and int(chapter_reward.boosters.get("shuffle", 0)) == 1 and chapter.booster_count("move_out") == 1 and chapter.booster_count("shuffle") == 1, "chapter chest still grants its two boosters")
	before = chapter.data.coins
	check(chapter.claim_chapter_chest(10).is_empty() and chapter.data.coins == before, "chapter chest cannot be collected twice")
	var stars_profile := fresh()
	for level in range(1, 11):
		stars_profile.record_win(level, 3)
	before = stars_profile.data.coins
	check(stars_profile.open_chest(0).coins == 40 and stars_profile.data.coins == before + 40, "star chest keeps its 40-coin reward")
	before = stars_profile.data.coins
	check(stars_profile.open_chest(0).is_empty() and stars_profile.data.coins == before, "star chest cannot reopen without another 30 stars")
	var shell = load("res://scripts/ui/app.gd").new()
	shell.levels = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels.json")).levels
	for stars in range(1, 4):
		var p := fresh()
		var income := 0
		var perfect_income := 0
		for index in 8:
			var difficulty: String = shell.difficulty(index)
			income += p.record_win(index + 1, stars, difficulty)
			if stars == 3:
				perfect_income += int(p.claim_perfect_chest(index + 1, difficulty, [0, 1]).coins)
		check(income == 36 * (stars + 1), "first eight authored levels/%d stars: introductory win income remains unchanged" % stars)
		check(perfect_income == (228 if stars == 3 else 0) and p.data.coins == 200 + income + perfect_income, "first eight levels/%d stars: wallet equals actual earned rewards" % stars)
		check(not p.can_open_chest() and p.claim_chapter_chest(8).is_empty(), "first eight levels do not prematurely grant star/chapter chests")
	shell.free()
	var house: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/house.json"))
	var previous_house_prices := {"wall_stripe": 150, "wall_heart": 400, "wall_star": 900, "floor_check": 150, "floor_biscuit": 400, "floor_rainbow": 900, "curtain_bow": 120, "curtain_lace": 350, "curtain_cotton": 800, "sofa_cream": 250, "sofa_berry": 600, "sofa_castle": 1200, "table_macaron": 180, "table_pudding": 450, "table_tier": 1000, "chair_donut": 200, "chair_jelly": 500, "chair_icecream": 1000, "lamp_icecream": 120, "lamp_cupcake": 350, "lamp_lollipop": 800, "rug_cookie": 120, "rug_berry": 350, "rug_flower": 800, "cabinet_choco": 250, "cabinet_cupcake": 600, "cabinet_glass": 1200, "deco_painting": 100, "deco_garland": 300, "deco_trophy": 700, "house_icecream": 100, "house_gingerbread": 300, "house_strawberry": 700}
	for room in house.rooms:
		for slot in room.slots:
			for item in slot.items:
				# The +30% economy update applies to the first house; later
				# places (Candy Beach) are priced new and only need to sell at
				# their price.
				if room.id != "living":
					continue
				if not previous_house_prices.has(item.id):
					# New since the +30% repricing: the mint bow curtain takes the
					# retired gingham curtain's tier (160, 2026-12-02).
					check(item.id == "curtain_mint_garden" and int(item.price) == int(Profile.RETIRED_HOUSE_ITEMS.curtain_bow), "%s takes the retired curtain's price" % item.id)
					var q := fresh()
					q.data.coins = 160
					check(q.house_place(room.id, slot.id, item) and q.data.coins == 0, "%s sold at 160" % item.id)
					continue
				var expected := ceili(float(previous_house_prices[item.id]) * 13.0 / 100.0) * 10
				check(int(item.price) == expected, "%s furniture price is +30 percent rounded up to ten" % item.id)
				var p := fresh()
				# A spot's free default is never bought: it goes down at no cost.
				if expected == 0:
					check(String(slot.get("default", "")) == String(item.id), "%s: only a spot's default is free" % item.id)
					check(p.house_place(room.id, slot.id, item) and p.data.coins == 200, "%s: the free default costs nothing" % item.id)
					continue
				p.data.coins = expected - 1
				check(not p.house_place(room.id, slot.id, item) and p.data.coins == expected - 1 and not p.house_owns(item.id), "%s unowned furniture cannot be bought below new price" % item.id)
				p.data.coins = expected
				check(p.house_place(room.id, slot.id, item) and p.data.coins == 0 and p.house_owns(item.id), "%s newly bought furniture charges new price once" % item.id)
	# 1.2.1: the mint gingham curtain left the game; its owners get 160 back once.
	var retired_path := "user://retired_curtain.json"
	var had := Profile.new(economy, retired_path)
	had.load_or_create(1_800_000_000)
	had.data.coins = 500
	had.data.house = {"placed": {"living": {"curtain": {"item": "curtain_bow", "color": -1}, "sofa": {"item": "sofa_cream", "color": -1}}}, "owned": ["curtain_bow", "sofa_cream"], "rewarded": [], "stowed": {}}
	had.save()
	var back := Profile.new(economy, retired_path)
	back.load_or_create(1_800_000_010)
	check(back.data.coins == 660, "retired curtain: its 160 coins come back (got %d)" % back.data.coins)
	check(not back.house_owns("curtain_bow") and back.house_slot("living", "curtain").is_empty(), "retired curtain: no longer owned or hanging")
	check(back.house_slot("living", "sofa").get("item", "") == "sofa_cream", "retired curtain: the other pieces stay")
	back.save()
	var again := Profile.new(economy, retired_path)
	again.load_or_create(1_800_000_020)
	check(again.data.coins == 660, "retired curtain: refunded only once")
	for room in house.rooms:
		for slot in room.slots:
			for item in slot.items:
				check(item.id != "curtain_bow", "retired curtain is gone from data/house.json")
	var legacy_path := "user://economy_upgrade_legacy.json"
	var legacy := Profile.new(economy, legacy_path)
	legacy.load_or_create(1_800_000_000)
	legacy.data.coins = 87654
	legacy.data.boosters = {"undo": 8, "move_out": 6, "shuffle": 12, "extra_slot": 2, "magnet": 5}
	legacy.data.unlocked = 37
	legacy.data.stars = {"1": 3, "12": 3}
	legacy.data.perfect_chests = [1]
	legacy.data.chapter_chests = [10]
	legacy.data.house = {"placed": {"living": {"sofa": {"item": "sofa_cream", "color": 2}}}, "owned": ["sofa_cream"], "rewarded": []}
	legacy.save()
	var resumed := Profile.new(economy, legacy_path)
	resumed.load_or_create(1_800_000_010)
	var preserved: bool = resumed.data.coins == 87654 and resumed.data.unlocked == 37 and resumed.data.boosters.size() == legacy.data.boosters.size() and resumed.data.stars.size() == legacy.data.stars.size()
	for kind in legacy.data.boosters:
		preserved = preserved and resumed.booster_count(kind) == int(legacy.data.boosters[kind])
	for level in legacy.data.stars:
		preserved = preserved and int(resumed.data.stars.get(level, 0)) == int(legacy.data.stars[level])
	check(preserved, "economic update preserves old balance, inventory and progress")
	var kept_house := true
	for k in legacy.data.house:
		kept_house = kept_house and resumed.data.house.get(k) == legacy.data.house[k]
	check(kept_house, "economic update preserves owned furniture, placement and colour")
	check(resumed.data.house.seen == [] and resumed.data.house.current == "", "an old save gets no seen houses and no current house (1.2.3)")
	var sofa: Dictionary = house.rooms[0].slots[3]
	check(resumed.house_place("living", "sofa", sofa.items[0]) and resumed.data.coins == 87654, "old owned sofa remains free after price increase")
	check(resumed.house_place("living", "sofa", sofa.items[1]) and resumed.data.coins == 87654 - 780, "previously unowned sofa uses new purchase price")
	var before_claim: int = resumed.data.coins
	check(resumed.claim_perfect_chest(1, "normal", [0]).is_empty() and resumed.data.coins == before_claim, "upgraded save cannot reclaim an already collected three-star reward")
	check(resumed.claim_chapter_chest(10).is_empty() and resumed.data.coins == before_claim, "upgraded save cannot reclaim an already collected chapter chest")
	var pending := resumed.claim_perfect_chest(12, "super", [0, 1])
	check(pending.boosters.is_empty() and resumed.data.coins == before_claim + 60, "old unclaimed three-star reward now grants only its coins")
	for kind in legacy.data.boosters:
		check(resumed.booster_count(kind) == int(legacy.data.boosters[kind]), "claiming old pending reward preserves %s inventory" % kind)
	resumed.save()
	var reopened := Profile.new(economy, legacy_path)
	reopened.load_or_create(1_800_000_020)
	check(reopened.claim_perfect_chest(12, "super", [0, 1]).is_empty() and reopened.data.coins == resumed.data.coins, "reopening after upgrade cannot grant the pending reward twice")
	var daily_coins: Array = []
	for day in economy.checkin:
		daily_coins.append(int(day.get("coins", 0)))
	check(daily_coins == [50, 80, 100, 0, 150, 200, 300], "seven-day check-in coin rewards remain unchanged")
	check(economy.checkin[3].boosters.size() == 1 and int(economy.checkin[3].boosters.get("shuffle", 0)) == 1 and economy.checkin[6].boosters.size() == 3 and int(economy.checkin[6].boosters.get("undo", 0)) == 1 and int(economy.checkin[6].boosters.get("move_out", 0)) == 1 and int(economy.checkin[6].boosters.get("shuffle", 0)) == 1, "check-in booster rewards remain unchanged")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(legacy_path))
