extends RefCounted
## The player's saved progress and wallet. Pure data and rules: no nodes, no
## UI. Time comes from `now` (unix seconds) so tests can move the clock.

const SAVE_PATH := "user://profile.json"
const Eligibility = preload("res://scripts/services/eligibility.gd")
const Prices = preload("res://scripts/house/prices.gd")
## The neutral age question (13+ worldwide release): only the band is kept,
## on this device; "" = not answered yet, "unknown" = "prefer not to say"
## (never asked again, no ads).
const AGE_BANDS := ["under_13", "13_15", "16_17", "18_plus", "unknown"]

var economy: Dictionary
var data: Dictionary
var path := SAVE_PATH
var ads_off := false      # build without ads (app sets it; not saved)
## How the save was found by the last load_or_create: "new" (no save file
## yet), "ok", "restored" (the file could not be read, so the newest good
## backup was loaded) or "unreadable" (it could not be read and there is no
## good backup: nothing is saved until the player starts new progress in the
## recovery popup, start_over). An unreadable file is always copied aside
## first (damaged_copy) and never deleted.
var load_state := "new"
var damaged_copy := ""
var _hold_saves := false
var _main_good := false   # the file at `path` is a good save (backed up before it is replaced)
## Every paid order delivered on this device, in its own file beside the save
## (orders_path(), with a backup), written before the save that grants it:
## receipt key -> {"id": product, "restore": flag only, "adopted": taken as
## delivered by a pre-receipt build (written by 1.0.7 only; never granted
## again), "folded": taken over
## from a save's receipts (1.0.6 and earlier) without knowing how it was
## granted}. A save that comes back without one of them (an older backup after
## an unreadable save, new progress after one with no backup, a save that
## failed after the record was written) gets it granted again at load,
## exactly once; nothing is ever guessed from balances.
var orders := {}
## Receipts granted back from the record but not yet in the save on disk:
## Play is not told to settle them until a save holds them.
var _unsaved := {}
var iap_off := false      # build without in-app purchases (app sets it; not saved)

func _init(economy_def: Dictionary, save_path := SAVE_PATH) -> void:
	economy = economy_def
	path = save_path
	data = _fresh(0)

func _fresh(now: int) -> Dictionary:
	return {
		"coins": int(economy.start_coins),
		"boosters": economy.start_boosters.duplicate(),
		"lives": int(economy.lives.max), "lives_at": now,
		"unlocked": 1, "stars": {},
		"tutorial_done": false,
		"chests_opened": 0, "chapter_chests": [],
		"checkin": {"day": 0, "last": ""},
		"purchases": {}, "purchase_receipts": {}, "no_ads": false,
		"settings": {"music": true, "sfx": true, "vibrate": true, "lang": "", "lang_chosen": false},
		"privacy_accepted": false,
		# The terms version agreed to at first launch; play statistics are a
		# separate choice ("" never asked, "granted", "declined"), and the
		# GameAnalytics install ID once it ran (up to 1.1.4), and Firebase's app
		# instance ID once collection ran (1.1.5), both kept for a deletion request.
		"privacy_version": 0, "stats_choice": "", "stats_id": "", "firebase_id": "",
		"ads_today": {"date": "", "counts": {}},
		"daily_coin_ad": {},
		"first_day": "",
		"last_interstitial": 0, "levels_since_ad": 0,
		"failures": {"level": 0, "count": 0, "gift_pending": false, "reason": ""}, "gifted_levels": {}, "perfect_chests": [],
		"house": {"placed": {}, "owned": [], "rewarded": [], "seen": [], "current": ""},
		"offers": {}, "offers_seen": [],
		"age_band": "",
		# When this save first ran with the order record (unix seconds), the
		# grants per consumable that, at that moment, no receipt accounted for
		# (builds from before receipts), and the open orders from back then that
		# cannot be told apart from those grants: neither granted nor settled.
		"orders_since": 0, "legacy_slack": {}, "legacy_held": {},
	}

# ---------------------------------------------------------------- persistence

func load_or_create(now: int) -> void:
	data = _fresh(now)
	load_state = "new"
	damaged_copy = ""
	_hold_saves = false
	_main_good = false
	var parsed = null
	# No file at all is a first start (or the player cleared the game's data):
	# a new save, never an old backup brought back.
	if FileAccess.file_exists(path):
		parsed = read_save(path)
		if parsed != null:
			load_state = "ok"
			_main_good = true
		else:
			damaged_copy = _keep_damaged(now)
			parsed = _newest_backup()
			load_state = "restored" if parsed != null else "unreadable"
			_hold_saves = parsed == null
	if parsed is Dictionary:
		for k in parsed:
			data[k] = parsed[k]
		# A save from before the first-run tutorial never replays it.
		if not parsed.has("tutorial_done"):
			data.tutorial_done = true
	if data.first_day == "":
		data.first_day = day_key(now)
	_normalize()
	if int(data.orders_since) <= 0:
		_start_order_record(now)
	orders = _read_orders()
	_unsaved = {}
	if load_state in ["ok", "restored"]:
		if not _reconcile_orders().is_empty():
			save()   # held back from settlement until this (or a later save) succeeds
		# Receipts the save holds that the record does not (1.0.6 and earlier
		# saves) join the record now, so a later rollback keeps them too.
		for key in data.purchase_receipts:
			if not orders.has(key):
				_write_orders()
				break

