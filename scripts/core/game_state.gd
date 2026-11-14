extends RefCounted
## Complete rules state for one level. Presentation reads this and animates;
## it never decides rules itself.

const BoardRules = preload("res://scripts/core/board_rules.gd")
const Generator = preload("res://scripts/core/level_generator.gd")

const TRAY_SIZE := 7
const HOLD_SIZE := 3
const MATCH := 3

var level: Dictionary
var tiles: Dictionary = {}       # id -> {id, layer, x, y, type, place}
var tray: Array = []             # tile ids, left to right
var hold: Array = []             # tile ids parked by "move out"
var boosters := {"undo": 1, "move_out": 1, "shuffle": 1}
var tray_size := TRAY_SIZE       # 8 with the "extra slot" start booster
var boosters_used := 0
var last_pick: Dictionary = {}   # undo record of the most recent unmatched pick
var solution: Array = []         # board tile ids in an order known to win from now
var cover: Dictionary = {}       # id -> ids that can cover it (fixed geometry)
var covers: Dictionary = {}      # id -> ids it can cover (reverse of `cover`)
var rng := RandomNumberGenerator.new()
var burned := false               # a candle ran out of steps on the board
var jam := 0                      # tray slots still covered in jam (right end)
var gift_top: Dictionary = {}     # gift group -> id of its top tile

func _init(level_def: Dictionary, empty := false) -> void:
	if empty:
		return
	level = level_def
	rng.seed = int(level_def.seed) * 7919
	var made: Dictionary
	if level_def.has("board"):
		made = {"tiles": level_def.board.tiles.duplicate(true), "order": level_def.board.order.duplicate()}
		for t in made.tiles:
			for k in ["id", "layer", "x", "y", "type", "stack", "depth", "ice", "key", "lock", "fuse", "twin", "cloche", "gift", "gd"]:
				if t.has(k):
					t[k] = int(t[k])
	else:
		made = Generator.generate_with_solution(level_def)
	jam = int(level_def.get("jam", 0))
	for t in made.tiles:
		t["place"] = "board"
		tiles[t.id] = t
		if t.has("gift") and (not gift_top.has(t.gift) or int(t.gd) > int(tiles[gift_top[t.gift]].gd)):
			gift_top[t.gift] = t.id
	solution = []
	for id in made.order:
		solution.append(int(id))
	cover = BoardRules.coverers(made.tiles)
	for t in made.tiles:
		covers[t.id] = []
	for id in cover:
		for c in cover[id]:
			covers[c].append(id)

func board_tiles() -> Array:
	return tiles.values().filter(func(t): return t.place == "board")

func is_free(id: int) -> bool:
	if tiles[id].place != "board":
		return false
	for c in cover[id]:
		if tiles[c].place == "board":
			return false
	return true

## What the player can see: mystery tiles keep their dessert hidden until they
## are taken; buried box tiles are blank until they reach the top of the box.
func type_known(id: int) -> bool:
	var t: Dictionary = tiles[id]
	if t.get("mystery", false) and not t.get("revealed", false):
		return false
	if t.has("stack") and not is_free(id):
		return false
	return not gift_closed(id)

## A gift box stays shut (its desserts unseen, none takeable) until the tiles
## beside it and on top of it are gone.
func gift_closed(id: int) -> bool:
	if not tiles[id].has("gift"):
		return false
	var top: int = gift_top[tiles[id].gift]
	return tiles[top].place == "board" and not is_free(top)

## Under a glass dome until a triple of the dessert shown on it is cleared.
func is_domed(id: int) -> bool:
	return tiles[id].has("cloche")

## The tile tied to this one by a ribbon while both are still on the board
## (-1 when none): taking either takes both.
func twin_of(id: int) -> int:
	var t: Dictionary = tiles[id]
	if not t.has("twin") or t.place != "board":
		return -1
	var other := int(t.twin)
	return other if tiles.has(other) and tiles[other].place == "board" else -1

## Tray slots usable now: the jammed ones on the right are not.
func capacity() -> int:
	return tray_size - jam

func is_frozen(id: int) -> bool:
	return int(tiles[id].get("ice", 0)) > 0

func is_locked(id: int) -> bool:
	return tiles[id].has("lock")

