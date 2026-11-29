extends SceneTree
## Paid orders survive save recovery and old saves never pay twice (1.1.3):
## - every delivered order is in its own record beside the save, written
##   before the save that grants it and before Play is told to consume;
## - an unreadable save restored from an older backup, or replaced by new
##   progress, gets each recorded order it lacks back exactly once (coins,
##   boosters, flags), including orders Play has already consumed, and
##   receipts in a 1.0.6 save join the record at the first start;
## - an order granted back from the record is settled only once the save on
##   disk holds it (never while it is only in memory and the record);
## - an open order from a build before receipts that cannot be told apart
##   from a grant with no record (old purchase time, or none at all) is
##   neither granted nor settled, across restarts; every other order,
##   including all new ones, is delivered once;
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
	func get_connection_state() -> int: return 2
	var launches := 0
	func purchase(_id: String, _option: String, _offer: String) -> Dictionary:
		launches += 1
		return {"response_code": 0}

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

func _settled(pair: Array) -> int:
	return pair[1].consumed.size() + pair[1].acknowledged.size()

func _drop(pair: Array) -> void:
	pair[0].queue_free()

func _run() -> void:
	_rollback_checks()
	_new_progress_checks()
	_unwritable_record_checks()
	_legacy_checks()
	_unsaved_settlement_checks()
	_upgrade_receipt_checks()
	_adopted_107_checks()
	_update_first_checks()
	_checkout_ownership_checks()
	_replay_isolation_checks()
	_checkout_timing_checks()
	await _restore_screen_checks()
	await _shop_gate_checks()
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
func _legacy_save(path: String, coins: int, bought: int, receipts := {}) -> void:
	var p := Profile.new(economy, "user://unused.json")
	var d := p._fresh(NOW - 86400)
	for k in ["orders_since", "legacy_slack", "legacy_held"]:
		d.erase(k)
	if receipts.is_empty():
		d.erase("purchase_receipts")
	else:
		d.purchase_receipts = receipts
	d.coins = coins
	d.tutorial_done = true
	if bought > 0:
		d.purchases = {"coins_600": bought}
	_write(path, JSON.stringify(d))

## An order whose signed JSON carries `time` as purchaseTime (absent when
## `has_time` is false).
func timed(token: String, time: Variant, has_time := true) -> Dictionary:
	var o := order("coins_600", token)
	var signed := {"productIds": ["coins_600"], "purchaseToken": token}
	if has_time:
		signed.purchaseTime = time
	o.original_json = JSON.stringify(signed)
	return o