## The save at `file` as a dictionary, or null when it is missing, empty,
## cut short or not a save.
static func read_save(file: String) -> Variant:
	if not FileAccess.file_exists(file):
		return null
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(file)) != OK:
		return null
	return json.data if json.data is Dictionary and not json.data.is_empty() else null

## The newest good copy beside an unreadable save: the backup of the last
## good save, or a complete new save whose final rename was cut off.
func _newest_backup() -> Variant:
	var best = null
	var best_time := -1
	for file in [path + ".bak", path + ".tmp"]:
		var parsed = read_save(file)
		if parsed != null and int(FileAccess.get_modified_time(file)) > best_time:
			best = parsed
			best_time = int(FileAccess.get_modified_time(file))
	return best

## Copies the unreadable save aside (never over an earlier copy); "" if it could not.
func _keep_damaged(now: int) -> String:
	var copy := "%s.damaged-%d" % [path, now]
	var n := 1
	while FileAccess.file_exists(copy):
		copy = "%s.damaged-%d-%d" % [path, now, n]
		n += 1
	return copy if DirAccess.copy_absolute(path, copy) == OK else ""

## The recovery popup: the player chose new progress over the unreadable
## save (whose copy stays beside it); saving goes on from here.
func start_over() -> void:
	_hold_saves = false
	load_state = "started_over"
	# What was paid for comes back into the new progress (saved by the caller).
	_reconcile_orders()

## Whether save() writes (false while an unreadable save waits for the player).
func saves_held() -> bool:
	return _hold_saves

func save() -> bool:
	if _hold_saves:
		return false
	var temporary := path + ".tmp"
	var payload := JSON.stringify(data)
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(payload)
	file.flush()
	var written := file.get_error() == OK and file.get_length() == payload.to_utf8_buffer().size()
	file.close()
	if not written:
		return false
	# The good save being replaced becomes the backup (written aside first,
	# so a cut-off copy never replaces the previous backup).
	if _main_good and FileAccess.file_exists(path):
		if DirAccess.copy_absolute(path, path + ".bak.tmp") == OK:
			DirAccess.rename_absolute(path + ".bak.tmp", path + ".bak")
	if DirAccess.rename_absolute(temporary, path) != OK:
		return false
	_main_good = true
	_unsaved = {}
	return true

func _normalize() -> void:
	if not data.purchase_receipts is Dictionary:
		data.purchase_receipts = {}
	var ledger: Variant = data.daily_coin_ad
	if not ledger is Dictionary or ledger.is_empty():
		var legacy: Variant = data.ads_today
		ledger = {}
		if legacy is Dictionary and legacy.get("counts") is Dictionary:
			ledger = {"date": legacy.get("date", ""), "count": legacy.counts.get("free_coins", 0)}
	data.daily_coin_ad = {"date": String(ledger.get("date", "")), "count": maxi(0, int(ledger.get("count", 0)))}
	data.coins = int(data.coins)
	data.lives = int(data.lives)
	data.lives_at = int(data.lives_at)
	data.unlocked = int(data.unlocked)
	# JSON restores numbers as floats; normalize both claimed-chest lists
	# so integer level IDs cannot collect the same reward after reload.
	for key in ["perfect_chests", "chapter_chests"]:
		var claimed: Array = []
		for value in data.get(key, []):
			claimed.append(int(value))
		data[key] = claimed
	for k in economy.start_boosters:
		data.boosters[k] = int(data.boosters.get(k, 0))
	# Old inventories mix purchased and earned uses: preserve their balances.
	# Historical failure counts do not mint unclaimed retry gifts on upgrade.
	var old_failures: Variant = data.get("failures", {})
	var failures: Dictionary = old_failures if old_failures is Dictionary else {}
	data.failures = {
		"level": maxi(0, int(failures.get("level", 0))),
		"count": maxi(0, int(failures.get("count", 0))),
		"gift_pending": bool(failures.get("gift_pending", false)),
		"reason": String(failures.get("reason", "")),
	}
	var old_gifted: Variant = data.get("gifted_levels", {})
	data.gifted_levels = old_gifted if old_gifted is Dictionary else {}
	# Until the player picks a language in settings the game follows the
	# device ("" = system); saves from before the picker followed "en".
	if not bool(data.settings.get("lang_chosen", false)):
		data.settings.lang = ""
		data.settings.lang_chosen = false
	data.privacy_version = int(data.get("privacy_version", 0))
	data.orders_since = int(data.get("orders_since", 0))
	var slack: Variant = data.get("legacy_slack", {})
	data.legacy_slack = {}
	if slack is Dictionary:
		for k in slack:
			if int(slack[k]) > 0:
				data.legacy_slack[String(k)] = int(slack[k])
	var held: Variant = data.get("legacy_held", {})
	data.legacy_held = {}
	if held is Dictionary:
		for k in held:
			data.legacy_held[String(k)] = String(held[k])
	# 0.9.8's single "agree" (terms and statistics together) is no choice
	# for statistics: only an answer given on its own counts.
	data.erase("analytics")
	if not data.get("stats_choice") is String or not data.stats_choice in ["", "granted", "declined"]:
		data.stats_choice = ""
	data.stats_id = String(data.get("stats_id", "")) if data.get("stats_id") is String else ""
	data.firebase_id = String(data.get("firebase_id", "")) if data.get("firebase_id") is String else ""
	var band: Variant = data.get("age_band", "")
	if not (band is String and band in AGE_BANDS):
		data.age_band = ""
	for k in ["placed", "owned", "rewarded", "seen"]:
		if not data.house.has(k):
			data.house[k] = {} if k == "placed" else []
	data.house.current = String(data.house.get("current", "")) if data.house.get("current") is String else ""
	for room in data.house.placed:
		for slot in data.house.placed[room]:
			var e: Dictionary = data.house.placed[room][slot]
			e.color = int(e.get("color", -1))
	_retire_house_items()
	_normalize_yard()

