extends SceneTree

const Store = preload("res://scripts/services/purchase_service.gd")
const Profile = preload("res://scripts/meta/profile.gd")
const Ads = preload("res://scripts/services/ad_service.gd")

class FakeClient extends Node:
	var consumed: Array[String] = []
	var acknowledged: Array[String] = []
	var launches: Array[Array] = []
	var queries := 0
	var response := 0
	func is_ready() -> bool: return true
	func query_product_details(_ids: PackedStringArray, _type: int) -> void: pass
	func query_purchases(_type: int) -> void: queries += 1
	func consume_purchase(receipt: String) -> void: consumed.append(receipt)
	func acknowledge_purchase(receipt: String) -> void: acknowledged.append(receipt)
	func end_connection() -> void: pass
	func purchase(id: String, option: String, offer: String) -> Dictionary:
		launches.append([id, option, offer])
		return {"response_code": response}

class FixtureStore extends "res://scripts/services/purchase_service.gd":
	func _verified(purchase: Dictionary, _id: String, _receipt: String) -> bool:
		return bool(purchase.get("fixture_verified", false))

var checks := 0
var failures := 0

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ", what)

func order(id: String, token: String, state := 1, acknowledged := false) -> Dictionary:
	return {"product_ids": PackedStringArray([id]), "purchase_token": token, "purchase_state": state,
		"is_acknowledged": acknowledged, "quantity": 1, "fixture_verified": true}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var qa := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--qa-root="):
			qa = arg.trim_prefix("--qa-root=")
	if not qa.is_absolute_path() or not DirAccess.dir_exists_absolute(qa):
		printerr("Specify an isolated absolute --qa-root directory")
		quit(2)
		return
	var economy = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	var stamp := str(Time.get_ticks_usec())
	var path := qa.path_join("billing-" + stamp + ".json")
	var profile := Profile.new(economy, path)
	profile.load_or_create(1800000000)
	var beginning: int = profile.data.coins
	var fake := FakeClient.new()
	var store := FixtureStore.new()
	root.add_child(store)
	store.add_child(fake)
	store._client = fake
	store._profile = profile
	store._ids = PackedStringArray(["coins_600", "starter", "no_ads", "limited"])
	var completions: Array[int] = []
	var done := func(result: int): completions.append(result)
	var notices: Array[Array] = []
	store.on_delivered = func(id, restored): notices.append([id, restored])

	store.buy("coins_600", done)
	check(completions.pop_back() == Store.Result.UNAVAILABLE and fake.launches.is_empty(), "no price means no purchase")
	store._on_product_details({"response_code": 0, "product_details": [
		{"product_id": "coins_600", "one_time_purchase_offer_details_list": [
			{"formatted_price": "1,99 €", "price_amount_micros": 1990000, "purchase_option_id": "regular"},
			{"formatted_price": "0,99 €", "price_amount_micros": 990000, "purchase_option_id": "sale", "offer_id": "discount"},
		]},
	]})
	check(Store.play_price("coins_600") == "0,99 €", "regional Play string preserved")
	store.buy("coins_600", done)
	check(fake.launches.back() == ["coins_600", "sale", "discount"], "checkout uses exactly the displayed option")
	store._on_purchase_updated({"response_code": 1})
	check(completions.pop_back() == Store.Result.CANCELED and profile.data.coins == beginning, "cancel cannot grant")
	store.buy("coins_600", done)
	store._on_purchase_updated({"response_code": 0, "purchases": [order("coins_600", "fixture-complete", 2)]})
	check(completions.pop_back() == Store.Result.PENDING and fake.consumed.is_empty(), "pending cannot grant or settle")
	store._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(fake.queries == 1, "resume asks Play for paid or pending orders")
	var paid := order("coins_600", "fixture-complete")
	store._on_purchases_query({"response_code": 0, "purchases": [paid, paid]})
	check(profile.data.coins == beginning + 600 and fake.consumed.size() == 1, "one grant and consume for duplicate completion")
	var persisted = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(int(persisted.coins) == beginning + 600 and persisted.purchase_receipts["fixture-complete".sha256_text()] == "coins_600", "receipt and wallet in the same persistent snapshot")

	var fresh := Profile.new(economy, path)
	fresh.load_or_create(1800000000)
	store._profile = fresh
	store._settling.clear()
	store._on_purchases_query({"response_code": 0, "purchases": [paid]})
	check(fresh.data.coins == beginning + 600 and fake.consumed.size() == 2, "restarts retry settlement without regranting")
	check(notices.size() == 1, "a replay does not notify delivery twice")

	store.buy("coins_600", done)
	fresh.path = qa.path_join("missing-" + stamp).path_join("profile.json")
	var retry := order("coins_600", "fixture-retry")
	store._on_purchase_updated({"response_code": 0, "purchases": [retry]})
	check(completions.pop_back() == Store.Result.SAVE_FAILED, "failed save is shown to the buyer")
	check(fresh.data.coins == beginning + 600 and fake.consumed.size() == 2, "failed write rolls back balance and prevents consume")
	check(not fresh.data.purchase_receipts.has("fixture-retry".sha256_text()), "failed write rolls back receipt")
	fresh.path = path
	store._on_purchases_query({"response_code": 0, "purchases": [retry]})
	check(fresh.data.coins == beginning + 1200 and fake.consumed.size() == 3, "same callback can safely retry after storage recovers")

	var once := order("starter", "fixture-starter")
	store._on_purchases_query({"response_code": 0, "purchases": [once, once]})
	check(fresh.data.coins == beginning + 2700 and fresh.booster_count("magnet") == 2 and fake.acknowledged.size() == 1, "starter grants original coins and boosters once, then acknowledges")
	var restored := []
	store.restore(func(items, ok): restored.assign([items, ok]))
	store._on_purchases_query({"response_code": 0, "purchases": [order("no_ads", "fixture-no-ads", 1, true), order("limited", "fixture-old-limited", 1, true)]})
	check(restored.size() == 2 and restored[1] and restored[0] == ["no_ads", "limited"], "restore reports acknowledged nonconsumables")
	check(fresh.data.no_ads and fresh.data.coins == beginning + 2700 and fake.acknowledged.size() == 1, "acknowledged order restores entitlement, never repeat coins")
	var failed_restore := []
	fresh.path = qa.path_join("missing-" + stamp).path_join("profile.json")
	store.restore(func(items, ok): failed_restore.assign([items, ok]))
	store._on_purchases_query({"response_code": 0, "purchases": [order("no_ads", "fixture-restore-write-error", 1, true)]})
	check(failed_restore.size() == 2 and not failed_restore[1], "restore cannot report success when storage fails")
	fresh.path = path

	var bad := order("coins_600", "fixture-fake-signature")
	bad.fixture_verified = false
	var multi := order("coins_600", "fixture-unconfigured-quantity")
	multi.quantity = 2
	store._legacy["fixture-legacy".sha256_text()] = true
	store._on_purchases_query({"response_code": 0, "purchases": [order("not-a-sku", "fixture-unknown"), bad, multi, order("coins_600", "fixture-legacy")]})
	check(fresh.data.coins == beginning + 2700 and fake.consumed.size() == 3, "unknown, unverified, multi-quantity and ambiguous legacy orders never grant")
	# A second tap while paying, or an owned one-time product, starts no checkout.
	store._on_product_details({"response_code": 0, "product_details": [
		{"product_id": "coins_600", "one_time_purchase_offer_details_list": [{"formatted_price": "0,99 €", "price_amount_micros": 990000, "purchase_option_id": "regular"}]},
		{"product_id": "no_ads", "one_time_purchase_offer_details_list": [{"formatted_price": "2,99 €", "price_amount_micros": 2990000, "purchase_option_id": "regular"}]},
	]})
	var launched := fake.launches.size()
	store.buy("coins_600", done)
	store.buy("coins_600", done)
	check(fake.launches.size() == launched + 1 and completions.pop_back() == Store.Result.UNAVAILABLE, "a rapid second tap starts no second checkout")
	store._on_purchase_updated({"response_code": 1})
	completions.clear()
	store.buy("no_ads", done)
	check(completions.pop_back() == Store.Result.UNAVAILABLE and fake.launches.size() == launched + 1, "an owned remove-ads is never paid twice")

	# Remove ads on a fresh account: only a paid order unlocks it, once.
	var buyer := Profile.new(economy, qa.path_join("noads-" + stamp + ".json"))
	buyer.load_or_create(1800000000)
	store._profile = buyer
	store._settling.clear()
	var coins_before: int = buyer.data.coins
	store.buy("no_ads", done)
	store._on_purchase_updated({"response_code": 1})
	check(completions.pop_back() == Store.Result.CANCELED and not buyer.data.no_ads, "cancelled remove-ads does not unlock")
	store.buy("no_ads", done)
	store._on_purchase_updated({"response_code": 6})
	check(completions.pop_back() == Store.Result.ERROR and not buyer.data.no_ads, "failed remove-ads does not unlock")
	var acks := fake.acknowledged.size()
	store.buy("no_ads", done)
	store._on_purchase_updated({"response_code": 0, "purchases": [order("no_ads", "fixture-noads", 2)]})
	check(completions.pop_back() == Store.Result.PENDING and not buyer.data.no_ads and fake.acknowledged.size() == acks, "pending remove-ads does not unlock or settle")
	var paid_noads := order("no_ads", "fixture-noads")
	store._on_purchases_query({"response_code": 0, "purchases": [paid_noads, paid_noads]})
	check(buyer.data.no_ads and fake.acknowledged.size() == acks + 1 and buyer.data.coins == coins_before, "a paid remove-ads unlocks and acknowledges once, with no coins")
	var reopened := Profile.new(economy, buyer.path)
	reopened.load_or_create(1800000000)
	store._profile = reopened
	store._settling.clear()
	store._on_purchases_query({"response_code": 0, "purchases": [order("no_ads", "fixture-noads", 1, true)]})
	check(reopened.data.no_ads and fake.acknowledged.size() == acks + 1 and reopened.data.coins == coins_before, "after a restart remove-ads stays on without a second grant or acknowledgement")

	# Retired coin packs (49.99, 99.99; 1.1.2): never shown or sold, but an
	# order of one from an older build is still granted and consumed, once.
	var keeper := Profile.new(economy, qa.path_join("retired-" + stamp + ".json"))
	keeper.load_or_create(1800000000)
	store._profile = keeper
	store._settling.clear()
	store._ids = PackedStringArray(["coins_600", "coins_16000", "coins_45000", "coins_95000"])
	var shown := keeper.shop_products().map(func(q): return q.id)
	check("coins_16000" in shown and not "coins_45000" in shown and not "coins_95000" in shown and shown.size() == 7, "the shop lists seven products, the two big packs gone (%s)" % [shown])
	check(not keeper.iap_available("coins_45000", 1800000000) and not keeper.iap_available("coins_95000", 1800000000) and keeper.iap_available("coins_16000", 1800000000), "retired packs are never offered; 19.99 still is")
	store._on_product_details({"response_code": 0, "product_details": [
		{"product_id": "coins_95000", "one_time_purchase_offer_details_list": [{"formatted_price": "$99.99", "price_amount_micros": 99990000, "purchase_option_id": "regular"}]},
		{"product_id": "coins_16000", "one_time_purchase_offer_details_list": [{"formatted_price": "$19.99", "price_amount_micros": 19990000, "purchase_option_id": "regular"}]},
	]})
	launched = fake.launches.size()
	completions.clear()
	store.buy("coins_95000", done)
	check(not store.can_buy("coins_95000") and completions.pop_back() == Store.Result.UNAVAILABLE and fake.launches.size() == launched, "a retired pack cannot be bought even if Play still prices it")
	check(store.can_buy("coins_16000"), "the 19.99 pack can still be bought")
	var used := fake.consumed.size()
	var keep_coins: int = keeper.data.coins
	var late := order("coins_95000", "fixture-retired")
	store._on_purchases_query({"response_code": 0, "purchases": [late, late]})
	check(keeper.data.coins == keep_coins + 95000 and fake.consumed.size() == used + 1, "an old order of a retired pack is granted and consumed once")

	var normal := Store.new()
	root.add_child(normal)
	normal.setup(profile)
	normal.buy("coins_600", done)
	check(completions.pop_back() == Store.Result.UNAVAILABLE, "desktop and disabled configuration cannot simulate payment")
	var key := Crypto.new().generate_rsa(2048)
	normal._verification_key = key
	normal._package_name = "org.example.billingqa"
	var receipt := JSON.stringify({"packageName": normal._package_name, "productId": "coins_600", "purchaseToken": "fixture-rsa"})
	var signature := Crypto.new().sign(HashingContext.HASH_SHA1, receipt.sha1_buffer(), key)
	var signed := {"package_name": normal._package_name, "original_json": receipt, "signature": Marshalls.raw_to_base64(signature)}
	check(normal._verified(signed, "coins_600", "fixture-rsa"), "local signature check accepts the bound purchase fields")
	check(not normal._verified(signed, "coins_3300", "fixture-rsa"), "same signature cannot change the product")
	check(not normal._verified(signed, "coins_600", "wrong-token"), "same signature cannot change the order identity")
	var ads := Ads.new()
	root.add_child(ads)
	ads.setup(false)
	var grant := [true]
	ads.show_rewarded("win_double", func(ok): grant[0] = ok)
	check(not grant[0], "advertising disabled cannot award a synthetic reward")

	store.queue_free()
	normal.queue_free()
	ads.queue_free()
	await process_frame
	print("Billing checks: %d, failures: %d" % [checks, failures])
	quit(0 if failures == 0 else 1)
