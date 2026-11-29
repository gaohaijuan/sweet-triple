extends SceneTree
## Paid orders survive save recovery and old saves never pay twice (1.0.7):
## - every delivered order is in its own record beside the save, written
##   before the save that grants it and before Play is told to consume;
## - an unreadable save restored from an older backup, or replaced by new
##   progress, gets each recorded order it lacks back exactly once (coins,
##   boosters, flags), including orders Play has already consumed;
## - a save from a build before receipts (grant saved, token lost, order still
##   open) is not paid again: the open order from before the record is taken
##   as delivered only while grants without any record exist, and only during
##   Play's first full list; normal new orders are always delivered;
## - the record cannot be written: no grant, no consume.
## Offline fixtures and fake Play only. Run with -- --qa-root=<dir>.

const Store = preload("res://scripts/services/purchase_service.gd")
const Profile = preload("res://scripts/meta/profile.gd")
const NOW := 1800000000

class FakeClient extends Node:
	var consumed: Array[String] = []
	var acknowledged: Array[String] = []
	## The save on disk when Play is asked to consume (the record must hold the order).
	var path := ""
	var at_consume: Array = []
	func is_ready() -> bool: return true
	func query_product_details(_ids: PackedStringArray, _type: int) -> void: pass
	func query_purchases(_type: int) -> void: pass
	func consume_purchase(receipt: String) -> void:
		consumed.append(receipt)
		at_consume.append([Profile.read_save(path), Profile.read_save(path + ".orders")])
	func acknowledge_purchase(receipt: String) -> void: acknowledged.append(receipt)
	func end_connection() -> void: pass

class FixtureStore extends "res://scripts/services/purchase_service.gd":
	func _verified(purchase: Dictionary, _id: String, _receipt: String) -> bool:
		return bool(purchase.get("fixture_verified", false))

var checks := 0
var failures: Array[String] = []
var qa_root := ""
var economy: Dictionary

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--qa-root="):
			qa_root = argument.trim_prefix("--qa-root=")
	if qa_root == "":
		push_error("Dedicated --qa-root directory required")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(qa_root)
	economy = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	call_deferred("_run")

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures.append(what)

func _dir(name: String) -> String:
	var d := qa_root.path_join(name)
	if DirAccess.dir_exists_absolute(d):
		for f in DirAccess.get_files_at(d):
			DirAccess.remove_absolute(d.path_join(f))
	DirAccess.make_dir_recursive_absolute(d)
	return d

func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()

## A Play order; `bought` is Play's purchase time in unix seconds (0 = none given).
func order(id: String, token: String, bought := 0, acknowledged := false) -> Dictionary:
	var o := {"product_ids": PackedStringArray([id]), "purchase_token": token, "purchase_state": 1,
		"is_acknowledged": acknowledged, "quantity": 1, "fixture_verified": true}
	if bought > 0:
		o.original_json = JSON.stringify({"purchaseTime": bought * 1000, "productIds": [id], "purchaseToken": token})
	return o

func _profile(path: String, now := NOW) -> Profile:
	var p := Profile.new(economy, path)
	p.load_or_create(now)
	return p

func _store(profile: Profile, legacy_tokens: Array = []) -> Array:
	var fake := FakeClient.new()
	fake.path = profile.path
	var store := FixtureStore.new()
	root.add_child(store)
	store.add_child(fake)
	store._client = fake
	store._profile = profile
	store._ids = PackedStringArray(["coins_600", "starter", "no_ads", "limited"])
	for t in legacy_tokens:
		store._legacy[String(t).sha256_text()] = true
	return [store, fake]

func _drop(pair: Array) -> void:
	pair[0].queue_free()

func _run() -> void:
	_rollback_checks()
	_new_progress_checks()
	_unwritable_record_checks()
	_legacy_checks()
	await process_frame
	print("purchase_ledger_tests: %d checks, %d failures" % [checks, failures.size()])
	for f in failures:
		printerr("FAIL: ", f)
	quit(0 if failures.is_empty() else 1)