func _legacy_checks() -> void:
	# A: granted by an old build, token lost. B: a different order from back
	# then, never granted. Neither can be told apart: both held, never consumed.
	var path := _dir("legacy_ab").path_join("profile.json")
	_legacy_save(path, 1600, 1)
	var p := _profile(path)
	check(p.data.orders_since == NOW and p.data.legacy_slack == {"coins_600": 1}, "legacy: the grant without a receipt is noted at upgrade (%s)" % [p.data.legacy_slack])
	var pair := _store(p)
	var a := order("coins_600", "token-A", NOW - 7200)
	var b := order("coins_600", "token-B", NOW - 3600)
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [a, b]})
	check(p.data.coins == 1600 and pair[1].consumed.is_empty(), "legacy A and B: neither paid nor consumed (%d, %d consumed)" % [p.data.coins, pair[1].consumed.size()])
	check(not p.data.purchase_receipts.has("token-B".sha256_text()), "legacy B: never recorded as delivered")
	check(Profile.read_save(path).legacy_held.has("token-A".sha256_text()) and Profile.read_save(path).legacy_held.has("token-B".sha256_text()), "legacy A and B: held in the save on disk")
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [a, b]})
	check(p.data.coins == 1600 and pair[1].consumed.is_empty(), "legacy: still held after the window closed")
	pair[0]._on_purchase_updated({"response_code": 0, "purchases": [order("coins_600", "token-new", NOW + 60)]})
	check(p.data.coins == 2200 and pair[1].consumed.size() == 1, "legacy: a new order pays 600 and is consumed (%d)" % p.data.coins)
	_drop(pair)
	p = _profile(path)
	pair = _store(p)
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [a, b]})
	check(p.data.coins == 2200 and pair[1].consumed.is_empty(), "legacy: held across a restart")
	_drop(pair)

	# Unknown or implausible purchase times while a grant has no record: held.
	var cases := {"missing": [null, false], "zero": [0, true], "blank": ["", true], "text": ["abc", true], "negative": [-5, true],
		"null": [null, true], "object": [{"t": 1}, true], "seconds": [NOW - 3600, true], "zone text": ["2027-01-15T08:00:00+14:00", true]}
	for name in cases:
		path = _dir("legacy_time").path_join("profile.json")
		_legacy_save(path, 1600, 1)
		p = _profile(path)
		pair = _store(p)
		pair[0]._on_purchases_query({"response_code": 0, "purchases": [timed("token-t", cases[name][0], cases[name][1])]})
		check(p.data.coins == 1600 and pair[1].consumed.is_empty(), "legacy, purchase time %s: held, not paid again (%d)" % [name, p.data.coins])
		_drop(pair)
	# A valid time after the record started: a new order, paid.
	path = _dir("legacy_time").path_join("profile.json")
	_legacy_save(path, 1600, 1)
	p = _profile(path)
	pair = _store(p)
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [timed("token-at", NOW * 1000)]})
	check(p.data.coins == 2200, "legacy: an order at the record's start is new and pays (%d)" % p.data.coins)
	_drop(pair)

	# Old token kept (the normal old flow): never paid again.
	path = _dir("legacy_token").path_join("profile.json")
	_legacy_save(path, 1600, 1)
	p = _profile(path)
	pair = _store(p, ["token-legacy-kept"])
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [order("coins_600", "token-legacy-kept", NOW - 3600)]})
	check(p.data.coins == 1600 and pair[1].consumed.is_empty(), "legacy token kept: the order is not paid again")
	_drop(pair)

	# Every old grant has its token: any order, whatever its time, pays once.
	for name in ["old time", "no time"]:
		path = _dir("legacy_normal").path_join("profile.json")
		_legacy_save(path, 1600, 1)
		p = _profile(path)
		pair = _store(p, ["token-consumed-long-ago"])
		var o := order("coins_600", "token-normal", NOW - 10) if name == "old time" else timed("token-normal", null, false)
		pair[0]._on_purchases_query({"response_code": 0, "purchases": [o]})
		pair[0]._on_purchases_query({"response_code": 0, "purchases": [o]})
		check(p.data.coins == 2200 and pair[1].consumed.size() == 1, "normal old player, %s: pays 600 once, settled once after the save (%d)" % [name, p.data.coins])
		_drop(pair)

	# An old save that never bought anything: plain delivery.
	path = _dir("legacy_none").path_join("profile.json")
	_legacy_save(path, 300, 0)
	p = _profile(path)
	check(p.data.legacy_slack.is_empty(), "an old save with no purchases notes nothing")
	pair = _store(p)
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [timed("token-plain", null, false)]})
	check(p.data.coins == 900, "a plain order pays 600 (%d)" % p.data.coins)
	_drop(pair)

## Restart while the save still cannot be written: what the record brings
## back is not settled until a save holds it.
func _unsaved_settlement_checks() -> void:
	for product in ["coins_600", "no_ads"]:
		var dir := _dir("unsaved_" + product)
		var path := dir.path_join("profile.json")
		var p := _profile(path)
		p.data.tutorial_done = true
		p.save()
		var start: int = p.data.coins
		var pair := _store(p)
		DirAccess.make_dir_recursive_absolute(path + ".tmp")   # the save cannot be replaced
		var o := order(product, "token-unsaved-" + product, NOW - 20)
		pair[0]._on_purchase_updated({"response_code": 0, "purchases": [o]})
		check(_settled(pair) == 0 and Profile.read_save(path + ".orders").orders.has(("token-unsaved-" + product).sha256_text()), "%s: save blocked, the record holds it, nothing settled" % product)
		_drop(pair)
		p = _profile(path)   # restart, save still blocked
		var got: bool = (p.data.coins == start + 600) if product == "coins_600" else bool(p.data.no_ads)
		check(got and int(Profile.read_save(path).coins) == start and not Profile.read_save(path).no_ads, "%s: restart brings it back in memory, the save on disk still lacks it" % product)
		pair = _store(p)
		pair[0]._on_purchases_query({"response_code": 0, "purchases": [o]})
		check(_settled(pair) == 0, "%s: Play's redelivery is not settled while only memory and the record hold it" % product)
		DirAccess.remove_absolute(path + ".tmp")
		pair[0]._on_purchases_query({"response_code": 0, "purchases": [o]})
		var disk = Profile.read_save(path)
		var on_disk: bool = (int(disk.coins) == start + 600) if product == "coins_600" else bool(disk.no_ads)
		check(_settled(pair) == 1 and on_disk and disk.purchase_receipts.has(("token-unsaved-" + product).sha256_text()), "%s: once the save holds it, settled once" % product)
		check(pair[1].at_consume.is_empty() or int(pair[1].at_consume[0][0].coins) == start + 600, "%s: at the consume the save on disk already has the coins" % product)
		_drop(pair)
		p = _profile(path)
		got = (p.data.coins == start + 600) if product == "coins_600" else bool(p.data.no_ads)
		check(got and (product != "no_ads" or p.data.coins == start), "%s: another restart delivers it no second time" % product)

