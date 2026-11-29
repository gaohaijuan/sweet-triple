extends Node
## Billing owns delivery. UI callbacks only report the result.

signal prices_changed

enum Result { OK, UNAVAILABLE, CANCELED, PENDING, ERROR, SAVE_FAILED, LEGACY }

const Profile = preload("res://scripts/meta/profile.gd")
const PLUGIN := "GodotGooglePlayBilling"
const CLIENT := "res://addons/GodotGooglePlayBilling/BillingClient.gd"
const LEGACY_PATH := "user://iap_tokens.json"
const RESP_OK := 0
const USER_CANCELED := 1
const ITEM_ALREADY_OWNED := 7
const PURCHASED := 1
const PENDING := 2

static var offers := {}

var on_delivered := Callable()
var _profile: Profile
var _client: Node
var _verification_key: CryptoKey
var _package_name := ""
var _ids := PackedStringArray()
var _legacy := {}
var _settling := {}
var _pending_id := ""
var _buy_done := Callable()
var _buy_generation := 0
var _restore_done := Callable()
var _query_due := false
var _held: Array[Callable] = []
## The running checkout was told the product is already owned: Play's next
## list of open orders is how it ends (and only then may a listed order end it).
var _owned_query := false
## Orders of the running checkout's product first delivered while it runs:
## a resume or restore list can bring the checkout's own order in before
## Play's purchase update for it, which then still ends the checkout (OK,
## settled once) instead of being taken for a replay (1.1.3).
var _checkout_receipts := {}
## "Preview purchases" is open: no checkout, restore or store query until it
## closes. Play results that land meanwhile wait as well, so nothing reaches the
## real wallet or receipts, or opens a popup, during the preview; when it closes
## they settle in order, then a query asked for meanwhile runs.
var paused := false:
	set(value):
		paused = value
		if paused:
			return
		if _query_due:
			_settling.clear()
		var held := _held
		_held = []
		for event in held:
			event.call()
		if _query_due and _client != null:
			_query_due = false
			if _client.is_ready():
				_query_store()
			elif _client.get_connection_state() != 1:
				_client.start_connection()

func setup(profile: Profile) -> void:
	_profile = profile
	offers.clear()
	if profile.iap_off or OS.get_name() != "Android":
		return
	if not Engine.has_singleton(PLUGIN) or not ResourceLoader.exists(CLIENT):
		return
	var cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/store.json"))
	if not cfg is Dictionary or cfg.get("play_billing_enabled", false) != true:
		return
	var encoded := String(cfg.get("public_key", "")).strip_edges()
	_package_name = String(cfg.get("package_name", "")).strip_edges()
	if encoded.is_empty() or _package_name.is_empty():
		return
	var key := CryptoKey.new()
	var pem := "-----BEGIN PUBLIC KEY-----\n%s\n-----END PUBLIC KEY-----" % encoded
	if key.load_from_string(pem, true) != OK:
		return
	_verification_key = key
	for product in profile.economy.iap:
		_ids.append(String(product.id))
	_read_legacy()
	_client = load(CLIENT).new()
	add_child(_client)
	_client.connected.connect(_query_store)
	_client.disconnected.connect(_on_disconnected)
	_client.connect_error.connect(func(_code, _message): _on_disconnected())
	_client.query_product_details_response.connect(_on_product_details)
	_client.query_purchases_response.connect(_on_purchases_query)
	_client.on_purchase_updated.connect(_on_purchase_updated)
	_client.start_connection()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED and _client != null:
		if paused:
			_query_due = true
			return
		_settling.clear()
		if _client.is_ready():
			_query_store()
		elif _client.get_connection_state() != 1:
			_client.start_connection()

func _exit_tree() -> void:
	if is_instance_valid(_client):
		_client.end_connection()
	offers.clear()

static func play_price(product_id: String) -> String:
	return String(offers.get(product_id, {}).get("formatted_price", ""))

## No checkout while an order from a build before receipts may still turn up
## (until Play's first full list after the upgrade): every order a checkout
## brings back is then the player's new one, never mistaken for an old one.
func can_buy(product_id: String) -> bool:
	if _profile != null and _profile.iap(product_id).get("retired", false):
		return false
	return not paused and _client != null and _client.is_ready() and not play_price(product_id).is_empty() \
		and (_profile == null or (_profile.data.legacy_slack as Dictionary).is_empty())

