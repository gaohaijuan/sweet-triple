extends SceneTree
## Living-room layout (data/house.json). The coffee table, the rug and the
## armchair are one group: the rug is centred on the table and the armchair
## keeps its place beside it, so moving the table means moving all three (the
## producer, 2026-11-26). Every rug lies wholly on the floor, clear of the fence
## and the front wall, measured on the rug's own scalloped outline. The table
## stays close in front of every sofa. Rugs grew in 0.9.4 (460 -> 520 wide),
## still centred on the table. The cabinets stand on the floor with their back
## to the wall (0.9.5; they used to sink into the wall and look hung on it).

var checks := 0
var failures: Array[String] = []

## Where the rug and each armchair stand relative to the table's floor point.
const RUG_FROM_TABLE := Vector2(-1.0, -9.0)
const CHAIR_FROM_TABLE := {"chair_donut": Vector2(195.7, -49.3), "chair_jelly": Vector2(201.2, -46.6), "chair_icecream": Vector2(195.2, -49.4)}

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok: failures.append(what)

func _initialize() -> void:
	call_deferred("_run")

func _slot(room: Dictionary, id: String) -> Dictionary:
	for s in room.slots:
		if s.id == id:
			return s
	return {}

## Where a piece's floor point is: its own "pos", else the slot's.
func _at(room: Dictionary, slot_id: String, item: Dictionary) -> Vector2:
	var p: Array = item.get("pos", room.layout.slots[slot_id].pos)
	return Vector2(p[0], p[1])

## The rug's outline in its own pixels: the farthest opaque pixel from the
## anchor along each of 120 rays.
func _outline(img: Image, centre: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var reach := maxf(img.get_width(), img.get_height())
	for i in 120:
		var dir := Vector2.from_angle(TAU * i / 120.0)
		var last := 0.0
		var r := 0.0
		while r < reach:
			var p := centre + dir * r
			if p.x < 0 or p.y < 0 or p.x >= img.get_width() or p.y >= img.get_height():
				break
			if img.get_pixelv(p).a > 0.5:
				last = r
			r += 1.0
		out.append(dir * last)
	return out

func _run() -> void:
	var house: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/house.json"))
	var room: Dictionary = house.rooms[0]
	# The floor as drawn: the painted room is cut along art_floor (1.2.1, 69);
	# layout.floor is only the tap outline now.
	var floor_pts := PackedVector2Array()
	for p in room.layout.get("art_floor", room.layout.floor.points):
		floor_pts.append(Vector2(p[0], p[1]))
	var table_slot := _slot(room, "table")
	var table_at := Vector2(room.layout.slots.table.pos[0], room.layout.slots.table.pos[1])
	for table in table_slot.items:
		check(_at(room, "table", table) == table_at, "%s stands on the table spot" % table.id)

	# The group: rug centred on the table, armchair beside it.
	for chair in _slot(room, "chair").items:
		var off: Vector2 = _at(room, "chair", chair) - table_at
		check(CHAIR_FROM_TABLE.has(chair.id) and off.distance_to(CHAIR_FROM_TABLE[chair.id]) < 0.5, "%s keeps its place beside the table (%s)" % [chair.id, off])

	for rug in _slot(room, "rug").items:
		var at := _at(room, "rug", rug)
		check((at - table_at).distance_to(RUG_FROM_TABLE) < 0.5, "%s centred on the table (%s)" % [rug.id, at - table_at])
		check(rug.width >= 520, "%s is the bigger size (%d)" % [rug.id, rug.width])
		var tex: Texture2D = load("res://assets/house/%s.png" % rug.id)
		check(tex != null, "%s art loads" % rug.id)
		if tex == null:
			continue
		var img := tex.get_image()
		if img.is_compressed():
			img.decompress()
		var k := float(rug.width) / img.get_width()
		var squash: float = rug.bend[1][1]
		var worst := INF
		for o in _outline(img, Vector2(rug.anchor[0], rug.anchor[1])):
			var edge := at + Vector2(o.x * k, o.y * k * squash)
			var inside := Geometry2D.is_point_in_polygon(edge, floor_pts)
			var gap := INF
			for i in floor_pts.size():
				var near := Geometry2D.get_closest_point_to_segment(edge, floor_pts[i], floor_pts[(i + 1) % floor_pts.size()])
				gap = minf(gap, edge.distance_to(near))
			worst = minf(worst, gap if inside else -gap)
		check(worst >= 0.0, "%s lies wholly on the floor (closest %.1f px to its outline)" % [rug.id, worst])
		print("RUG %s width=%d closest_to_floor_outline=%.1f" % [rug.id, rug.width, worst])

	# Each cabinet's feet and base: on the floor, 0-10 px in front of the foot of
	# the wall behind it (the floor outline's back-left edge).
	var wall_a := floor_pts[0]
	var wall_b := floor_pts[1]
	var cab_cfg: Dictionary = room.layout.slots.cabinet
	for cab in _slot(room, "cabinet").items:
		var tex: Texture2D = load("res://assets/house/%s.png" % cab.id)
		if tex == null:
			check(false, "%s art loads" % cab.id)
			continue
		var img := tex.get_image()
		if img.is_compressed():
			img.decompress()
		var w := img.get_width()
		var k := float(cab.width) / w
		var flip := bool(cab.get("flip", false))
		var ax := float(cab.anchor[0])
		var at := _at(room, "cabinet", cab)
		var npos := at - Vector2((w - ax) if flip else ax, float(cab.anchor[1])) * k
		var xf := Transform2D()
		var bend = cab.get("bend", cab_cfg.get("bend"))
		if bend != null:
			var bx := Vector2(bend[0][0], bend[0][1])
			var by := Vector2(bend[1][0], bend[1][1])
			var pv := at - npos
			xf = Transform2D(bx, by, pv - bx * pv.x - by * pv.y)
		var lowest := img.get_used_rect().end.y
		var nearest := INF
		for x in w:
			var y := -1
			for yy in range(img.get_height() - 1, -1, -1):
				if img.get_pixel(x, yy).a > 0.5:
					y = yy
					break
			# Only the feet and the base (the bottom quarter), not an overhang.
			if y < 0 or y < lowest - img.get_height() * 0.25:
				continue
			var q := Vector2(((w - x) if flip else x) * k, y * k)
			var s := npos + xf * q
			var wall_y := wall_a.y + (s.x - wall_a.x) * (wall_b.y - wall_a.y) / (wall_b.x - wall_a.x)
			nearest = minf(nearest, s.y - wall_y)
		check(nearest >= 0.0 and nearest <= 10.0, "%s stands on the floor against the wall (%.1f px in front of it)" % [cab.id, nearest])
		print("CABINET %s %.1f px in front of the wall" % [cab.id, nearest])

	# The table in front of the sofa: its floor point no further than 170 px
	# from the sofa's, and in front of it (lower on screen).
	for sofa in _slot(room, "sofa").items:
		for table in table_slot.items:
			var gap := _at(room, "table", table) - _at(room, "sofa", sofa)
			check(gap.y > 0.0 and gap.length() <= 170.0, "%s close in front of %s (%s)" % [table.id, sofa.id, gap])
	print(JSON.stringify({"checks": checks, "failures": failures.size(), "errors": failures}))
	quit(0 if failures.is_empty() else 1)