## A 1.0.6 save: its receipts (orders already consumed) join the record at the
## first start, so a later rollback to a backup from before keeps them.
func _upgrade_receipt_checks() -> void:
	var path := _dir("upgrade_106").path_join("profile.json")
	var p := Profile.new(economy, "user://unused.json")
	var before := p._fresh(NOW - 86400)
	before.erase("orders_since"); before.erase("legacy_slack"); before.erase("legacy_held")
	before.tutorial_done = true
	before.coins = 1000
	var after := before.duplicate(true)
	after.coins = 1600
	after.purchases = {"coins_600": 1}
	after.purchase_receipts = {"token-106".sha256_text(): "coins_600"}
	_write(path + ".bak", JSON.stringify(before))
	_write(path, JSON.stringify(after))
	p = _profile(path)
	check(p.load_state == "ok" and p.data.legacy_slack.is_empty(), "1.0.6 save: loads, every grant has its receipt")
	var record = Profile.read_save(path + ".orders")
	check(record != null and record.orders.has("token-106".sha256_text()), "1.0.6 save: its consumed order joins the record at the first start")
	_write(path, "{\"coins\": 16")
	p = _profile(path)
	check(p.load_state == "restored" and p.data.coins == 1600 and p.data.purchase_receipts.has("token-106".sha256_text()), "1.0.6 save then unreadable: the backup from before the purchase gets its 600 back (%d)" % p.data.coins)
	p = _profile(path)
	check(p.data.coins == 1600, "and keeps exactly that after a restart (%d)" % p.data.coins)
	# No local evidence at all and Play no longer lists the consumed order: nothing to restore.
	path = _dir("no_evidence").path_join("profile.json")
	_write(path + ".bak", JSON.stringify(before))
	_write(path, "{")
	p = _profile(path)
	var pair := _store(p)
	pair[0]._on_purchases_query({"response_code": 0, "purchases": []})
	check(p.data.coins == 1000, "no record, no receipt, nothing from Play: no guessed compensation (%d)" % p.data.coins)
	_drop(pair)

## An order record written by 1.0.7 with "adopted" (taken as delivered by an
## old build): a rollback to a backup that still has the original grant does
## not pay it again; a normal order in the same record still comes back.
func _adopted_107_checks() -> void:
	var path := _dir("adopted_107").path_join("profile.json")
	var p := Profile.new(economy, "user://unused.json")
	var bak := p._fresh(NOW - 86400)
	bak.tutorial_done = true
	bak.coins = 800
	bak.purchases = {"coins_600": 1}
	_write(path + ".bak", JSON.stringify(bak))
	_write(path + ".orders", JSON.stringify({"orders": {
		"token-adopted".sha256_text(): {"id": "coins_600", "restore": false, "adopted": true},
		"token-later".sha256_text(): {"id": "coins_600", "restore": false}}}))
	_write(path, "{")
	p = _profile(path)
	check(p.load_state == "restored" and p.data.coins == 1400, "1.0.7 adopted entry: not paid again, the later normal order comes back (%d, want 800 + 600)" % p.data.coins)
	check(p.data.purchase_receipts.has("token-adopted".sha256_text()), "1.0.7 adopted entry: its receipt is known again")
	check(_profile(path).data.coins == 1400, "1.0.7 adopted entry: the same after a restart")