## The backup is older than the purchase, and the save is then unreadable.
func _rollback_checks() -> void:
	for consumed in [true, false]:
		var label := "rollback (order %s)" % ("already consumed" if consumed else "still open")
		var path := _dir("rollback_%s" % consumed).path_join("profile.json")
		var p := _profile(path)
		p.data.tutorial_done = true
		p.save()
		var before: int = p.data.coins
		var pair := _store(p)
		var paid := order("coins_600", "token-roll-%s" % consumed, NOW - 60)
		pair[0]._on_purchase_updated({"response_code": 0, "purchases": [paid]})
		var fake: FakeClient = pair[1]
		check(p.data.coins == before + 600 and fake.consumed.size() == 1, "%s: the purchase pays 600 and is consumed" % label)
		var snap: Array = fake.at_consume[0]
		check(snap[0] != null and int(snap[0].coins) == before + 600 and snap[1] != null and snap[1].orders.has(String("token-roll-%s" % consumed).sha256_text()), "%s: save and order record both hold it before Play is told to consume" % label)
		check(int(Profile.read_save(path + ".bak").coins) == before and not Profile.read_save(path + ".bak").purchase_receipts.has(String("token-roll-%s" % consumed).sha256_text()), "%s: the backup is older than the purchase" % label)
		_drop(pair)
		_write(path, '{"coins": 9')
		p = _profile(path)
		check(p.load_state == "restored" and p.data.coins == before + 600, "%s: restored from the older backup, the 600 come back (%s, %d)" % [label, p.load_state, p.data.coins])
		check(p.data.purchase_receipts.has(String("token-roll-%s" % consumed).sha256_text()), "%s: with its receipt" % label)
		pair = _store(p)
		fake = pair[1]
		pair[0]._on_purchases_query({"response_code": 0, "purchases": [] if consumed else [paid]})
		check(p.data.coins == before + 600, "%s: Play's list (%s) adds nothing more (%d)" % [label, "empty" if consumed else "order again", p.data.coins])
		check(fake.consumed.size() == (0 if consumed else 1), "%s: an open order is consumed after the record, once" % label)
		pair[0]._on_purchases_query({"response_code": 0, "purchases": [paid]})
		check(p.data.coins == before + 600, "%s: another delivery cannot pay twice" % label)
		check(p.save() and int(_profile(path).data.coins) == before + 600, "%s: and a restart keeps exactly the restored balance" % label)
		_drop(pair)

	# Boosters from a pack, then spent coins: the pack's coins and boosters come back.
	var path := _dir("rollback_pack").path_join("profile.json")
	var p := _profile(path)
	p.data.tutorial_done = true
	p.save()
	var coins: int = p.data.coins
	var pack := p.iap("starter")
	var kind := String(pack.boosters.keys()[0])
	var magnets: int = p.booster_count(kind)
	var pair := _store(p)
	pair[0]._on_purchase_updated({"response_code": 0, "purchases": [order("starter", "token-starter", NOW - 30)]})
	check(p.data.coins == coins + int(pack.get("coins", 0)) and p.booster_count(kind) == magnets + int(pack.boosters[kind]), "pack: coins and boosters granted")
	_drop(pair)
	_write(path, "")
	p = _profile(path)
	check(p.load_state == "restored" and p.data.coins == coins + int(pack.get("coins", 0)) and p.booster_count(kind) == magnets + int(pack.boosters[kind]) and p.data.purchases.has("starter"), "pack: after the rollback its coins, boosters and one-time flag come back")

## Unreadable save and no backup: the new progress keeps what was paid for.
func _new_progress_checks() -> void:
	var path := _dir("new_progress").path_join("profile.json")
	var p := _profile(path)
	p.data.tutorial_done = true
	p.save()
	var start: int = p.data.coins
	var pair := _store(p)
	pair[0]._on_purchase_updated({"response_code": 0, "purchases": [order("coins_600", "token-np", NOW - 60)]})
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [order("no_ads", "token-np-ads", NOW - 50, true)]})
	check(p.data.no_ads and p.data.coins == start + 600, "new progress: bought coins and a restored remove-ads")
	_drop(pair)
	DirAccess.remove_absolute(path + ".bak")
	_write(path, "{")
	p = _profile(path)
	check(p.load_state == "unreadable" and p.data.coins == start and not p.data.no_ads, "new progress: unreadable, nothing granted before the player chooses")
	p.start_over()
	check(p.data.coins == start + 600 and p.data.no_ads, "new progress: starting over brings back the 600 coins and remove-ads (%d)" % p.data.coins)
	check(p.save() and int(_profile(path).data.coins) == start + 600, "new progress: kept after a restart, not granted again")

## The order record cannot be written: nothing is granted or consumed.
func _unwritable_record_checks() -> void:
	var dir := _dir("unwritable")
	var path := dir.path_join("profile.json")
	var p := _profile(path)
	p.save()
	var start: int = p.data.coins
	DirAccess.make_dir_recursive_absolute(path + ".orders.tmp")   # blocks the record's write
	var pair := _store(p)
	var results: Array = []
	pair[0]._pending_id = "coins_600"
	pair[0]._buy_done = func(r): results.append(r)
	var paid := order("coins_600", "token-blocked", NOW - 10)
	pair[0]._on_purchase_updated({"response_code": 0, "purchases": [paid]})
	check(results == [Store.Result.SAVE_FAILED] and p.data.coins == start and pair[1].consumed.is_empty(), "record unwritable: the buyer is told, no coins, no consume (%s)" % [results])
	check(int(Profile.read_save(path).coins) == start, "record unwritable: the save on disk is unchanged")
	DirAccess.remove_absolute(path + ".orders.tmp")
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [paid]})
	check(p.data.coins == start + 600 and pair[1].consumed.size() == 1, "once writable, the same order is delivered once and consumed")
	_drop(pair)