## The garden outside the house (1.2.1): four areas (tea, garden, falls,
## play), each with three looks (A/B/C) sold one by one like furniture
## (producer 2026-12-02: "肯定每款单买"); a bought look is free to show
## again, bare ground ("empty") is always free. Kept in house.yard, made on
## first use: owned = ["tea_A", ...], style = {zone: A/B/C/empty}. A save
## without it has a bare garden.
const YARD_ZONES := ["tea", "garden", "falls", "play"]
const YARD_STYLES := ["empty", "A", "B", "C"]

static func yard_key(zone: String, style: String) -> String:
	return "%s_%s" % [zone, style]

func _normalize_yard() -> void:
	var y: Variant = data.house.get("yard")
	if y == null:
		return
	if not y is Dictionary:
		data.house.erase("yard")
		return
	var owned: Array = []
	for k in y.get("owned", []):
		var parts := String(k).split("_")
		if parts.size() == 2 and parts[0] in YARD_ZONES and parts[1] in ["A", "B", "C"] and not owned.has(String(k)):
			owned.append(String(k))
	var style := {}
	var old: Variant = y.get("style", {})
	if old is Dictionary:
		for z in old:
			var st := String(old[z])
			if String(z) in YARD_ZONES and st in YARD_STYLES and (st == "empty" or owned.has(yard_key(String(z), st))):
				style[String(z)] = st
	data.house.yard = {"owned": owned, "style": style}

func yard_owns(zone: String, style: String) -> bool:
	return style == "empty" or data.house.get("yard", {}).get("owned", []).has(yard_key(zone, style))

## The look an area shows: "empty" until one is bought and picked.
func yard_style(zone: String) -> String:
	return String(data.house.get("yard", {}).get("style", {}).get(zone, "empty"))

func _yard() -> Dictionary:
	if not data.house.has("yard"):
		data.house["yard"] = {"owned": [], "style": {}}
	return data.house.yard

## Buys one look of an area for `price` coins (once; owning it already, or
## bare ground, costs nothing). A price below zero is not for sale yet.
## Returns false, paying nothing, if it cannot be bought.
func yard_buy(zone: String, style: String, price: int) -> bool:
	if not zone in YARD_ZONES or not style in YARD_STYLES:
		return false
	if yard_owns(zone, style):
		return true
	if price < 0 or not spend(price):
		return false
	_yard().owned.append(yard_key(zone, style))
	return true

## Shows `style` in an area: bare ground always, a look once it is owned.
## The other areas keep theirs.
func yard_set(zone: String, style: String) -> bool:
	if not zone in YARD_ZONES or not style in YARD_STYLES:
		return false
	if not yard_owns(zone, style):
		return false
	_yard().style[zone] = style
	return true

## Pieces taken out of the game, with what they cost: the mint gingham
## curtain (producer 2026-12-02, 1.2.1: "太丑了，删掉"). A player who
## bought one gets the price back once, and the piece comes down (placed or
## put away), leaving the spot empty to fill with another curtain.
const RETIRED_HOUSE_ITEMS := {"curtain_bow": 160}

func _retire_house_items() -> void:
	for id in RETIRED_HOUSE_ITEMS:
		if data.house.owned.has(id):
			data.house.owned.erase(id)
			data.coins = int(data.coins) + int(RETIRED_HOUSE_ITEMS[id])
		for where in [data.house.placed, data.house.get("stowed", {})]:
			for room in where:
				for slot in where[room].keys():
					if String(where[room][slot].get("item", "")) == id:
						where[room].erase(slot)

## Calendar day in the player's local time zone (check-in and daily limits
## reset at local midnight).
static var tz_seconds := int(Time.get_time_zone_from_system().get("bias", 0)) * 60

static func day_key(now: int) -> String:
	var d := Time.get_datetime_dict_from_unix_time(now + tz_seconds)
	return "%04d-%02d-%02d" % [d.year, d.month, d.day]

# ---------------------------------------------------------------- coins

func can_afford(amount: int) -> bool:
	return data.coins >= amount

func spend(amount: int) -> bool:
	if amount < 0 or data.coins < amount:
		return false
	data.coins -= amount
	return true

func add_coins(amount: int) -> void:
	data.coins += maxi(0, amount)

# ---------------------------------------------------------------- boosters

func booster_count(kind: String) -> int:
	return int(data.boosters.get(kind, 0))

func use_booster(kind: String) -> bool:
	if booster_count(kind) <= 0:
		return false
	data.boosters[kind] = booster_count(kind) - 1
	return true

func add_booster(kind: String, n := 1) -> void:
	data.boosters[kind] = booster_count(kind) + n

func buy_booster(kind: String) -> bool:
	if not spend(int(economy.booster_price[kind])):
		return false
	add_booster(kind)
	return true

func buy_bundle() -> bool:
	if not spend(int(economy.booster_bundle.price)):
		return false
	for k in ["undo", "move_out", "shuffle"]:
		add_booster(k, int(economy.booster_bundle.each))
	return true

# ---------------------------------------------------------------- lives