## An ambiguous old order may come back through a purchase update (no
## checkout running) before Play's first list: held there too.
func _update_first_checks() -> void:
	var path := _dir("update_first").path_join("profile.json")
	_legacy_save(path, 1600, 1)
	var p := _profile(path)
	var pair := _store(p)
	var old := order("coins_600", "token-update-first", NOW - 3600)
	pair[0]._on_purchase_updated({"response_code": 0, "purchases": [old]})
	check(p.data.coins == 1600 and pair[1].consumed.is_empty(), "update before the first list: the ambiguous order is held (%d)" % p.data.coins)
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [old]})
	check(p.data.coins == 1600 and pair[1].consumed.is_empty() and p.held_orders() == 1, "then the first list: still held, once")
	pair[0]._pending_id = "coins_600"
	pair[0]._buy_done = func(_r): pass
	pair[0]._on_purchase_updated({"response_code": 0, "purchases": [order("coins_600", "token-checkout", NOW + 30)]})
	check(p.data.coins == 2200 and pair[1].consumed.size() == 1, "a checkout's own new order still pays at once (%d)" % p.data.coins)
	_drop(pair)

## "Restore purchases" in settings: held orders get their own screen with the
## support route; none and failure keep their messages.
func _restore_screen_checks() -> void:
	var path := _dir("restore_screen").path_join("profile.json")
	var app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": path, "lang": "zh", "page": "home", "fresh": "1"}
	root.add_child(app)
	await create_timer(0.8).timeout
	var fake := FakeClient.new()
	app.iap.add_child(fake)
	app.iap._client = fake
	app.iap._profile = app.profile
	app.popups.close_all()
	app.popups.restore_purchases()
	app.iap._on_purchases_query({"response_code": 0, "purchases": []})
	await process_frame
	check(not app.popups.is_open(), "restore with nothing held and nothing to restore: just the message")
	app.profile.data.legacy_held = {"token-held".sha256_text(): "coins_600"}
	app.popups.restore_purchases()
	app.iap._on_purchases_query({"response_code": 0, "purchases": []})
	await process_frame
	var texts: Array = []
	if app.popups.is_open():
		var stack: Array = [app.popups.open.back()]
		while not stack.is_empty():
			var n = stack.pop_back()
			stack.append_array(n.get_children())
			if n is Label:
				texts.append(String(n.text))
	check(app.popups.is_open() and texts.has("购买待核对") and texts.has("联系我们"), "restore with a held order: the review screen with the contact route (%s)" % [texts.slice(0, 6)])
	var body := ""
	for t in texts:
		if String(t).contains("早期订单"):
			body = String(t)
	check(body != "" and not body.contains("退款") and body.contains("订单号"), "the review screen promises no refund and asks for the Play order number")
	app.popups.close_all()
	app.iap.restore(func(_l, _o): pass)
	app.iap._on_purchases_query({"response_code": 6})
	app.queue_free()
	await create_timer(0.2).timeout

## A checkout cannot start while old orders may still turn up, so an old
## order is never taken for the checkout's own, and a held old order of the
## same product never ends a later checkout early.
func _checkout_ownership_checks() -> void:
	var path := _dir("checkout_owner").path_join("profile.json")
	_legacy_save(path, 1600, 1)
	var p := _profile(path)
	var pair := _store(p)
	var store = pair[0]
	Store.offers["coins_600"] = {"formatted_price": "$0.99"}
	check(not store.can_buy("coins_600"), "before Play's first list after the upgrade: no checkout")
	var old := order("coins_600", "token-owner-old", NOW - 3600)
	store._on_purchases_query({"response_code": 0, "purchases": [old]})
	check(store.can_buy("coins_600") and p.held_orders() == 1, "after it: checkout open, the old order held")
	var results: Array = []
	store._pending_id = "coins_600"
	store._buy_done = func(r): results.append(r)
	store._on_purchase_updated({"response_code": 0, "purchases": [old]})
	check(results.is_empty() and store._buy_done.is_valid(), "the held old order arriving mid-checkout does not end it")
	store._on_purchase_updated({"response_code": 0, "purchases": [timed("token-owner-new", null, false)]})
	check(results == [Store.Result.OK] and p.data.coins == 2200 and pair[1].consumed.size() == 1, "the checkout's own order (even with no time) pays once and ends it OK (%s, %d)" % [results, p.data.coins])
	Store.offers.clear()
	_drop(pair)

