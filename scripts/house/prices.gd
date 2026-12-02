extends RefCounted
## Prices kept in one table (data/house_prices.json) for pieces the producer
## has not priced yet: the mint curtain and the four garden areas (1.2.1).
## A missing price (null) means not on sale: the piece can be tried on but
## there is no buy button. It never turns into a free 0.
## Debug builds also read user://house_test_prices.json (same keys) so the
## buying flow can be tested before the real prices exist; tests can set
## `test` directly.

const NOT_FOR_SALE := -1
static var _table: Dictionary = {}
static var _loaded := false
static var test: Dictionary = {}

static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/house_prices.json"))
	if d is Dictionary:
		_table = d.get("prices", {})
	if OS.is_debug_build() and FileAccess.file_exists("user://house_test_prices.json"):
		var t: Variant = JSON.parse_string(FileAccess.get_file_as_string("user://house_test_prices.json"))
		if t is Dictionary:
			for k in t:
				if t[k] != null:
					test[String(k)] = int(t[k])

## Whole coins, or NOT_FOR_SALE.
static func of(id: String) -> int:
	_load()
	if test.has(id):
		return int(test[id])
	var v: Variant = _table.get(id)
	if v == null:
		return NOT_FOR_SALE
	return int(v)

## A house item's price: its own, else the table's.
static func item(it: Dictionary) -> int:
	if it.get("price") != null:
		return int(it.price)
	return of(String(it.get("id", "")))