## Free, not frozen, locked or domed: the player may take it now. Twins
## only go together, so both must be takeable.
func is_takeable(id: int) -> bool:
	if not _alone_takeable(id):
		return false
	var other := twin_of(id)
	return other < 0 or _alone_takeable(other)

func _alone_takeable(id: int) -> bool:
	return is_free(id) and not is_frozen(id) and not is_locked(id) and not is_domed(id)

func can_pick(id: int) -> bool:
	return not is_finished() and _can_take(id)

func _can_take(id: int) -> bool:
	if not tiles.has(id) or tray.size() >= capacity():
		return false
	var t: Dictionary = tiles[id]
	if t.place == "hold":
		return true
	if t.place != "board" or not is_takeable(id):
		return false
	# Twins need a slot for the second one once the first has landed.
	if twin_of(id) >= 0:
		var after := tray.size() + 1
		var room := capacity()
		if tray.filter(func(x): return int(tiles[x].type) == int(t.type)).size() == 2:
			after -= MATCH
			room = tray_size - maxi(0, jam - 1)
		return after < room
	return true

## Moves a tile into the tray next to its kind and resolves a triple; a
## ribbon twin follows it in the same tap.
## Returns {ok, index, from, matched, thawed, unlocked, lifted, wiped,
## burning, won, lost} and, for twins, `twin` = the second tile's own
## {id, index, matched} (its effects are merged into the lists above):
## `thawed` frozen tiles whose ice dropped, `unlocked` tiles whose lock opened,
## `lifted` tiles whose glass dome came off, `wiped` jammed slots cleaned,
## `burning` candle tiles whose steps dropped (lost when one reaches zero).
func pick(id: int) -> Dictionary:
	if not can_pick(id):
		return {"ok": false}
	var other := twin_of(id)
	var from: String = tiles[id].place
	var hold_index := hold.find(id)
	var res := _place(id)
	res["from"] = from
	var any_match: bool = not res.matched.is_empty()
	if other >= 0:
		var second := _place(other)
		res["twin"] = {"id": other, "index": second.index, "matched": second.matched}
		for k in ["thawed", "unlocked", "lifted"]:
			res[k].append_array(second[k])
		res.wiped += second.wiped
		any_match = any_match or not second.matched.is_empty()
	var burning: Array = []
	for t in tiles.values():
		if t.place == "board" and t.has("fuse"):
			t.fuse = int(t.fuse) - 1
			burning.append(t.id)
			if int(t.fuse) <= 0:
				burned = true
	res["burning"] = burning
	last_pick = {} if any_match else {"id": id, "twin": other, "from": from, "hold_index": hold_index, "burning": burning}
	res["ok"] = true
	res["won"] = is_won()
	res["lost"] = is_lost()
	return res

## One tile into the tray (from the board or the hold) and its triple.
func _place(id: int) -> Dictionary:
	var t: Dictionary = tiles[id]
	if t.place == "hold":
		hold.erase(id)
	var index := _insert_index(int(t.type))
	tray.insert(index, id)
	t.place = "tray"
	t["revealed"] = true
	var matched := _take_triple(int(t.type))
	solution.erase(id)
	var out := _after_match(matched)
	out["index"] = index
	out["matched"] = matched
	return out

## What clearing `matched` does to the rest: one step of thaw for all ice,
## its keys open their locks, domes showing its dessert lift, one jammed
## slot is wiped clean.
func _after_match(matched: Array) -> Dictionary:
	var out := {"thawed": [], "unlocked": [], "lifted": [], "wiped": 0}
	if matched.is_empty():
		return out
	var keys: Array = []
	for m in matched:
		if tiles[m].has("key"):
			keys.append(int(tiles[m].key))
	var kind := int(tiles[matched[0]].type)
	for other in tiles.values():
		if other.place != "board":
			continue
		if int(other.get("ice", 0)) > 0:
			other.ice = int(other.ice) - 1
			out.thawed.append(other.id)
		if other.has("lock") and keys.has(int(other.lock)):
			other.erase("lock")
			out.unlocked.append(other.id)
		if other.has("cloche") and int(other.cloche) == kind:
			other.erase("cloche")
			out.lifted.append(other.id)
	if jam > 0:
		jam -= 1
		out.wiped = 1
	return out

func _insert_index(type: int) -> int:
	var last := -1
	for i in tray.size():
		if int(tiles[tray[i]].type) == type:
			last = i
	return tray.size() if last < 0 else last + 1

