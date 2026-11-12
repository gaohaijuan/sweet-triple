extends Node
## In-app purchases behind one interface. On Android with the Google Play
## Billing plugin (addons/GodotGooglePlayBilling) it talks to Google Play:
## prices come from Play in the player's own currency, purchases go through
## Play's payment sheet, and every purchase is consumed (coin packs) or
## acknowledged (one-time packs) after it is granted - Play refunds anything
## left unhandled for three days. Elsewhere (desktop, tests) it is a mock:
## every purchase succeeds after a short delay.

signal purchase_finished(product_id: String, ok: bool)
## Play's prices arrived (or changed): pages showing prices may redraw.
signal prices_changed

const PLUGIN := "GodotGooglePlayBilling"
const CLIENT := "res://addons/GodotGooglePlayBilling/BillingClient.gd"
const TOKENS_PATH := "user://iap_tokens.json"
const RESP_OK := 0
const USER_CANCELED := 1
const ITEM_ALREADY_OWNED := 7
const PURCHASED := 1
const PENDING := 2

## Product id -> Play's one-time offer for it ({formatted_price,
## price_amount_micros, price_currency_code, ...}); filled once Play answers.
static var offers := {}
## True when the Play store is in use (an Android build with the plugin).
static var live := false

var fail_next := false          # mock: make the next purchase fail
## Product ids that are bought once (acknowledged, never consumed).
var once_ids: Array = []
var product_ids: PackedStringArray = []
## Called with (product_id, restore_only) for a paid purchase that no
## buy() call is waiting for: one finished later (pending payment), or one
## found unhandled at start-up, or a one-time pack found by "restore".
var on_unclaimed := Callable()
## Base64 public key from Play Console (Monetization setup); when set, a
## purchase whose signature does not match it is ignored.
var public_key := ""

var _client: Node
var _waiting := {}              # product id -> done Callable of buy()
var _handled: Array = []        # purchase tokens already granted
var _restore_done := Callable()

func setup(economy: Dictionary) -> void:
	for p in economy.iap:
		product_ids.append(String(p.id))
		if p.get("once", false):
			once_ids.append(String(p.id))
	if FileAccess.file_exists("res://data/store.json"):
		var cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/store.json"))
		if cfg is Dictionary:
			public_key = String(cfg.get("public_key", ""))
	if not Engine.has_singleton(PLUGIN) or not ResourceLoader.exists(CLIENT):
		return
	live = true
	_load_tokens()
	_client = load(CLIENT).new()
	add_child(_client)
	_client.connected.connect(_on_connected)
	_client.query_product_details_response.connect(_on_product_details)
	_client.query_purchases_response.connect(_on_purchases_query)
	_client.on_purchase_updated.connect(_on_purchase_updated)
	_client.start_connection()

## Play's price for a product, e.g. "US$0.99" or "¥160"; "" if Play has not
## (yet) offered it.
static func play_price(product_id: String) -> String:
	var o: Dictionary = offers.get(product_id, {})
	return String(o.get("formatted_price", ""))

## Play's price in micros (1/1,000,000 of the currency unit); 0 if unknown.
static func play_micros(product_id: String) -> int:
	return int(offers.get(product_id, {}).get("price_amount_micros", 0))

static func play_currency() -> String:
	for o in offers.values():
		return String(o.get("price_currency_code", ""))
	return ""

## Whether a product can be bought right now.
func can_buy(product_id: String) -> bool:
	return not live or offers.has(product_id)

func buy(product_id: String, done: Callable) -> void:
	if not live:
		get_tree().create_timer(0.6).timeout.connect(func():
			var ok := not fail_next
			fail_next = false
			purchase_finished.emit(product_id, ok)
			done.call(ok))
		return
	if not can_buy(product_id) or _waiting.has(product_id):
		done.call(false)
		return
	var r: Dictionary = _client.purchase(product_id)
	var code := int(r.get("response_code", -1))
	if code == ITEM_ALREADY_OWNED:
		# Paid before but never handed out: hand it out now via the query.
		_client.query_purchases(0)
	if code != RESP_OK:
		done.call(false)
		return
	_waiting[product_id] = done