## Applies regeneration up to `now` and returns the current lives.
func lives(now: int) -> int:
	var cap := int(economy.lives.max)
	var step := int(economy.lives.regen_seconds)
	if data.lives >= cap:
		data.lives_at = now
		return data.lives
	var gained: int = (now - int(data.lives_at)) / step
	if gained > 0:
		data.lives = mini(cap, data.lives + gained)
		data.lives_at = now if data.lives >= cap else data.lives_at + gained * step
	return data.lives

## Seconds until the next life, or 0 when full.
func next_life_in(now: int) -> int:
	if lives(now) >= int(economy.lives.max):
		return 0
	return int(economy.lives.regen_seconds) - (now - data.lives_at)

func level_costs_life(level_id: int) -> bool:
	return not in_protection(level_id)

## Levels 1..free_until_level are the beginner's grace period (studio baseline
## 61): no life lost, the first revive of an attempt is free.
func in_protection(level_id: int) -> bool:
	return level_id <= int(economy.lives.free_until_level)

## Called when a level is lost (wins never cost a life).
func lose_life(now: int, level_id: int) -> void:
	if not level_costs_life(level_id):
		return
	var cap := int(economy.lives.max)
	if lives(now) >= cap:
		data.lives_at = now
	data.lives = maxi(0, data.lives - 1)

func add_life(now: int, n := 1) -> void:
	lives(now)
	data.lives = mini(int(economy.lives.max), data.lives + n)

func refill_lives(now: int) -> bool:
	if lives(now) >= int(economy.lives.max) or not spend(int(economy.lives.refill_price)):
		return false
	data.lives = int(economy.lives.max)
	data.lives_at = now
	return true

# ---------------------------------------------------------------- levels and stars

## The level's coin tier is independent of unlocked progress and saved stars.
## Older economy definitions without tiers retain their original flat rewards.
func win_reward(level_id: int, stars: int, difficulty := "normal") -> int:
	var w: Dictionary = economy.win_coins
	var tier: Dictionary = w
	for candidate in w.get("tiers", []):
		if maxi(1, level_id) >= int(candidate.from_level):
			tier = candidate
	var coins: float = float(tier.base) + float(tier.per_star) * stars
	if difficulty == "hard":
		coins *= float(w.hard_mult)
	elif difficulty == "super":
		coins *= float(w.super_mult)
	return int(coins)

## Records a win; returns the coins earned (before any ad doubling).
func record_win(level_id: int, stars: int, difficulty := "normal") -> int:
	var key := str(level_id)
	var best := int(data.stars.get(key, 0))
	data.stars[key] = maxi(best, stars)
	data.unlocked = maxi(data.unlocked, level_id + 1)
	if level_id == 1:
		data.tutorial_done = true
	var coins := win_reward(level_id, stars, difficulty)
	add_coins(coins)
	data.failures = {"level": 0, "count": 0, "gift_pending": false, "reason": ""}
	return coins

# ---------------------------------------------------------------- comeback gifts

const GIFT_KINDS := ["undo", "move_out", "shuffle"]
## The use that answers each way of losing (studio baseline 61).
const GIFT_FOR_REASON := {"tray": "move_out", "candle": "undo", "stuck": "shuffle"}

## A genuinely failed level grants one use, matched to how it was lost, on its
## next retry - once per level ever. The ticket is consumed when that attempt
## starts, not when the gift is used. The caller must record only a loss,
## never a voluntary restart or exit.
func note_failure(level_id: int, reason := "") -> void:
	if level_id < 1:
		return
	var f: Dictionary = data.get("failures", {})
	var count := int(f.get("count", 0)) if int(f.get("level", 0)) == level_id else 0
	var gifted: Dictionary = data.get("gifted_levels", {})
	data.failures = {"level": level_id, "count": count + 1,
		"gift_pending": not gifted.has(str(level_id)), "reason": reason}

func gift_count(level_id: int) -> int:
	var f: Dictionary = data.get("failures", {})
	if int(f.get("level", 0)) != level_id or not bool(f.get("gift_pending", false)):
		return 0
	return 1 if int(economy.get("comeback_gifts_max", 1)) > 0 else 0

## Returns only temporary per-attempt uses. Never credits the saved inventory.
## The game saves immediately after this claim, before displaying the gift.
func claim_retry_gift(level_id: int, rng: RandomNumberGenerator) -> Dictionary:
	if gift_count(level_id) == 0:
		return {}
	data.failures.gift_pending = false
	var gifted: Dictionary = data.get("gifted_levels", {})
	gifted[str(level_id)] = true
	data.gifted_levels = gifted
	var kind := String(GIFT_FOR_REASON.get(String(data.failures.get("reason", "")), ""))
	if kind != "":
		return {kind: 1}
	var picked := pick_gifts(1, rng)
	return {picked[0]: 1} if not picked.is_empty() else {}

## One kind even if a caller supplies an obsolete multi-gift count.
static func pick_gifts(n: int, rng: RandomNumberGenerator) -> Array:
	if n <= 0:
		return []
	return [GIFT_KINDS[rng.randi_range(0, GIFT_KINDS.size() - 1)]]

## The "+1 slot" card on the start prompt: "hint" right after this level was
## lost to a full tray - pointed at, bought as usual; "" otherwise. (Level 4's
## free use moved into the round, on the in-game key: #8.)
func slot_guide(level_id: int) -> String:
	var f: Dictionary = data.get("failures", {})
	if int(f.get("level", 0)) == level_id and String(f.get("reason", "")) == "tray":
		return "hint"
	return ""