func _take_triple(type: int) -> Array:
	var same: Array = tray.filter(func(id): return int(tiles[id].type) == type)
	if same.size() < MATCH:
		return []
	var matched := same.slice(0, MATCH)
	for id in matched:
		tray.erase(id)
		tiles[id].place = "gone"
	return matched

## Undo also rescues the pick that filled the tray or burned out a candle.
func can_undo() -> bool:
	return boosters.undo > 0 and not last_pick.is_empty() and not is_won()

## Returns the tile to where it came from (a twin with it). Result
## {ok, id, to, twin} (twin -1 when none).
func undo() -> Dictionary:
	if not can_undo():
		return {"ok": false}
	var id: int = last_pick.id
	var other: int = int(last_pick.get("twin", -1))
	tray.erase(id)
	if other >= 0:
		tray.erase(other)
		tiles[other].place = "board"
	if last_pick.from == "hold":
		hold.insert(mini(int(last_pick.hold_index), hold.size()), id)
		tiles[id].place = "hold"
	else:
		tiles[id].place = "board"
	var to: String = last_pick.from
	for b in last_pick.get("burning", []):
		tiles[b].fuse = int(tiles[b].fuse) + 1
	burned = false
	last_pick = {}
	_spend("undo")
	return {"ok": true, "id": id, "to": to, "twin": other}

## Also allowed after a full or stuck tray ends the round: parking tiles frees
## the tray and play continues. A burned-out candle cannot be saved this way.
func can_move_out() -> bool:
	return boosters.move_out > 0 and hold.is_empty() and not tray.is_empty() and not is_won() and not burned

## Parks up to three leftmost tray tiles in the hold row. Result {ok, ids}.
func move_out() -> Dictionary:
	if not can_move_out():
		return {"ok": false}
	var ids := tray.slice(0, mini(HOLD_SIZE, tray.size()))
	for id in ids:
		tray.erase(id)
		tiles[id].place = "hold"
		hold.append(id)
	last_pick = {}
	_spend("move_out")
	return {"ok": true, "ids": ids}

func can_shuffle() -> bool:
	return boosters.shuffle > 0 and board_tiles().size() > 1 and not is_finished()