## Restores one-time packs bought before (after a reinstall or on a new
## phone); `done` gets the restored product ids.
func restore(done: Callable) -> void:
	if not live:
		get_tree().create_timer(0.4).timeout.connect(func(): done.call([]))
		return
	_restore_done = done
	_client.query_purchases(0)

# ---------------------------------------------------------------- Play

func _on_connected() -> void:
	_client.query_product_details(product_ids, 0)
	_client.query_purchases(0)

func _on_product_details(r: Dictionary) -> void:
	if int(r.get("response_code", -1)) != RESP_OK:
		return
	for d in r.get("product_details", []):
		var list = d.get("one_time_purchase_offer_details_list")
		if list is Array and not list.is_empty():
			offers[String(d.product_id)] = _cheapest(list)
	prices_changed.emit()

static func _cheapest(list: Array) -> Dictionary:
	var best: Dictionary = list[0]
	for o in list:
		if int(o.get("price_amount_micros", 0)) < int(best.get("price_amount_micros", 0)):
			best = o
	return best

func _on_purchase_updated(r: Dictionary) -> void:
	var code := int(r.get("response_code", -1))
	if code != RESP_OK:
		# Cancelled or failed: every waiting buy() ends without a purchase.
		for id in _waiting.keys():
			_finish(id, false)
		return
	for p in r.get("purchases", []):
		_handle(p, false)

func _on_purchases_query(r: Dictionary) -> void:
	var restored: Array = []
	if int(r.get("response_code", -1)) == RESP_OK:
		for p in r.get("purchases", []):
			var id := _handle(p, true)
			if id != "" and once_ids.has(id):
				restored.append(id)
	if _restore_done.is_valid():
		var cb := _restore_done
		_restore_done = Callable()
		cb.call(restored)

## Hands out one Play purchase and settles it with Play. Returns its
## product id ("" if nothing was done).
func _handle(p: Dictionary, from_query: bool) -> String:
	var ids: Array = Array(p.get("product_ids", []))
	if ids.is_empty():
		return ""
	var id := String(ids[0])
	var token := String(p.get("purchase_token", ""))
	if int(p.get("purchase_state", 0)) != PURCHASED:
		# Pending (paid later, e.g. cash at a shop): nothing to hand out yet.
		if _waiting.has(id):
			_finish(id, false)
		return ""
	if not _signed(p):
		push_warning("IAP: signature mismatch for %s" % id)
		return ""
	var once := once_ids.has(id)
	if not _handled.has(token):
		# A one-time pack Play already acknowledged was handed out on some
		# earlier install: only its flag comes back (no second coins).
		var restore_only: bool = once and bool(p.get("is_acknowledged", false))
		if _waiting.has(id) and not from_query:
			_finish(id, true)
		elif on_unclaimed.is_valid():
			on_unclaimed.call(id, restore_only)
		_handled.append(token)
		_save_tokens()
	if once:
		if not bool(p.get("is_acknowledged", false)):
			_client.acknowledge_purchase(token)
	else:
		_client.consume_purchase(token)
	return id

func _finish(id: String, ok: bool) -> void:
	var done: Callable = _waiting.get(id, Callable())
	_waiting.erase(id)
	purchase_finished.emit(id, ok)
	if done.is_valid():
		done.call(ok)

## Checks Play's signature over the purchase JSON with the app's public key.
func _signed(p: Dictionary) -> bool:
	if public_key == "":
		return true
	var key := CryptoKey.new()
	var pem := "-----BEGIN PUBLIC KEY-----\n%s\n-----END PUBLIC KEY-----\n" % public_key
	if key.load_from_string(pem, true) != OK:
		return false
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(String(p.get("original_json", "")).to_utf8_buffer())
	var sig := Marshalls.base64_to_raw(String(p.get("signature", "")))
	return Crypto.new().verify(HashingContext.HASH_SHA256, ctx.finish(), sig, key)

func _load_tokens() -> void:
	if FileAccess.file_exists(TOKENS_PATH):
		var a = JSON.parse_string(FileAccess.get_file_as_string(TOKENS_PATH))
		if a is Array:
			_handled = a

func _save_tokens() -> void:
	var f := FileAccess.open(TOKENS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_handled.slice(-200)))