## Gives level 4's one free "+1 slot" (into the inventory, once per player).
func give_slot_gift() -> void:
	if bool(data.get("slot_gift_given", false)):
		return
	data.slot_gift_given = true
	add_booster("extra_slot", 1)

## Hidden easing after repeated losses on one level (studio baseline 61):
## 0 normally, 1 after 2 losses in a row, 2 after 4. A win clears it.
func easing_tier(level_id: int) -> int:
	var f: Dictionary = data.get("failures", {})
	if int(f.get("level", 0)) != level_id:
		return 0
	var count := int(f.get("count", 0))
	return 2 if count >= 4 else (1 if count >= 2 else 0)

## The chest at the end of each chapter: granted once, on the first win of
## levels 10, 20, ... Returns the reward, or {} when there is none.
func claim_chapter_chest(level_id: int) -> Dictionary:
	var c: Dictionary = economy.get("chapter_chest", {})
	if c.is_empty() or level_id % int(c.every) != 0:
		return {}
	var got: Array = data.get("chapter_chests", [])
	if got.has(level_id):
		return {}
	got.append(level_id)
	data.chapter_chests = got
	add_coins(int(c.coins))
	for k in c.boosters:
		add_booster(k, int(c.boosters[k]))
	return {"coins": int(c.coins), "boosters": c.boosters.duplicate()}

## The perfect chest on the map: every level won with three stars has one,
## opened once from its stars on the map. Bigger for harder levels.
func perfect_chest_ready(level_id: int) -> bool:
	return int(data.stars.get(str(level_id), 0)) >= 3 and not data.get("perfect_chests", []).has(level_id)

## `picks` choose the random boosters (each 0..2); `difficulty` as in record_win.
func claim_perfect_chest(level_id: int, difficulty: String, picks: Array) -> Dictionary:
	if not perfect_chest_ready(level_id):
		return {}
	var c: Dictionary = economy.perfect_chest.get(difficulty, economy.perfect_chest.normal)
	var got: Array = data.get("perfect_chests", [])
	got.append(level_id)
	data.perfect_chests = got
	add_coins(int(c.coins))
	var boosters := {}
	for i in int(c.boosters):
		var kind: String = GIFT_KINDS[clampi(int(picks[i]) if i < picks.size() else 0, 0, 2)]
		boosters[kind] = int(boosters.get(kind, 0)) + 1
		add_booster(kind)
	return {"coins": int(c.coins), "boosters": boosters}

func total_stars() -> int:
	var n := 0
	for k in data.stars:
		n += int(data.stars[k])
	return n

## Stars collected toward the next chest, and whether one can be opened.
func chest_progress() -> Vector2i:
	var need := int(economy.star_chest.stars)
	return Vector2i(total_stars() - int(data.chests_opened) * need, need)

func can_open_chest() -> bool:
	var p := chest_progress()
	return p.x >= p.y

## Opens a star chest; `pick` chooses the random booster (0..2).
func open_chest(pick: int) -> Dictionary:
	if not can_open_chest():
		return {}
	data.chests_opened = int(data.chests_opened) + 1
	add_coins(int(economy.star_chest.coins))
	var kind: String = ["undo", "move_out", "shuffle"][clampi(pick, 0, 2)]
	add_booster(kind, int(economy.star_chest.random_booster))
	return {"coins": int(economy.star_chest.coins), "boosters": {kind: int(economy.star_chest.random_booster)}}

# ---------------------------------------------------------------- daily check-in

## Day index (0-6) available today, or -1 if already claimed today.
func checkin_today(now: int) -> int:
	var today := day_key(now)
	if data.checkin.last == today:
		return -1
	var yesterday := day_key(now - 86400)
	var streak := int(data.checkin.day)
	if data.checkin.last != yesterday:
		streak = 0
	return streak % 7

func claim_checkin(now: int, double := false) -> Dictionary:
	var i := checkin_today(now)
	if i < 0:
		return {}
	var reward: Dictionary = economy.checkin[i]
	var mult := 2 if double else 1
	add_coins(int(reward.get("coins", 0)) * mult)
	for k in reward.get("boosters", {}):
		add_booster(k, int(reward.boosters[k]) * mult)
	data.checkin = {"day": i + 1, "last": day_key(now)}
	return {"day": i, "reward": reward, "mult": mult}

# ---------------------------------------------------------------- ads

## Ads (and Google's consent SDK) only for a player who said they are 18 or
## older; younger players and anyone not asked yet play without them.
func ads_age_ok() -> bool:
	return data.age_band == "18_plus"

## The terms version a player agreed to on the first-launch popup (version
## 3 up to 1.1.5; there is no such popup since 1.1.6). Kept in old saves only.
const PRIVACY_VERSION := 3

## Play statistics (Firebase Analytics): only a player who said 18 or older and
## turned them on themselves.
func analytics_ok() -> bool:
	return Eligibility.analytics_ok(String(data.age_band), String(data.stats_choice))

## Keep the most recent claimed local date during clock or time zone rollback.
## Day changes are checked without mutating the saved ledger.
func daily_coin_ads_left(day: String) -> int:
	var cap := int(economy.ad_limits.free_coins)
	var used := 0 if day > String(data.daily_coin_ad.get("date", "")) else int(data.daily_coin_ad.get("count", 0))
	return clampi(cap - used, 0, cap)