func buy(product_id: String, done: Callable) -> void:
	# One checkout at a time, and a one-time product already owned is never paid twice.
	var owned: bool = _profile != null and _profile.iap(product_id).get("once", false) and _profile.data.purchases.has(product_id)
	if owned or not can_buy(product_id) or _buy_done.is_valid():
		done.call(Result.UNAVAILABLE)
		return
	_pending_id = product_id
	_buy_done = done
	_buy_generation += 1
	var attempt := _buy_generation
	var offer: Dictionary = offers[product_id]
	var response: Dictionary = _client.purchase(product_id, String(offer.get("purchase_option_id", "")), String(offer.get("offer_id", "")))
	var code := int(response.get("response_code", -1))
	if code == ITEM_ALREADY_OWNED:
		_settling.clear()
		_owned_query = true
		_client.query_purchases(0)
	elif code != RESP_OK:
		_finish(Result.CANCELED if code == USER_CANCELED else Result.ERROR)
	if _buy_done.is_valid():
		get_tree().create_timer(120.0).timeout.connect(func():
			if attempt == _buy_generation:
				_finish(Result.ERROR))

## A configured Play Billing client can restore owned products even if it must reconnect.
func supports_restore() -> bool:
	return is_instance_valid(_client)

func restore(done: Callable) -> void:
	if paused or _client == null or not _client.is_ready() or _restore_done.is_valid():
		done.call([], false)
		return
	_restore_done = done
	_settling.clear()
	_client.query_purchases(0)

func _query_store() -> void:
	if paused:
		_query_due = true
		return
	_client.query_product_details(_ids, 0)
	_client.query_purchases(0)

func _on_disconnected() -> void:
	offers.clear()
	prices_changed.emit()
	_finish(Result.UNAVAILABLE)
	_finish_restore([], false)

func _on_product_details(response: Dictionary) -> void:
	offers.clear()
	if int(response.get("response_code", -1)) == RESP_OK:
		for product in response.get("product_details", []):
			var id := String(product.get("product_id", ""))
			if id not in _ids:
				continue
			for option in product.get("one_time_purchase_offer_details_list", []):
				if not option is Dictionary or String(option.get("formatted_price", "")).strip_edges().is_empty():
					continue
				if not offers.has(id) or int(option.get("price_amount_micros", 0)) < int(offers[id].get("price_amount_micros", 0)):
					offers[id] = option
	prices_changed.emit()

func _on_purchase_updated(response: Dictionary) -> void:
	if paused:
		_held.append(_on_purchase_updated.bind(response))
		return
	var code := int(response.get("response_code", -1))
	if code != RESP_OK:
		_finish(Result.CANCELED if code == USER_CANCELED else Result.ERROR)
		return
	for purchase in response.get("purchases", []):
		_handle(purchase)

func _on_purchases_query(response: Dictionary) -> void:
	if paused:
		_held.append(_on_purchases_query.bind(response))
		return
	var restored: Array[String] = []
	var ok := int(response.get("response_code", -1)) == RESP_OK
	if ok:
		for purchase in response.get("purchases", []):
			var id := _handle(purchase, true)
			if id.is_empty():
				var ids := Array(purchase.get("product_ids", []))
				if ids.size() == 1 and int(purchase.get("purchase_state", 0)) == PURCHASED and _profile.iap(String(ids[0])).get("once", false):
					ok = false
			elif _profile.iap(id).get("once", false) and id not in restored:
				restored.append(id)
		# Play's full list of open orders has been seen once: any order from
		# before receipts is in it (and held); later orders deliver normally,
		# and checkout opens on the screen already showing.
		if _profile.close_legacy_window():
			prices_changed.emit()
	_finish_restore(restored, ok)