## A restore or startup list replaying an order of the same product (already
## delivered, or an old build's) never ends the running checkout: it still
## ends with its own OK, cancel or failure.
func _replay_isolation_checks() -> void:
	var path := _dir("replay_isolation").path_join("profile.json")
	var p := _profile(path)
	p.save()
	var pair := _store(p, ["token-old-build"])
	var store = pair[0]
	var delivered := order("coins_600", "token-delivered", NOW - 600)
	store._on_purchase_updated({"response_code": 0, "purchases": [delivered]})
	var start: int = p.data.coins
	for ending in ["cancel", "fail", "ok"]:
		var results: Array = []
		store._pending_id = "coins_600"
		store._buy_done = func(r): results.append(r)
		store._on_purchases_query({"response_code": 0, "purchases": [delivered, order("coins_600", "token-old-build", NOW - 900)]})
		check(results.is_empty() and store._buy_done.is_valid(), "%s: a restore list replaying a delivered and an old-build order does not end the checkout (%s)" % [ending, results])
		store._on_purchase_updated({"response_code": 0, "purchases": [delivered]})
		check(results.is_empty(), "%s: nor does a purchase update replaying the delivered order" % ending)
		match ending:
			"cancel":
				store._on_purchase_updated({"response_code": 1})
				check(results == [Store.Result.CANCELED] and p.data.coins == start, "cancel: the checkout ends cancelled, nothing granted (%s)" % [results])
			"fail":
				store._on_purchase_updated({"response_code": 6})
				check(results == [Store.Result.ERROR] and p.data.coins == start, "fail: the checkout ends with its failure (%s)" % [results])
			"ok":
				store._on_purchase_updated({"response_code": 0, "purchases": [order("coins_600", "token-checkout-own", NOW + 5)]})
				check(results == [Store.Result.OK] and p.data.coins == start + 600, "ok: its own order pays once and ends it OK (%s, %d)" % [results, p.data.coins])
	# Play says the product is already owned: the list asked for then ends it.
	var results2: Array = []
	Store.offers["coins_600"] = {"formatted_price": "$0.99"}
	pair[1].set_meta("owned", true)
	store._pending_id = "coins_600"
	store._buy_done = func(r): results2.append(r)
	store._owned_query = true
	store._on_purchases_query({"response_code": 0, "purchases": [delivered]})
	check(results2 == [Store.Result.OK], "already owned: Play's list of the open order ends the checkout (%s)" % [results2])
	Store.offers.clear()
	_drop(pair)