func claim_daily_coin_ad(day: String) -> bool:
	var left := daily_coin_ads_left(day)
	if left <= 0:
		return false
	var previous := data
	var stored_day := String(previous.daily_coin_ad.get("date", ""))
	data = previous.duplicate()
	data.daily_coin_ad = {
		"date": day if day > stored_day else stored_day,
		"count": int(economy.ad_limits.free_coins) - left + 1,
	}
	add_coins(int(economy.ad_free_coins))
	if not save():
		data = previous
		return false
	return true

func ads_left(kind: String, now: int) -> int:
	_roll_ad_day(now)
	return int(economy.ad_limits.get(kind, 0)) - int(data.ads_today.counts.get(kind, 0))

func note_ad(kind: String, now: int) -> void:
	_roll_ad_day(now)
	data.ads_today.counts[kind] = int(data.ads_today.counts.get(kind, 0)) + 1

func _roll_ad_day(now: int) -> void:
	var today := day_key(now)
	if data.ads_today.date != today:
		data.ads_today = {"date": today, "counts": {}}

## No ads to watch: bought "remove ads", or a build without ads. Ad offers
## then give their reward for free.
func ad_free() -> bool:
	return ads_off or bool(data.no_ads)

## Whether an interstitial may show after finishing `level_id` (wins only).
func interstitial_due(level_id: int, now: int) -> bool:
	var rule: Dictionary = economy.interstitial
	data.levels_since_ad = int(data.levels_since_ad) + 1
	if ad_free() or level_id < int(rule.from_level):
		return false
	if int(data.levels_since_ad) < int(rule.every_levels):
		return false
	if now - int(data.last_interstitial) < int(rule.min_seconds):
		return false
	data.levels_since_ad = 0
	data.last_interstitial = now
	return true

# ---------------------------------------------------------------- purchases

enum PurchaseCommit { FAILED, ALREADY_COMMITTED, GRANTED, RESTORED }

## Record delivery and its identity together. Keep the old snapshot in memory
## if it cannot be replaced on disk, so a later callback can safely retry.
func commit_purchase(id: String, receipt: String, restore_only: bool) -> PurchaseCommit:
	var product := iap(id)
	if iap_off or product.is_empty() or receipt.is_empty():
		return PurchaseCommit.FAILED
	if data.purchase_receipts.has(receipt):
		if data.purchase_receipts[receipt] != id:
			return PurchaseCommit.FAILED
		# Granted back from the record at load but not yet saved: settle only
		# once the save on disk holds it.
		if _unsaved.has(receipt) and not save():
			return PurchaseCommit.FAILED
		return PurchaseCommit.ALREADY_COMMITTED
	var previous := data
	data = data.duplicate(true)
	var status := PurchaseCommit.GRANTED
	if restore_only or (product.get("once", false) and data.purchases.has(id)):
		if not product.get("once", false):
			data = previous
			return PurchaseCommit.FAILED
		restore_purchase(id)
		status = PurchaseCommit.RESTORED
	elif not grant_paid(id):
		data = previous
		return PurchaseCommit.FAILED
	data.purchase_receipts[receipt] = id
	# The order record first: if the save then fails, the order is still
	# known (granted once at the next load, or on Play's next delivery).
	var had := orders.has(receipt)
	orders[receipt] = {"id": id, "restore": status == PurchaseCommit.RESTORED}
	if not _write_orders():
		if not had:
			orders.erase(receipt)
		data = previous
		return PurchaseCommit.FAILED
	if not save():
		data = previous
		return PurchaseCommit.FAILED
	return status

func orders_path() -> String:
	return path + ".orders"

## The order record on disk: both copies together (entries are only ever added).
func _read_orders() -> Dictionary:
	var out := {}
	for file in [orders_path() + ".bak", orders_path()]:
		var parsed = read_save(file)
		if parsed != null and parsed.get("orders") is Dictionary:
			for key in parsed.orders:
				var e = parsed.orders[key]
				if e is Dictionary and String(e.get("id", "")) != "":
					out[String(key)] = {"id": String(e.id), "restore": bool(e.get("restore", false)), "folded": bool(e.get("folded", false)), "adopted": bool(e.get("adopted", false))}
	return out

