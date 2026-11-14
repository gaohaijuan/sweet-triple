extends RefCounted
## Pure geometry of the stacked board and the side boxes. No nodes, no animation.

static func overlaps(a: Dictionary, b: Dictionary) -> bool:
	return absi(int(a.x) - int(b.x)) < 2 and absi(int(a.y) - int(b.y)) < 2

## Board tiles are covered by overlapping tiles on higher layers; box tiles are
## covered by any deeper-placed tile in the same box. The two never touch.
## A gift is three tiles in one board spot: the upper ones cover the lower,
## and the box stays shut until its neighbours are gone (see `coverers`).
static func covered(tile: Dictionary, others: Array) -> bool:
	for o in others:
		if _covers(o, tile):
			return true
	return false

static func _covers(o: Dictionary, t: Dictionary) -> bool:
	if o.id == t.id:
		return false
	if t.has("stack"):
		return o.has("stack") and int(o.stack) == int(t.stack) and int(o.depth) > int(t.depth)
	if o.has("stack"):
		return false
	if t.has("gift") and o.has("gift") and int(o.gift) == int(t.gift):
		return int(o.gd) > int(t.gd)
	return int(o.layer) > int(t.layer) and overlaps(t, o)

## Same-layer tiles right beside a gift (left, right, above, below): the
## gift opens once these and everything on top of it are gone.
static func beside(t: Dictionary, o: Dictionary) -> bool:
	if o.has("stack") or o.has("gift") or int(o.layer) != int(t.layer):
		return false
	var dx := absi(int(o.x) - int(t.x))
	var dy := absi(int(o.y) - int(t.y))
	return (dx == 2 and dy == 0) or (dx == 0 and dy == 2)

## For every tile, the ids of tiles that could ever cover it. Geometry never
## changes during a level, so this is computed once and checked cheaply later.
## A gift's neighbours count as covering it: taking them is what opens it.
static func coverers(tiles: Array) -> Dictionary:
	var out := {}
	for t in tiles:
		var list: Array = []
		for o in tiles:
			if _covers(o, t) or (t.has("gift") and beside(t, o)):
				list.append(o.id)
		out[t.id] = list
	return out

## Ids of tiles the player can actually see at the start: at least one of the
## tile's four half-cells is not under a higher tile. Box tiles count only when
## on top of their pile.
static func peeking(tiles: Array) -> Dictionary:
	var cover := coverers(tiles)
	var by_id := {}
	for t in tiles:
		by_id[t.id] = t
	var out := {}
	for t in tiles:
		if t.has("stack"):
			if cover[t.id].is_empty():
				out[t.id] = true
			continue
		for dx in 2:
			for dy in 2:
				var cx := int(t.x) + dx
				var cy := int(t.y) + dy
				var hidden := false
				for c in cover[t.id]:
					var o: Dictionary = by_id[c]
					if cx >= int(o.x) and cx < int(o.x) + 2 and cy >= int(o.y) and cy < int(o.y) + 2:
						hidden = true
						break
				if not hidden:
					out[t.id] = true
	return out