## Arrival orders around a real checkout (1.1.3):
## - the player comes back to the game while paying: the resume list brings
##   the checkout's own order before Play's purchase update; it pays and is
##   settled once, and the update that follows still ends the checkout OK;
## - an old build's order (token only) replayed by a purchase update never
##   ends the checkout; it still ends with its own cancel, save failure or OK.
func _checkout_timing_checks() -> void:
	for product in ["coins_600", "no_ads"]:
		var path := _dir("resume_first_" + product).path_join("profile.json")
		var p := _profile(path)
		p.save()
		var start: int = p.data.coins
		var pair := _store(p)
		var store = pair[0]
		Store.offers[product] = {"formatted_price": "$0.99"}
		var results: Array = []
		store.buy(product, func(r): results.append(r))
		check(pair[1].launches == 1 and store._buy_done.is_valid(), "%s: the checkout starts" % product)
		store._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
		var own := order(product, "token-resume-own-" + product, NOW + 30)
		store._on_purchases_query({"response_code": 0, "purchases": [own]})
		var got: bool = (p.data.coins == start + 600) if product == "coins_600" else bool(p.data.no_ads)
		check(got and _settled(pair) == 1 and results.is_empty(), "%s: the resume list brings the checkout's own order first: paid, settled once, checkout still open (%s)" % [product, results])
		store._on_purchase_updated({"response_code": 0, "purchases": [own]})
		got = (p.data.coins == start + 600) if product == "coins_600" else (bool(p.data.no_ads) and p.data.coins == start)
		check(results == [Store.Result.OK] and got and _settled(pair) == 1, "%s: Play's update for it then ends the checkout OK, nothing paid or settled twice (%s, %d, %d)" % [product, results, p.data.coins, _settled(pair)])
		store._on_purchase_updated({"response_code": 0, "purchases": [own]})
		check(results.size() == 1 and _settled(pair) == 1, "%s: a later replay changes nothing" % product)
		# The next checkout of the same product: that order is now a replay.
		if product == "coins_600":
			var next: Array = []
			store.buy(product, func(r): next.append(r))
			store._on_purchase_updated({"response_code": 0, "purchases": [own]})
			check(next.is_empty() and store._buy_done.is_valid(), "the next checkout is not ended by the earlier order")
			store._on_purchase_updated({"response_code": 1})
			check(next == [Store.Result.CANCELED] and p.data.coins == start + 600, "and ends with its own cancel (%s)" % [next])
		Store.offers.clear()
		_drop(pair)

	for ending in ["cancel", "save_failed", "ok"]:
		var path := _dir("legacy_update_" + ending).path_join("profile.json")
		var p := _profile(path)
		p.save()
		var start: int = p.data.coins
		var pair := _store(p, ["token-update-old-build"])
		var store = pair[0]
		Store.offers["coins_600"] = {"formatted_price": "$0.99"}
		var results: Array = []
		store.buy("coins_600", func(r): results.append(r))
		store._on_purchase_updated({"response_code": 0, "purchases": [order("coins_600", "token-update-old-build", NOW - 900)]})
		check(results.is_empty() and store._buy_done.is_valid() and p.data.coins == start, "%s: an old build's order replayed by a purchase update does not end the checkout (%s)" % [ending, results])
		match ending:
			"cancel":
				store._on_purchase_updated({"response_code": 1})
				check(results == [Store.Result.CANCELED] and p.data.coins == start, "cancel: the checkout ends cancelled (%s)" % [results])
			"save_failed":
				DirAccess.make_dir_recursive_absolute(path + ".orders.tmp")
				store._on_purchase_updated({"response_code": 0, "purchases": [order("coins_600", "token-update-new", NOW + 5)]})
				check(results == [Store.Result.SAVE_FAILED] and p.data.coins == start and pair[1].consumed.is_empty(), "save failed: the checkout ends with the save failure, nothing consumed (%s)" % [results])
				DirAccess.remove_absolute(path + ".orders.tmp")
			"ok":
				store._on_purchase_updated({"response_code": 0, "purchases": [order("coins_600", "token-update-new", NOW + 5)]})
				check(results == [Store.Result.OK] and p.data.coins == start + 600 and pair[1].consumed.size() == 1, "ok: its own order pays once and ends it OK (%s, %d)" % [results, p.data.coins])
		Store.offers.clear()
		_drop(pair)
	# Play says the product is owned and its list holds only the old build's order: LEGACY.
	var path := _dir("legacy_owned").path_join("profile.json")
	var p := _profile(path)
	p.save()
	var pair := _store(p, ["token-owned-old-build"])
	var results: Array = []
	pair[0]._pending_id = "coins_600"
	pair[0]._buy_done = func(r): results.append(r)
	pair[0]._owned_query = true
	pair[0]._on_purchases_query({"response_code": 0, "purchases": [order("coins_600", "token-owned-old-build", NOW - 900)]})
	check(results == [Store.Result.LEGACY], "already owned and only an old build's order listed: the checkout ends LEGACY (%s)" % [results])
	_drop(pair)

## A save with old ambiguous orders: the open coin shop shows disabled buy
## buttons until Play's first list, then enables them without re-entering.
func _shop_gate_checks() -> void:
	var path := _dir("shop_gate").path_join("profile.json")
	_legacy_save(path, 1600, 1)
	var app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": path, "lang": "zh", "page": "shop"}
	root.add_child(app)
	await create_timer(0.8).timeout
	app.popups.close_all()
	var fake := FakeClient.new()
	app.iap.add_child(fake)
	app.iap._client = fake
	app.iap._profile = app.profile
	app.iap._ids = PackedStringArray(["coins_600"])
	app.iap._on_product_details({"response_code": 0, "product_details": [
		{"product_id": "coins_600", "one_time_purchase_offer_details_list": [{"formatted_price": "$0.99", "price_amount_micros": 990000}]}]})
	if app.page.has_method("open_tab"):
		app.page.open_tab("coins")
	await create_timer(0.3).timeout
	var button := _paid_button(app.page, "coins_600")
	check(button != null and button.disabled, "old save, before Play's first list: the open shop's buy button is disabled")
	app.iap._on_purchases_query({"response_code": 0, "purchases": []})
	await create_timer(0.3).timeout
	button = _paid_button(app.page, "coins_600")
	check(button != null and not button.disabled, "after it: the same open shop's buy button is enabled, no re-entering")
	Store.offers.clear()
	app.queue_free()
	await create_timer(0.2).timeout

func _paid_button(page: Node, id: String) -> BaseButton:
	if page == null:
		return null
	var holder := page.find_child("Paid_" + id, true, false)
	if holder == null:
		return null
	if holder is BaseButton:
		return holder
	var stack: Array = [holder]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is BaseButton:
			return n
		stack.append_array(n.get_children())
	return null