## Saves from builds before receipts (grants counted in purchases, tokens in
## user://iap_tokens.json, no receipts, no order record).
func _legacy_save(path: String, coins: int, bought: int) -> void:
	var p := Profile.new(economy, "user://unused.json")
	var d := p._fresh(NOW - 86400)
	d.erase("purchase_receipts")
	d.erase("orders_since")
	d.erase("legacy_slack")
	d.coins = coins
	d.tutorial_done = true
	if bought > 0:
		d.purchases = {"coins_600": bought}
	_write(path, JSON.stringify(d))

func _legacy_checks() -> void:
	# Grant saved, token lost, consume never finished: the open order is not paid again.
	var path := _dir("legacy_lost").path_join("profile.json")
	_legacy_save(path, 1600, 1)
	var p := _profile(path)
	check(p.data.orders_since == NOW and p.data.legacy_slack == {"coins_600": 1}, "legacy: the grant without a receipt is noted at upgrade (%s)" % [p.data.legacy_slack])
	var pair := _store(p)
	var old := order("coins_600", "token-legacy-open", NOW - 3600)
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [old]})
	check(p.data.coins == 1600 and pair[1].consumed.size() == 1, "legacy: the open order from back then is consumed without a second 600 (%d)" % p.data.coins)
	check(Profile.read_save(path).purchase_receipts.has("token-legacy-open".sha256_text()) and pair[1].at_consume[0][0] != null and pair[1].at_consume[0][0].purchase_receipts.has("token-legacy-open".sha256_text()), "legacy: its receipt is saved before the consume")
	check(p.data.legacy_slack.is_empty(), "legacy: nothing left to take over after Play's first list")
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [old]})
	check(p.data.coins == 1600, "legacy: the same order again changes nothing")
	pair[0]._on_purchase_updated({"response_code": 0, "purchases": [order("coins_600", "token-legacy-new", NOW + 60)]})
	check(p.data.coins == 2200, "legacy: a new order after the upgrade pays its 600 (%d)" % p.data.coins)
	_drop(pair)
	# The adopted order survives a rollback without being paid then either.
	_write(path, "nope")
	var back := _profile(path)
	check(back.load_state == "restored" and back.data.purchase_receipts.has("token-legacy-open".sha256_text()), "legacy: after a rollback the adopted order is still known")
	check(back.data.coins == int(Profile.read_save(path + ".bak").coins) + (600 if not Profile.read_save(path + ".bak").purchase_receipts.has("token-legacy-new".sha256_text()) else 0), "legacy: the rollback adds back only the new order, never the adopted one (%d)" % back.data.coins)

	# Old token kept (the normal old flow): never paid again, never taken over.
	path = _dir("legacy_token").path_join("profile.json")
	_legacy_save(path, 1600, 1)
	p = _profile(path)
	pair = _store(p, ["token-legacy-kept"])
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [order("coins_600", "token-legacy-kept", NOW - 3600)]})
	check(p.data.coins == 1600 and pair[1].consumed.is_empty(), "legacy token kept: the order is not paid again")
	_drop(pair)

	# A normal old player (bought once, token kept, that order long consumed)
	# buys again: the new order pays even if its time reads as old.
	path = _dir("legacy_normal").path_join("profile.json")
	_legacy_save(path, 1600, 1)
	p = _profile(path)
	pair = _store(p, ["token-consumed-long-ago"])
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [order("coins_600", "token-new-early-clock", NOW - 10)]})
	check(p.data.coins == 2200 and pair[1].consumed.size() == 1, "normal old player: a new order pays 600 (every old grant has its token) (%d)" % p.data.coins)
	_drop(pair)

	# After Play's first list nothing is taken over any more.
	path = _dir("legacy_window").path_join("profile.json")
	_legacy_save(path, 1600, 1)
	p = _profile(path)
	pair = _store(p)
	pair[0]._on_purchases_query({"response_code": 0, "purchases": []})
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [order("coins_600", "token-late", NOW - 3600)]})
	check(p.data.coins == 2200, "after Play's first list an order is always delivered (%d)" % p.data.coins)
	_drop(pair)

	# Orders with no purchase time, and a never-bought old save: normal delivery.
	path = _dir("legacy_none").path_join("profile.json")
	_legacy_save(path, 300, 0)
	p = _profile(path)
	check(p.data.legacy_slack.is_empty(), "an old save with no purchases notes nothing")
	pair = _store(p)
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [order("coins_600", "token-plain")]})
	check(p.data.coins == 900, "a plain order pays 600 (%d)" % p.data.coins)
	_drop(pair)