## Writes the order record (with every receipt the save holds folded in),
## keeping the previous file as its backup.
func _write_orders() -> bool:
	for key in data.purchase_receipts:
		if not orders.has(key):
			orders[key] = {"id": String(data.purchase_receipts[key]), "restore": false, "folded": true}
	var file := orders_path()
	var payload := JSON.stringify({"orders": orders})
	var f := FileAccess.open(file + ".tmp", FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(payload)
	f.flush()
	var written := f.get_error() == OK and f.get_length() == payload.to_utf8_buffer().size()
	f.close()
	if not written:
		return false
	if read_save(file) != null and DirAccess.copy_absolute(file, file + ".bak.tmp") == OK:
		DirAccess.rename_absolute(file + ".bak.tmp", file + ".bak")
	return DirAccess.rename_absolute(file + ".tmp", file) == OK

## Orders in the record that this save does not hold come back, once each:
## a full grant (coins, boosters, flags), or the flag alone for a one-time
## pack restored from an earlier install or taken over from an old save's
## receipts (how it was granted is not known, so its coins never come twice).
## Returns the product ids; their receipts wait in _unsaved until saved.
func _reconcile_orders() -> Array:
	var regained := []
	for key in orders:
		if data.purchase_receipts.has(key):
			continue
		var e: Dictionary = orders[key]
		var id := String(e.id)
		var p := iap(id)
		if p.is_empty():
			continue
		var once: bool = p.get("once", false)
		if bool(e.get("adopted", false)):
			pass   # 1.0.7 took it as delivered by an old build: its grant is already in every save
		elif bool(e.get("restore", false)) or (once and bool(e.get("folded", false))):
			restore_purchase(id)
		elif not (once and data.purchases.has(id)):
			grant_paid(id)
		data.purchase_receipts[key] = id
		_unsaved[key] = true
		regained.append(id)
	return regained

## The first start with the order record: grants per consumable product that
## no receipt accounts for are noted (they come from builds before receipts).
func _start_order_record(now: int) -> void:
	data.orders_since = now
	var slack := {}
	var receipted: Array = data.purchase_receipts.values()
	for p in economy.iap:
		if p.get("once", false):
			continue
		var n := int(data.purchases.get(p.id, 0)) - receipted.count(p.id)
		if n > 0:
			slack[String(p.id)] = n
	data.legacy_slack = slack

## Whether an open order from before the order record (or of unknown time)
## might be one a build without receipts already granted: this product's
## grants outnumber its receipts, and all grants without a receipt outnumber
## the old builds' saved tokens that have none (`old_tokens`), so at least
## one grant has no record at all. Such an order cannot be told apart from a
## never-delivered one, so it is neither granted nor settled (hold_legacy).
## Open orders held as ambiguous (shown by "Restore purchases").
func held_orders() -> int:
	return (data.legacy_held as Dictionary).size()

func legacy_ambiguous(id: String, old_tokens: int) -> bool:
	var slack: Dictionary = data.legacy_slack
	var total := 0
	for k in slack:
		total += int(slack[k])
	return int(slack.get(id, 0)) > 0 and total - old_tokens > 0

## Keeps such an order out of delivery and settlement for good (Google Play
## refunds an order that is never consumed); remembered across restarts.
func hold_legacy(id: String, receipt: String) -> void:
	if not data.legacy_held.has(receipt):
		data.legacy_held[receipt] = id
		save()

## After Play's first full list of open orders: any order from before receipts
## has been seen (and held), so every later order is delivered normally.
func close_legacy_window() -> bool:
	if (data.legacy_slack as Dictionary).is_empty():
		return false
	data.legacy_slack = {}
	save()
	return true

func iap(id: String) -> Dictionary:
	for p in economy.iap:
		if p.id == id:
			return p
	return {}

## Products on sale. A retired product (the 49.99 and 99.99 coin packs,
## 1.1.2: more coins than the game has anything to spend on) is never shown
## or sold again, but its id stays in economy.json so an order of it that
## turns up from an older build is still granted and consumed.
func shop_products() -> Array:
	return economy.iap.filter(func(p): return not p.get("retired", false))

func iap_available(id: String, now: int) -> bool:
	var p := iap(id)
	if p.is_empty() or iap_off or p.get("retired", false):
		return false
	if p.get("once", false) and data.purchases.has(id):
		return false
	if p.has("from_level") and not data.offers.has(id):
		return false
	if p.has("days") and now >= _offer_end(id):
		return false
	return true

## Offers with `from_level` open when the player reaches that level and run
## `days` from then; others with `days` run from the first day played.
## Returns the ids that opened now.
func start_offers(now: int) -> Array:
	var opened: Array = []
	for p in economy.iap:
		if p.has("from_level") and not data.offers.has(p.id) and int(data.unlocked) >= int(p.from_level):
			data.offers[p.id] = now
			opened.append(p.id)
	return opened

func _offer_end(id: String) -> int:
	var p := iap(id)
	var start: int
	if p.has("from_level"):
		start = int(data.offers.get(id, 0))
	else:
		start = Time.get_unix_time_from_datetime_string(data.first_day + "T00:00:00") - tz_seconds
	return start + int(p.days) * 86400

## Seconds left before a time-limited offer disappears (0 if none or over).
func iap_seconds_left(id: String, now: int) -> int:
	if not iap(id).has("days") or not iap_available(id, now):
		return 0
	return maxi(0, _offer_end(id) - now)

## Whole days left before a time-limited offer disappears (0 if none).
func iap_days_left(id: String, now: int) -> int:
	return ceili(iap_seconds_left(id, now) / 86400.0)

## A newly opened offer pops up once by itself; returns true the first time.
func offer_first_show(id: String) -> bool:
	if data.offers_seen.has(id):
		return false
	data.offers_seen.append(id)
	return true

## Grants a completed purchase.
func grant_purchase(id: String, now: int) -> bool:
	if not iap_available(id, now):
		return false
	return grant_paid(id)

## Grants a purchase the store has been paid for: no offer window applies
## (a payment can complete after a limited pack has run out), only "once".
func grant_paid(id: String) -> bool:
	var p := iap(id)
	if p.is_empty() or (p.get("once", false) and data.purchases.has(id)):
		return false
	add_coins(int(p.get("coins", 0)))
	for k in p.get("boosters", {}):
		add_booster(k, int(p.boosters[k]))
	if p.get("no_ads", false):
		data.no_ads = true
	data.purchases[id] = int(data.purchases.get(id, 0)) + 1
	return true

## A one-time pack bought on an earlier install: its flag comes back (no
## more ads, the pack stays hidden) but not its coins and boosters.
func restore_purchase(id: String) -> bool:
	var p := iap(id)
	if p.is_empty() or data.purchases.has(id):
		return false
	if p.get("no_ads", false):
		data.no_ads = true
	data.purchases[id] = 1
	return true

# ---------------------------------------------------------------- candy house
# Rooms come from data/house.json. Each slot holds one of its items and a
# colour (index into the palette, -1 = the item's own colour). Bought items
# stay owned, so switching back to one is free. A piece put away leaves its
# slot empty but still furnished (house.stowed, made on first use): progress
# and gifts stay.

func house_slot(room: String, slot: String) -> Dictionary:
	return data.house.placed.get(room, {}).get(slot, {})

func house_owns(item: String) -> bool:
	return data.house.owned.has(item)

## Puts `item` in the slot, paying its price unless already owned.
func house_place(room: String, slot: String, item: Dictionary) -> bool:
	if not house_owns(item.id):
		# A piece without a price yet (Prices.NOT_FOR_SALE) cannot be bought.
		var price := Prices.item(item)
		if price < 0 or not spend(price):
			return false
		data.house.owned.append(item.id)
	if not data.house.placed.has(room):
		data.house.placed[room] = {}
	var old := house_slot(room, slot)
	if old.is_empty():
		old = house_stowed_piece(room, slot)
	data.house.placed[room][slot] = {"item": item.id, "color": int(old.get("color", -1))}
	data.house.get("stowed", {}).get(room, {}).erase(slot)
	return true

## Takes the piece out of its slot; it stays owned, so putting it (or another
## owned piece) back is free, in the colour it had.
func house_stow(room: String, slot: String) -> bool:
	var e := house_slot(room, slot)
	if e.is_empty():
		return false
	if not data.house.has("stowed"):
		data.house["stowed"] = {}
	if not data.house.stowed.has(room):
		data.house.stowed[room] = {}
	data.house.stowed[room][slot] = e
	data.house.placed[room].erase(slot)
	return true

## The piece put away from a slot ({} if none).
func house_stowed_piece(room: String, slot: String) -> Dictionary:
	return data.house.get("stowed", {}).get(room, {}).get(slot, {})

func house_stowed(room: String, slot: String) -> bool:
	return not house_stowed_piece(room, slot).is_empty()

func house_set_color(room: String, slot: String, color: int) -> bool:
	var e := house_slot(room, slot)
	if e.is_empty():
		return false
	e.color = color
	return true

## Furnished slots (a piece in place or put away) and all slots of a room.
## A slot counts once something of the player's own choosing is in it (or
## put away from it); the free default a slot shows when empty does not.
func house_progress(room_def: Dictionary) -> Vector2i:
	var n := 0
	for s in room_def.slots:
		var free := String(s.get("default", ""))
		var e := house_slot(room_def.id, s.id)
		if e.is_empty() and house_stowed(room_def.id, s.id):
			e = house_stowed_piece(room_def.id, s.id)
		if not e.is_empty() and String(e.get("item", "")) != free:
			n += 1
	return Vector2i(n, room_def.slots.size())

func house_reward_ready(room_def: Dictionary) -> bool:
	var p := house_progress(room_def)
	return p.x == p.y and not data.house.rewarded.has(room_def.id)

## Rooms the player may decorate, in data order. A room opens when the next
## level to play reaches its unlock_level (the first room: level 1; the
## second house, Candy Beach: 31, so it opens with the win on level 30, producer 2026-12-06). Whether the
## earlier rooms are finished does not matter (producer, 2026-12-01).
func house_rooms_open(rooms: Array) -> Array:
	var out: Array = []
	for r in rooms:
		if int(data.unlocked) >= int(r.get("unlock_level", 1)):
			out.append(r)
	return out

## The room the candy house opens on: the last one looked at, if still open,
## else the first.
func house_current(rooms: Array) -> Dictionary:
	var open := house_rooms_open(rooms)
	if open.is_empty():
		return rooms[0] if not rooms.is_empty() else {}
	for r in open:
		if String(r.id) == String(data.house.current):
			return r
	return open[0]

func set_house_current(id: String) -> void:
	data.house.current = id

## An opened room the player has not been told about yet; the first room
## never is (it is open from the start). {} if none.
func house_new_room(rooms: Array) -> Dictionary:
	for r in house_rooms_open(rooms):
		if not rooms.is_empty() and String(r.id) == String(rooms[0].id):
			continue
		if not data.house.seen.has(r.id):
			return r
	return {}

## Announces an opened room once: it becomes the current room and its unlock
## gift is paid. Returns the gift ({} when already announced or not open).
func open_house_room(room_def: Dictionary) -> Dictionary:
	if data.house.seen.has(room_def.id) or int(data.unlocked) < int(room_def.get("unlock_level", 1)):
		return {}
	data.house.seen.append(room_def.id)
	data.house.current = room_def.id
	var g: Dictionary = room_def.get("unlock_gift", {})
	add_coins(int(g.get("coins", 0)))
	for k in g.get("boosters", {}):
		add_booster(k, int(g.boosters[k]))
	return g

## Pays the room's completion reward once; returns it, or {} if not ready.
func claim_house_reward(room_def: Dictionary) -> Dictionary:
	if not house_reward_ready(room_def):
		return {}
	data.house.rewarded.append(room_def.id)
	var r: Dictionary = room_def.reward
	add_coins(int(r.get("coins", 0)))
	for k in r.get("boosters", {}):
		add_booster(k, int(r.boosters[k]))
	return r