## Re-deals board types so the remaining tiles still have a winning order that
## first completes the partial triples waiting in tray and hold (when ice,
## locks or candles leave no such deal, a plain random re-deal).
func shuffle() -> Dictionary:
	if not can_shuffle():
		return {"ok": false}
	# A gift's three desserts stay together (they are one hidden triple).
	var all_ids: Array = board_tiles().map(func(t): return t.id)
	var board_ids: Array = all_ids.filter(func(bid): return not tiles[bid].has("gift"))
	var counts: Dictionary = {}
	for id in board_ids:
		counts[tiles[id].type] = int(counts.get(tiles[id].type, 0)) + 1
	var pending: Array = []
	for type in counts.keys():
		var outside := (tray + hold).filter(func(id): return int(tiles[id].type) == int(type)).size()
		var need := (MATCH - outside % MATCH) % MATCH
		for i in need:
			pending.append(type)
		counts[type] -= need
	var groups: Array = []
	for type in counts.keys():
		for g in int(counts[type]) / MATCH:
			groups.append(type)
	for i in range(groups.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = groups[i]; groups[i] = groups[j]; groups[j] = tmp
	var free_slots := tray_size - tray.size()
	var max_open := clampi((free_slots - 1) / 2, 1, 3)
	var ice_min := Generator.ice_min_positions(tiles.values(), max_open, pending.size())
	var old_types := {}
	for bid in board_ids:
		old_types[bid] = tiles[bid].type
	var found := false
	for attempt in 40:
		var order := Generator.removal_order(tiles.values(), rng, all_ids, ice_min)
		if order.size() != all_ids.size():
			continue
		var dealt: Array = order.filter(func(bid): return not tiles[bid].has("gift"))
		var types := Generator.assign_along(dealt.size(), groups, max_open, rng, pending)
		for i in dealt.size():
			tiles[dealt[i]].type = types[i]
		var plan: Array = hold.duplicate()
		plan.append_array(order)
		if wins_with(plan):
			solution = order
			found = true
			break
	if not found:
		# Ice, locks or candles leave no proven re-deal right now: deal the
		# same desserts at random anyway (a shuffle always shuffles).
		var pool: Array = board_ids.map(func(bid): return old_types[bid])
		for i in range(pool.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp = pool[i]; pool[i] = pool[j]; pool[j] = tmp
		for i in board_ids.size():
			tiles[board_ids[i]].type = pool[i]
		solution = Generator.removal_order(tiles.values(), rng, all_ids)
	last_pick = {}
	_spend("shuffle")
	return {"ok": true, "ids": board_ids, "proven": found}

## "Magnet" (chosen before the level, used during it): the player taps any
## dessert and it leaves with two more of its kind: those in the tray first,
## then parked ones, then the highest on the board even when buried. Counts as a match (thaws ice, opens locks).
## Returns {ok, ids, unlocked, thawed}.
## Locked and frozen desserts stay put: the magnet neither takes them when
## tapped nor pulls them along (producer, 2026-11-10).
func can_magnet(id: int) -> bool:
	if int(boosters.get("magnet", 0)) <= 0 or is_finished() or not tiles.has(id) or tiles[id].place == "gone":
		return false
	if not _magnet_movable(id):
		return false
	var type := int(tiles[id].type)
	return tiles.values().filter(func(t): return int(t.type) == type and t.place != "gone" and _magnet_movable(t.id)).size() >= MATCH

func _magnet_movable(id: int) -> bool:
	return tiles[id].place != "board" or not (is_locked(id) or is_frozen(id) or is_domed(id) or gift_closed(id))

func magnet(id: int) -> Dictionary:
	if not can_magnet(id):
		return {"ok": false}
	var type := int(tiles[id].type)
	var ids: Array = [id]
	for x in tray + hold:
		if int(tiles[x].type) == type and x != id:
			ids.append(x)
	var rest: Array = board_tiles().filter(func(t): return int(t.type) == type and not ids.has(t.id) and _magnet_movable(t.id))
	rest.sort_custom(func(p, q): return (is_free(p.id) and not is_free(q.id)) or (is_free(p.id) == is_free(q.id) and int(p.layer) > int(q.layer)))
	for t in rest:
		if ids.size() >= MATCH:
			break
		ids.append(t.id)
	ids = ids.slice(0, MATCH)
	for x in ids:
		tray.erase(x)
		hold.erase(x)
		solution.erase(x)
		tiles[x].place = "gone"
		tiles[x]["revealed"] = true
	var out := _after_match(ids)
	last_pick = {}
	boosters.magnet = int(boosters.magnet) - 1
	out["ok"] = true
	out["ids"] = ids
	return out

## Copy of the rules state for look-ahead checks.
func clone():
	var c = get_script().new({}, true)
	c.level = level
	c.tiles = tiles.duplicate(true)
	c.tray = tray.duplicate()
	c.hold = hold.duplicate()
	c.boosters = boosters.duplicate()
	c.cover = cover
	c.covers = covers
	c.burned = burned
	c.tray_size = tray_size
	c.jam = jam
	c.gift_top = gift_top
	return c

## True when taking `plan` (hold tiles, then board tiles) in order wins. A
## twin listed after its partner has already gone with it.
func wins_with(plan: Array) -> bool:
	var c = clone()
	for id in plan:
		if c.tiles[id].place == "gone" or c.tiles[id].place == "tray":
			continue
		if not c.pick(id).ok:
			return false
	return c.is_won()

func _spend(kind: String) -> void:
	boosters[kind] -= 1
	boosters_used += 1

## True once the player has taken any tile (leaving now costs a life).
func started() -> bool:
	return tiles.values().any(func(t): return t.place != "board")

func remaining() -> int:
	return tiles.values().filter(func(t): return t.place != "gone").size()

func is_won() -> bool:
	return remaining() == 0

## True while some tile could still be moved into the tray.
func has_moves() -> bool:
	if tray.size() >= capacity():
		return false
	if not hold.is_empty():
		return true
	for t in board_tiles():
		if _can_take(t.id):
			return true
	return false

## Lost when the tray is full, a candle burned out, or nothing can be taken.
func is_lost() -> bool:
	return not is_won() and (burned or not has_moves())

func lose_reason() -> String:
	if burned:
		return "candle"
	return "tray" if tray.size() >= capacity() else "stuck"

func is_finished() -> bool:
	return is_won() or is_lost()

func stars() -> int:
	return 3 if boosters_used == 0 else (2 if boosters_used == 1 else 1)