func _handle(purchase: Dictionary, from_query := false) -> String:
	var ids := Array(purchase.get("product_ids", []))
	if ids.size() != 1:
		return ""
	var id := String(ids[0])
	var product := _profile.iap(id)
	if product.is_empty():
		return ""
	# Whether this order may end the running checkout: Play's purchase update
	# for it (or the list asked for when Play said the product is owned). A
	# restore or startup list replaying an order of the same product never
	# does, so the checkout keeps waiting for its own OK, cancel or failure.
	var mine := id == _pending_id and (not from_query or _owned_query)
	if int(purchase.get("purchase_state", 0)) != PURCHASED:
		if mine:
			_finish(Result.PENDING if int(purchase.get("purchase_state", 0)) == PENDING else Result.ERROR)
		return ""
	var receipt := String(purchase.get("purchase_token", ""))
	if receipt.is_empty() or int(purchase.get("quantity", 1)) != 1 or not _verified(purchase, id, receipt):
		if mine:
			_finish(Result.ERROR)
		return ""
	var key := receipt.sha256_text()
	# An old build's order. It is the checkout's answer only when Play said the
	# product is owned; arriving any other way (a list, or a purchase update
	# replaying it) it never ends the checkout, which waits for its own order,
	# cancel or failure (1.1.3).
	if _legacy.has(key) and not _profile.data.purchase_receipts.has(key):
		if mine and _owned_query:
			_finish(Result.LEGACY)
		return ""
	var once := bool(product.get("once", false))
	var acknowledged := bool(purchase.get("is_acknowledged", false))
	# An open order from a build before receipts that may or may not have been
	# granted (its grant could be one with no record): never granted, never
	# settled, so it can neither pay twice nor be swallowed; Play refunds an
	# order that is not consumed.
	# Never the running checkout's own order (no checkout starts while such
	# orders can still turn up, see can_buy), so its result is left alone.
	if _profile.data.legacy_held.has(key):
		return ""
	# Any path: Play's purchase updates may also bring such an order back.
	if not once and not _profile.data.purchase_receipts.has(key) \
			and _maybe_before_record(purchase) and _profile.legacy_ambiguous(id, _old_tokens()):
		_profile.hold_legacy(id, key)
		return ""
	# An order already delivered (a replay) ends the checkout only when Play
	# said the product is owned, or when it was first delivered during this
	# checkout (a list beat Play's update for it); otherwise the checkout's
	# own order is still to come.
	mine = mine and (_owned_query or not _profile.data.purchase_receipts.has(key) or _checkout_receipts.has(key))
	var committed := _profile.commit_purchase(id, key, once and acknowledged)
	if committed == Profile.PurchaseCommit.GRANTED and id == _pending_id and _buy_done.is_valid() and not mine:
		_checkout_receipts[key] = true
	if committed == Profile.PurchaseCommit.FAILED:
		if mine:
			_finish(Result.SAVE_FAILED)
		return ""
	# The wallet and receipt are durable before Google is notified. On resume or
	# reconnect, an unsettled order can be retried without granting it again.
	if not _settling.has(key) and not (once and acknowledged):
		_settling[key] = true
		if once:
			_client.acknowledge_purchase(receipt)
		else:
			_client.consume_purchase(receipt)
	if mine:
		_finish(Result.OK)
	if committed in [Profile.PurchaseCommit.GRANTED, Profile.PurchaseCommit.RESTORED] and on_delivered.is_valid():
		on_delivered.call(id, committed == Profile.PurchaseCommit.RESTORED)
	return id

func _finish(result: Result) -> void:
	var done := _buy_done
	_owned_query = false
	_checkout_receipts.clear()
	_pending_id = ""
	_buy_done = Callable()
	if done.is_valid():
		done.call(result)

func _finish_restore(items: Array, ok: bool) -> void:
	var done := _restore_done
	_restore_done = Callable()
	if done.is_valid():
		done.call(items, ok)

## Client-side signature check for isolated licensing trials. Production
## fulfillment should validate the order and its purchase state on a backend.
func _verified(purchase: Dictionary, id: String, receipt: String) -> bool:
	if _verification_key == null or String(purchase.get("package_name", "")) != _package_name:
		return false
	var raw := String(purchase.get("original_json", ""))
	var signed = JSON.parse_string(raw)
	if not signed is Dictionary or String(signed.get("packageName", "")) != _package_name:
		return false
	var ids: Variant = signed.get("productIds", [signed.get("productId", "")])
	if not ids is Array or ids != [id] or String(signed.get("purchaseToken", signed.get("token", ""))) != receipt:
		return false
	var signature := Marshalls.base64_to_raw(String(purchase.get("signature", "")))
	if signature.is_empty():
		return false
	return Crypto.new().verify(HashingContext.HASH_SHA1, raw.sha1_buffer(), signature, _verification_key)

## Play's purchase time in epoch milliseconds: the signed order JSON's
## purchaseTime, else the billing plugin's purchase_time; -1 when neither is
## a plausible millisecond time (missing, text, negative, seconds, ...).
static func purchase_time_ms(purchase: Dictionary) -> int:
	var raw := String(purchase.get("original_json", ""))
	var signed = JSON.parse_string(raw) if not raw.is_empty() else null
	for value in [signed.get("purchaseTime") if signed is Dictionary else null, purchase.get("purchase_time")]:
		if (value is int or value is float) and float(value) >= 1.0e12 and float(value) < 1.0e14:
			return int(value)
	return -1

## Bought before this save started its order record, or at an unknown time.
func _maybe_before_record(purchase: Dictionary) -> bool:
	var at := purchase_time_ms(purchase)
	return at < 0 or at < int(_profile.data.orders_since) * 1000

## Old builds' saved tokens that no receipt has taken over.
func _old_tokens() -> int:
	var n := 0
	for key in _legacy:
		if not _profile.data.purchase_receipts.has(key):
			n += 1
	return n

func _read_legacy() -> void:
	if not FileAccess.file_exists(LEGACY_PATH):
		return
	var tokens = JSON.parse_string(FileAccess.get_file_as_string(LEGACY_PATH))
	if tokens is Array:
		for token in tokens:
			if token is String and not token.is_empty():
				_legacy[token.sha256_text()] = true
