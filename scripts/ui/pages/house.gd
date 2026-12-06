extends Control
## Candy house (mockups H1_A decorating, H2_A item drawer, H3_A room done).
## The room is layers on one canvas: the empty room art, wallpaper and floor
## patterns multiplied onto its plain walls and floor, the windows and
## fireplace put back on top, curtains, furniture sorted by depth, and the
## front wall. Empty slots show a "+"; tapping a placed thing selects it and
## offers colour / swap. Room data and slot positions: data/house.json.

const Kit = preload("res://scripts/ui/kit.gd")
const Common = preload("res://scripts/ui/pages/_common.gd")
const Art = preload("res://scripts/game/art.gd")
const Lang = preload("res://scripts/core/lang.gd")
const TINT = preload("res://scripts/house/tint.gdshader")
const TINT_MUL = preload("res://scripts/house/tint_mul.gdshader")
const OUTLINE = preload("res://scripts/house/outline.gdshader")
const Prices = preload("res://scripts/house/prices.gd")
const EDGE_FILL = preload("res://scripts/house/edge_fill.gdshader")
const PANEL_Y := 1270.0
const WALL_TILE := 190.0     # on-screen size of one wallpaper repeat
const FLOOR_TILE := 230.0
const DEFAULT_MAIN := "#F06A9E"
const BALANCE_FONT_SIZE := 48
const ROOM_ROOF_Y := 198.0
const ROOM_FOOT_Y := 1275.0
const MAX_ROOM_ZOOM := 1.15
const OPEN_TOOLS_DROP := 1802.0 - 1262.0   # open air: the tools strip moves under the picture
const DEFAULT_SHELL := "house_chocolate"

var app
var house: Dictionary
var room: Dictionary
var open_rooms: Array        # rooms the player may visit (unlock_level reached)
var layout: Dictionary
var scene: Control
var layer := {}              # name -> Control, bottom to top
var drawn := {}              # slot id -> Array of nodes drawn for it
var hit := {}                # slot id -> Array of Rect2 / PackedVector2Array
var markers: Control
var tools: Control
var panel: Control
var selected := ""
var preview := {}            # {"slot", "item", "color"} shown but not bought
var balance: Label
var bar: Control             # furniture list under the house: one card per slot
var tag: Control             # name bubble over the selected piece
var said: Label                    # the message now showing
var glow: Array = []               # highlight nodes on the picked piece
var alpha_cache := {}        # texture -> Image, for pixel-exact tapping
var shell_base: TextureRect  # the house itself: room art and front wall,
var shell_front: TextureRect # swapped whole by the House Style slot
var edge_nodes: Array = []   # screen margins drawn from the base art's edges
var list_open := false       # open air: the furniture list is a drawer of its own
var list_pill: TextureButton
var panel_top := false       # open air: this drawer docks at the top (piece below)
var extras: Array = []       # open air: pieces shown only with others (mooring rope)
## Candy Beach (layout.exact): the ground and every piece are put together
## at the design's own pixels (1024 x 1536, plus the tall ground's bleed) in `design_view`, and that one
## picture is scaled onto the canvas once, as the approved picture would be.
## Laying each layer out scaled on its own softened their see-through edges.
var design_view: SubViewport
var design: Control          # room coordinates -> design pixels

func setup(owner_app, args: Dictionary) -> void:
	app = owner_app
	house = app.house_data()
	open_rooms = app.profile.house_rooms_open(house.rooms)
	room = app.profile.house_current(house.rooms)
	for r in open_rooms:
		if String(r.id) == String(args.get("room", "")):
			room = r
	app.profile.set_house_current(String(room.id))
	layout = room.layout
	_adopt_wall_art()
	_build_scene()
	var top := Kit.band(self, 0.0)
	top.position.y = Kit.header_shift(80.0)
	var back := Kit.back_button(top, Rect2(18, 14 if not _open_air() else 10, 131, 132))
	# The living room is entered from the garden (1.2.1) and goes back to it;
	# Candy Beach is a place of its own, entered from the home page.
	back.pressed.connect(func(): app.goto("home" if _open_air() else "yard"))
	if _open_air():
		# Open air (producer 2026-12-02, "严格按设计图复原"): the picture is
		# shown whole at full width, 150..1770 on the canvas; the menus keep
		# to the bands above and below it, nothing lies over a piece.
		var wallet := Kit.flow_rect(Rect2(1080 - 18 - 300, 26, 300, 86))
		Kit.art(top, "coin_pill", wallet)
		balance = Kit.caption(top, "0", Kit.pill_text_rect("coin_pill", wallet), 44, Kit.BROWN)
	else:
		var title_rect := Rect2((1080 - 590) / 2.0, 13, 590, 170)
		Kit.art(top, "popup_ribbon", title_rect)
		Kit.ribbon_title(top, "我的糖果屋", title_rect)
		# Keep the original wallet picture centred below the title.
		var pill := Rect2((1080 - 330) / 2.0, 182, 330, 94)
		Kit.art(top, "coin_pill", pill)
		balance = Kit.caption(top, "0", Kit.pill_text_rect("coin_pill", pill), BALANCE_FONT_SIZE, Kit.BROWN)
	balance.set_meta("face_src", "art:coin_pill")
	bar = Kit.band(self, 0.8)
	tools = Kit.band(self, 0.8)
	if _open_air():
		# The picked piece's name and tools sit in the band under the picture.
		tools.position.y = Kit.band_shift(1.0) + OPEN_TOOLS_DROP
		var low := Kit.band(self, 1.0)
		list_pill = Kit.pill("装修清单", "pink", Vector2(480, 100))
		list_pill.name = "ListToggle"
		list_pill.position = Vector2(300, 1806)
		list_pill.pressed.connect(func():
			app.sound.play("tap")
			_close_panel()
			list_open = not list_open
			_refresh_bar())
		low.add_child(list_pill)
	_refresh_bar()
	app.wallet_changed.connect(_refresh_header)
	_refresh_header()
	if _open_air():
		# Back to the garden (§11); the living room has no arrows.
		Kit.scene_switch(self, -1, 2, 1, 1776.0, func():
			app.profile.set_house_current(String(open_rooms[0].id))
			app.save()
			app.goto("yard"))
	if args.get("intro", false):
		_intro(args.get("gift", {}))
	elif app.profile.house_reward_ready(room):
		_room_done.call_deferred()

## Candy Beach and other open-air places: no room art around the picture.
func _open_air() -> bool:
	return bool(room.get("outdoor", false))

## First visit to a newly opened house: the room slides in and sparkles,
## then the unlock gift.
func _intro(gift: Dictionary) -> void:
	# Fades in with a small zoom about the room's middle (a sideways slide
	# showed the sky strip beside it on a real phone: the room's extended
	# background does not move with the scene).
	var full := scene.scale
	scene.pivot_offset = Vector2(540, 760)
	scene.scale = full * 0.9
	scene.modulate.a = 0.0
	var t := create_tween().set_parallel(true)
	t.tween_property(scene, "scale", full, 1.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(scene, "modulate:a", 1.0, 0.8)
	t.chain().tween_callback(func():
		_sparkles(Vector2(540, 760))
		if not gift.is_empty():
			app.popups.reward(gift))

## Wall Art became House Style (2026-11-23). A room that had wall art keeps
## its count: it gets the first style (same price as the cheapest wall art),
## owned, in the new slot. An empty slot shows the chocolate house.
func _adopt_wall_art() -> void:
	var placed: Dictionary = app.profile.data.house.placed.get(room.id, {})
	if not placed.has("wall_deco"):
		return
	if not placed.has("house"):
		placed["house"] = {"item": "house_icecream", "color": -1}
		if not app.profile.house_owns("house_icecream"):
			app.profile.data.house.owned.append("house_icecream")
	placed.erase("wall_deco")
	app.save()

# ---------------------------------------------------------------- the room

## Keep the original room and every interactive child in the same uniform
## transform. The header and the fixed-width category cards remain independent.
## Where the room art sits on screen. The room's "view" (layout.view: the
## art rectangle that must stay whole, x0 y0 x1 y1; the first house's roof
## line to its foot by default) is scaled as large as the screen width and
## the space between the header and the item bar allow, at most 15% above
## the art's own size, and centred in that space (2026-12-01: on a tall
## phone the house sat high with a strip of empty sand under it).
func _room_rect() -> Rect2:
	if _open_air():
		return Rect2(0, 0, 1080, 1920)
	var roof := Kit.header_shift(80.0) + 276.0 + 24.0
	var foot := 1384.0 + Kit.band_shift(0.8) - 24.0
	var v: Array = room.get("layout", {}).get("view", [0.0, ROOM_ROOF_Y, 1080.0, ROOM_FOOT_Y])
	var view := Rect2(float(v[0]), float(v[1]), float(v[2]) - float(v[0]), float(v[3]) - float(v[1]))
	var k := minf(MAX_ROOM_ZOOM, minf(1080.0 / view.size.x, (foot - roof) / view.size.y))
	k = maxf(0.1, k)
	var centre := Vector2(540.0, (roof + foot) / 2.0)
	return Rect2(centre - view.get_center() * k, Vector2(1080, 1920) * k)

## Extend only the existing artwork's sky, grass and outer edge pixels. A
## second full-room cover image would duplicate the roof behind the real room.
func _room_edge(base: Texture2D, source: Rect2, target: Rect2, flip_x := false, flip_y := false) -> void:
	if target.size.x <= 0.0 or target.size.y <= 0.0:
		return
	var atlas := AtlasTexture.new()
	atlas.atlas = base
	atlas.region = source
	atlas.filter_clip = true
	var picture := TextureRect.new()
	picture.texture = atlas
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_SCALE
	picture.position = target.position
	picture.size = target.size
	picture.flip_h = flip_x
	picture.flip_v = flip_y
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(picture)
	edge_nodes.append(picture)

func _extend_room_background(base: Texture2D, fitted: Rect2) -> void:
	var screen := Kit.screen_rect()
	var left := maxf(0.0, fitted.position.x - screen.position.x)
	var right := maxf(0.0, screen.end.x - fitted.end.x)
	var above := maxf(0.0, fitted.position.y - screen.position.y)
	var below := maxf(0.0, screen.end.y - fitted.end.y)
	var top_sample := minf(180.0, above / (fitted.size.x / 1080.0))
	var bottom_sample := minf(500.0, below / (fitted.size.x / 1080.0))
	_room_edge(base, Rect2(0, 0, 1080, top_sample), Rect2(fitted.position.x, screen.position.y, fitted.size.x, above), false, true)
	_room_edge(base, Rect2(0, 1920 - bottom_sample, 1080, bottom_sample), Rect2(fitted.position.x, fitted.end.y, fitted.size.x, below), false, true)
	# Repeat mirrored garden-edge samples at the room's own scale. Stretching
	# one very narrow strip across the margin would make horizontal streaks.
	var k := fitted.size.x / 1080.0
	for side in [[screen.position.x, left, true], [fitted.end.x, right, false]]:
		var used := 0.0
		var index := 0
		while used < float(side[1]) - 0.01:
			var width := minf(12.0 * k, float(side[1]) - used)
			var source_width := width / k
			var mirror := index % 2 == 0
			var source_x := (0.0 if mirror else 12.0 - source_width) if side[2] else (1080.0 - source_width if mirror else 1068.0)
			var x := float(side[0]) + float(side[1]) - used - width if side[2] else float(side[0]) + used
			_room_edge(base, Rect2(source_x, 0, source_width, 1920), Rect2(x, fitted.position.y, width, fitted.size.y), mirror)
			_room_edge(base, Rect2(source_x, 0, source_width, top_sample), Rect2(x, screen.position.y, width, above), mirror, true)
			_room_edge(base, Rect2(source_x, 1920 - bottom_sample, source_width, bottom_sample), Rect2(x, fitted.end.y, width, below), mirror, true)
			used += width
			index += 1

func _build_scene() -> void:
	var sky := ColorRect.new()
	sky.color = Color(String(room.get("sky", "#BFE6F5")))
	sky.position = Kit.screen_rect().position
	sky.size = Kit.screen_rect().size
	add_child(sky)
	var base := _house_tex("room_base")
	# An open-air place (Candy Beach) has no room art: its ground is the base.
	if base == null and room.has("default_shell"):
		base = _house_tex(String(room.default_shell) + "_base")
	var fitted := _room_rect()
	if base and not _open_air():
		_extend_room_background(base, fitted)
	scene = Control.new()
	scene.size = Vector2(1080, 1920)
	scene.position = fitted.position
	scene.scale = Vector2.ONE * (fitted.size.x / 1080.0)
	scene.mouse_filter = Control.MOUSE_FILTER_STOP
	scene.gui_input.connect(_on_scene_input)
	add_child(scene)
	var holder: Control = scene
	if not _exact().is_empty():
		var e := _exact()
		var k := float(e.scale)
		var o := Vector2(e.origin[0], e.origin[1])
		# The tall ground's bleed (rows above and below the design) is put
		# together in the same picture, so tall screens see real sky and sea.
		var canvas := _exact_canvas()
		design_view = SubViewport.new()
		design_view.size = Vector2i(canvas.size)
		design_view.transparent_bg = false
		design_view.disable_3d = true
		design_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		# Room coordinates map to design pixels through fractions (x 1024/1080):
		# no rounding of control positions here, or every layer moved ~0.25 px.
		design_view.gui_snap_controls_to_pixels = false
		design_view.snap_2d_transforms_to_pixel = false
		add_child(design_view)
		design = Control.new()
		design.size = Vector2(1080, 1920)
		design.scale = Vector2.ONE / k
		design.position = -o / k - canvas.position
		design.mouse_filter = Control.MOUSE_FILTER_IGNORE
		design_view.add_child(design)
		var shown := TextureRect.new()
		shown.name = "DesignPicture"
		shown.texture = design_view.get_texture()
		shown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		shown.position = o + canvas.position * k
		shown.size = canvas.size * k
		shown.mouse_filter = Control.MOUSE_FILTER_IGNORE
		scene.add_child(shown)
		holder = design
	if base:
		shell_base = _sprite(holder, "room_base", Vector2.ZERO)
		if shell_base == null:
			shell_base = _sprite(holder, String(room.default_shell) + "_base", Vector2.ZERO)
	else:
		Common.background(scene, "home_bg")
	for name in ["floor", "wall", "wall_gifts", "fixtures", "curtain", "items", "front", "fx"]:
		var c := Control.new()
		c.size = Vector2(1080, 1920)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		(holder if name == "items" else scene).add_child(c)
		layer[name] = c
	# Room parts cut from room_base at its own scale, placed at their corners.
	for f in layout.get("fixtures", {}):
		_sprite(layer.fixtures, f, Vector2(layout.fixtures[f][0], layout.fixtures[f][1]))
	var front: Array = layout.get("front", [0, 0])
	shell_front = _sprite(layer.front, "room_front", Vector2(front[0], front[1]))
	markers = Control.new()
	markers.size = Vector2(1080, 1920)
	markers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scene.add_child(markers)
	tools = Control.new()
	tools.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scene.add_child(tools)
	for s in room.slots:
		_draw_slot(s.id)
	# A place whose ground is fixed (Candy Beach since 2026-12-02: one set, no
	# sand to choose) has no shell spot to lay it: lay the default ground here.
	if room.has("default_shell") and room.slots.filter(func(s): return String(s.kind) == "shell").is_empty():
		_set_shell("")
	_refresh_markers()

func _slot_def(id: String) -> Dictionary:
	for s in room.slots:
		if s.id == id:
			return s
	return {}

func _item_def(slot: Dictionary, id: String) -> Dictionary:
	for it in slot.items:
		if it.id == id:
			return it
	return {}

## What a slot shows now: the preview if there is one, else the saved choice.
func _shown(slot_id: String) -> Dictionary:
	if preview.get("slot", "") == slot_id:
		return preview
	var e: Dictionary = app.profile.house_slot(room.id, slot_id)
	if e.is_empty() and not app.profile.house_stowed(room.id, slot_id):
		var free := String(_slot_def(slot_id).get("default", ""))
		if free != "":
			return {"item": free, "color": -1}
	return e

## A slot's free default piece (data/house.json "default", price 0): shown while
## the slot is empty, always owned, and one tap in the drawer brings it back.
func _is_default(slot: Dictionary, item_id: String) -> bool:
	return item_id != "" and String(slot.get("default", "")) == item_id

## House art lives in assets/house/ (the first house) or in the room's own
## sub-folder (room "art": "seaside/").
func _house_tex(name: String) -> Texture2D:
	return Art.texture("res://assets/house/%s%s.png" % [String(room.get("art", "")), name])

## Room art drawn 1:1 on the 1080-wide canvas (room_base is exported at that width).
func _sprite(parent: Control, art: String, at: Vector2) -> TextureRect:
	var t := _house_tex(art)
	if t == null:
		return null
	var r := TextureRect.new()
	r.texture = t
	r.position = at
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(r)
	return r

## Dresses the house in a House Style; an empty slot shows the plainest one
## (producer, 2026-11-23: the strawberry house is the prettiest, so it is the
## dearest buy). Every style shares the room's inside pixel for pixel, so the
## furniture, wallpaper and floor sit the same in all of them. The
## strawberry house is the original room art (room_base / room_front).
func _set_shell(item_id: String) -> void:
	if item_id == "":
		item_id = String(room.get("default_shell", DEFAULT_SHELL))
	var base := _house_tex(item_id + "_base")
	var front := _house_tex(item_id + "_front")
	if shell_base:
		shell_base.texture = base if base else _house_tex("room_base")
		var picture := Rect2(Vector2.ZERO, shell_base.texture.get_size() if shell_base.texture else Vector2(1080, 1920))
		var ground := _exact_ground(item_id)
		if ground:
			# The approved ground at its own pixels, mapped like every exact layer.
			shell_base.texture = ground
			picture = _exact_rect(_exact_canvas().position, ground.get_size())
		shell_base.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		shell_base.position = picture.position
		shell_base.size = picture.size
		# Open air: the margins beyond the picture follow the new ground too.
		if _open_air() and shell_base.texture and is_instance_valid(scene):
			if design_view:
				# Only the composited picture is shown; a screen taller still
				# (beyond the bleed, past 9:22.5) continues its edge rows.
				var shown_rect := _exact_rect(_exact_canvas().position, _exact_canvas().size)
				var px := shell_base.texture.get_width() / picture.size.x
				var top_row := (shown_rect.position.y - picture.position.y) * px
				_open_air_edges(shell_base.texture, shown_rect, top_row, top_row + shown_rect.size.y * px - 1.0)
			else:
				_open_air_edges(shell_base.texture, picture, 0.0, float(shell_base.texture.get_height() - 1))
	if shell_front:
		shell_front.texture = front if front else _house_tex("room_front")

## The approved Candy Beach layers (layout.exact, tools/art/beach_exact.py):
## each at its own pixels, top-left on the 1024 x 1536 design, all mapped
## the same way onto the canvas (x * 1080/1024, 150 + y * 1080/1024).
func _exact() -> Dictionary:
	return layout.get("exact", {})

func _exact_rect(xy: Vector2, size: Vector2) -> Rect2:
	var e := _exact()
	var k := float(e.get("scale", 1.0))
	var o: Array = e.get("origin", [0, 0])
	return Rect2(Vector2(o[0], o[1]) + xy * k, size * k)

## The composited picture in design pixels: the design (1024 x 1536 at 0,0)
## plus the tall ground's bleed, layout.exact.pad = [rows above, rows below]
## (studio baseline 60: full-screen art is drawn for 9:22.5, short screens crop).
func _exact_canvas() -> Rect2:
	var pad: Array = _exact().get("pad", [0, 0])
	return Rect2(0, -float(pad[0]), 1024, 1536 + float(pad[0]) + float(pad[1]))

func _exact_ground(item_id: String) -> Texture2D:
	var g: Dictionary = _exact().get("ground", {})
	if String(g.get("item", "")) != item_id:
		return null
	return _house_tex(String(g.art))

## Above and below the picture (the bands, tall screens): its outer rows
## mirrored back and forth, softened towards their average colour.
func _open_air_edges(tex: Texture2D, picture: Rect2, top_row: float, bottom_row: float) -> void:
	for n in edge_nodes:
		if is_instance_valid(n):
			n.queue_free()
	edge_nodes = []
	var screen := Kit.screen_rect()
	var img := tex.get_image()
	if img and img.is_compressed():
		img.decompress()
	for above in [true, false]:
		var target := Rect2(0, screen.position.y, 1080, picture.position.y - screen.position.y) if above \
			else Rect2(0, picture.end.y, 1080, screen.end.y - picture.end.y)
		if target.size.y <= 0.5:
			continue
		var edge := int(top_row) if above else int(bottom_row)
		var sum := Color(0, 0, 0)
		var count := 0
		if img:
			for y in range(edge if above else edge - 23, edge + 24 if above else edge + 1, 4):
				for x in range(0, tex.get_width(), 12):
					sum += img.get_pixel(x, y)
					count += 1
		var mat := ShaderMaterial.new()
		mat.shader = EDGE_FILL
		mat.set_shader_parameter("art", tex)
		mat.set_shader_parameter("art_size", tex.get_size())
		mat.set_shader_parameter("edge_y", top_row if above else bottom_row)
		mat.set_shader_parameter("dir", -1.0 if above else 1.0)
		mat.set_shader_parameter("depth", 56.0)
		mat.set_shader_parameter("height_px", target.size.y * tex.get_width() / 1080.0)
		mat.set_shader_parameter("above", 1.0 if above else 0.0)
		mat.set_shader_parameter("flat_color", sum / maxf(1.0, float(count)))
		# Sky above and sea below: a short mirror, then their plain colour.
		mat.set_shader_parameter("fade_to", 1.0)
		mat.set_shader_parameter("fade_len", 1.6)
		var r := ColorRect.new()
		r.material = mat
		r.position = target.position
		r.size = target.size
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(r)
		move_child(r, scene.get_index())
		edge_nodes.append(r)

## Pieces shown only together with others (the yacht's mooring rope to the
## first pier): redrawn whenever a piece changes.
func _draw_extras() -> void:
	for n in extras:
		if is_instance_valid(n):
			n.queue_free()
	extras = []
	for x in _exact().get("extras", []):
		var ok := true
		for need in x.when:
			var slot_id := String(need[0])
			ok = ok and String(_shown(slot_id).get("item", "")) == String(need[1])
		if not ok:
			continue
		var t := _house_tex(String(x.art))
		if t == null:
			continue
		var r := TextureRect.new()
		r.texture = t
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		var rect := _exact_rect(Vector2(x.xy[0], x.xy[1]), t.get_size())
		r.position = rect.position
		r.size = rect.size
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.set_meta("depth", 1.0e9)
		layer.items.add_child(r)
		extras.append(r)
	_sort_items()

func _tint(mat_shader: Shader, item: Dictionary, color: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = mat_shader
	m.set_shader_parameter("ref", Color(item.get("main", DEFAULT_MAIN)))
	m.set_shader_parameter("enabled", color >= 0)
	if color >= 0:
		m.set_shader_parameter("target", Color(house.colors[color].hex))
		m.set_shader_parameter("tone", _tone(Color(item.get("main", DEFAULT_MAIN))))
	return m

## Redraws one slot from what it shows now.
func _draw_slot(slot_id: String) -> void:
	for n in drawn.get(slot_id, []):
		if is_instance_valid(n):
			n.queue_free()
	drawn[slot_id] = []
	hit[slot_id] = []
	var e := _shown(slot_id)
	var slot := _slot_def(slot_id)
	if not _exact().is_empty():
		_draw_extras.call_deferred()
	if String(slot.kind) == "shell":
		_set_shell(String(e.get("item", "")))
		return
	if e.is_empty():
		# Gifts that sat on a piece go with it: the teddy on a sofa only tried
		# on in the drawer stood on the floor once the drawer closed. A room
		# with every piece put away still gets its free decorations.
		_draw_gifts()
		return
	var item := _item_def(slot, e.item)
	# A colour saved by an older version is no longer drawn: the piece shows as painted.
	var color := -1
	match String(slot.kind):
		"wall":
			for k in layout.walls.size():
				_pattern(slot_id, layer.wall, layout.walls[k], item, color, WALL_TILE, _art_face("art_walls", k))
		"floor":
			_pattern(slot_id, layer.floor, layout.floor, item, color, FLOOR_TILE, _art_face("art_floor", -1))
		"window":
			for side in layout.windows:
				var p: Array = layout.windows[side]
				var art := item.duplicate()
				if item.has("anchor_" + side):
					art.anchor = item["anchor_" + side]
				var n := _item_sprite(slot_id, layer.curtain, "%s_%s" % [item.id, side], art, color, Vector2(p[0], p[1]), float(item.get("width_" + side, 175)), true)
				# Art whose rod is flatter than the window is sheared up to it.
				if item.has("bend_" + side):
					_bend(n, item["bend_" + side], Vector2(p[0], p[1]))
				hit[slot_id].append(Rect2(n.position, n.size))
		_:
			var cfg: Dictionary = layout.slots[slot_id]
			# Wall pieces hang behind the furniture; furniture sorts by depth.
			var on_wall := false
			var at := _pos(cfg, item)
			var n := _item_sprite(slot_id, layer.curtain if on_wall else layer.items, item.id, item, color, at, float(item.get("width", cfg.width)), on_wall)
			# A piece whose own art sits askew carries its own bend.
			var bend = item.get("bend", cfg.get("bend"))
			if bend != null:
				_bend(n, bend, at)
			# Furniture is drawn back to front; the rug always lies under it.
			n.set_meta("depth", -1.0 if slot_id == "rug" else at.y)
			# Candy Beach: the approved picture's own order, whatever the style.
			var order: Array = _exact().get("order", [])
			if order.has(slot_id):
				n.set_meta("depth", float(order.find(slot_id)))
			hit[slot_id].append(Rect2(n.position + n.size * 0.12, n.size * 0.76))
			_draw_gifts()

## Furniture and floor gifts back to front by their floor point.
func _sort_items() -> void:
	var kids: Array = layer.items.get_children().filter(func(k): return not k.is_queued_for_deletion())
	kids.sort_custom(func(a, b): return float(a.get_meta("depth", 0.0)) < float(b.get_meta("depth", 0.0)))
	for i in kids.size():
		layer.items.move_child(kids[i], i)

## Decoration gifts (data/house.json layout.gifts): free, not bought, they
## appear as the room fills (3, 6 and 10 of 10 slots) to make it feel full.
## A gift that sits on a piece (flowers on the table, teddy on the sofa)
## follows that piece, or stands on its own spot when the piece is missing.
var gift_nodes: Array = []

func _draw_gifts(fresh := false) -> void:
	for n in gift_nodes:
		if is_instance_valid(n):
			n.queue_free()
	gift_nodes.clear()
	var have: int = app.profile.house_progress(room).x
	for g in layout.get("gifts", []):
		if have < int(g.tier):
			continue
		var t := _house_tex(g.id)
		if t == null:
			continue
		var sup = g.get("support")
		if sup is Dictionary and drawn.get(sup.slot, []).is_empty():
			# Flowers for the table and the teddy for the sofa wait for their
			# piece; on their own they looked like a stray pot on the floor.
			# Checked before the node is made so nothing is left orphaned.
			continue
		var r := TextureRect.new()
		r.texture = t
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		var w := float(g.width)
		r.size = Vector2(w, w * t.get_height() / t.get_width())
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var at := Vector2(g.pos[0], g.pos[1])
		var depth := at.y
		if sup is Dictionary:
			var host: Control = drawn[sup.slot][0]
			# Where the piece rests, even while it is still dropping in.
			var rest: Vector2 = host.get_meta("rest", host.position)
			at = rest + host.size * Vector2(sup.normalized_point[0], sup.normalized_point[1])
			depth = float(host.get_meta("depth", at.y)) + 0.5
			r.set_meta("slot", sup.slot)
		r.position = at - Vector2(g.anchor[0], g.anchor[1]) * (w / t.get_width())
		r.set_meta("depth", depth)
		if g.has("bend"):
			r.material = _tint(TINT, {}, -1)
			_bend(r, g.bend, at)
		# "behind_fixtures" hangs on the wall and tucks behind the fireplace.
		var into: Control = {"before_furniture": layer.curtain, "behind_fixtures": layer.wall_gifts}.get(g.layer, layer.items)
		into.add_child(r)
		gift_nodes.append(r)
		if fresh and have == int(g.tier):
			var to := r.position
			r.position = to - Vector2(0, 90)
			r.modulate.a = 0.0
			var tw := r.create_tween().set_parallel()
			tw.tween_property(r, "position", to, 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT).set_delay(0.6)
			tw.tween_property(r, "modulate:a", 1.0, 0.2).set_delay(0.6)
			var centre := to + r.size / 2
			get_tree().create_timer(0.9).timeout.connect(func(): _sparkles(centre))
	_sort_items()

## Where a piece stands on the floor. Each piece has its own spot (measured
## 2026-11-23 in 3D: its back against the wall, inside the room), since the
## pieces of one slot differ in depth; the slot's spot is the fallback.
func _pos(cfg: Dictionary, item: Dictionary) -> Vector2:
	var p: Array = item.get("pos", cfg.pos)
	return Vector2(p[0], p[1])

func _item_sprite(slot_id: String, parent: Control, art: String, item: Dictionary, color: int, at: Vector2, width: float, centred: bool) -> Control:
	var exact: Dictionary = _exact().get("items", {}).get(art, {})
	if not exact.is_empty():
		var et := _house_tex(String(exact.art))
		if et:
			var er := TextureRect.new()
			er.texture = et
			er.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			var rect := _exact_rect(Vector2(exact.xy[0], exact.xy[1]), et.get_size())
			er.position = rect.position
			er.size = rect.size
			er.material = _tint(TINT, item, color)
			er.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var pick := _house_tex(String(exact.get("pick", "")))
			if pick and pick.get_size() == et.get_size():
				er.set_meta("pick", pick)
			parent.add_child(er)
			drawn[slot_id].append(er)
			return er
	var t := _house_tex(art)
	var n: Control
	if t:
		var r := TextureRect.new()
		r.texture = t
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.size = Vector2(width, width * t.get_height() / t.get_width())
		r.material = _tint(TINT, item, color)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		n = r
		var a: Array = item.get("anchor", [t.get_width() / 2.0, t.get_height() * (0.5 if centred else 0.92)])
		var ax := float(a[0])
		# Art drawn facing the other wall is mirrored to face this one.
		if item.get("flip", false):
			r.flip_h = true
			ax = t.get_width() - ax
		n.position = at - Vector2(ax, a[1]) * (width / t.get_width())
	else:
		var tint: Color = Color(house.colors[color].hex) if color >= 0 else Color(item.get("main", DEFAULT_MAIN))
		n = Kit.picture("", Vector2(width, width * 0.8), String(item.name), tint.lerp(Color.WHITE, 0.35))
		n.position = at - Vector2(width / 2, width * (0.4 if centred else 0.75))
	parent.add_child(n)
	drawn[slot_id].append(n)
	return n

## Leans a piece along a wall or lays it along the floor: `axes` are where
## the picture's right and down directions go, pivoting on the floor point
## `at`. Drawn by the piece's material; tapping maps back through it.
func _bend(n: Control, axes: Array, at: Vector2) -> void:
	var x := Vector2(axes[0][0], axes[0][1])
	var y := Vector2(axes[1][0], axes[1][1])
	var p := at - n.position
	var xf := Transform2D(x, y, p - x * p.x - y * p.y)
	n.set_meta("bend", xf)
	for k in [["bend_x", xf.x], ["bend_y", xf.y], ["bend_o", xf.origin]]:
		(n.material as ShaderMaterial).set_shader_parameter(k[0], k[1])

## A wallpaper or floor pattern laid on one surface of the room, multiplied
## with the plain surface so the room's own light and shadow stay.
## The painted room's own cut for one face ("art_walls"[k] / "art_floor"):
## walls and floor meet on one shared line, with no gap between them.
func _art_face(key: String, k: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var src = layout.get(key)
	if src == null:
		return out
	var pts: Array = src[k] if k >= 0 else src
	for p in pts:
		out.append(Vector2(p[0], p[1]))
	return out

func _pattern(slot_id: String, parent: Control, face: Dictionary, item: Dictionary, color: int, tile: float, art_pts := PackedVector2Array()) -> void:
	var pts := PackedVector2Array()
	for p in face.points:
		pts.append(Vector2(p[0], p[1]))
	hit[slot_id].append(pts)
	var poly := Polygon2D.new()
	poly.polygon = pts
	var t := _house_tex(String(item.get("room_art", item.id)))
	if t and item.has("room_art"):
		# Cut along the painted room's shared wall/floor line (art_walls /
		# art_floor): the old face outlines left a 16-22 px strip of the bare
		# room between wall and floor (house-wall-fit, 2026-12-02).
		if not art_pts.is_empty():
			pts = art_pts
			poly.polygon = pts
		# 1.2.1: walls and floor are painted on the empty room itself
		# (art/room_<style>: the room's walls-and-floor box from
		# "room_art_at", at canvas scale), cut out along this face and drawn
		# as painted, light and shadow included, not tiled. A wall and a
		# floor of different styles still meet cleanly: they never overlap.
		var at := Vector2(item.room_art_at[0], item.room_art_at[1])
		var uv_room := PackedVector2Array()
		for p in pts:
			uv_room.append(p - at)
		poly.texture = t
		poly.uv = uv_room
		parent.add_child(poly)
		drawn[slot_id].append(poly)
		return
	# A room whose plain walls are coloured (the seaside house is aqua) lays
	# its own light and shadow on a neutral surface first, so a pattern keeps
	# its colours instead of being multiplied with the room's paint.
	var shade := _house_tex(String(layout.get("shade", ""))) if t and layout.has("shade") else null
	if shade:
		var under := Polygon2D.new()
		under.polygon = pts
		under.texture = shade
		under.uv = pts
		parent.add_child(under)
		drawn[slot_id].append(under)
	if t:
		var ax := Vector2(face.ax[0], face.ax[1])
		var ay := Vector2(face.ay[0], face.ay[1])
		var base := Vector2(face.base[0], face.base[1])
		# An item may set its own repeat on screen ("tile" wide, "tile_h"
		# high); a wallpaper with a wainscot sets "floor_anchor" so the
		# picture's bottom edge sits on the floor line and its top on the
		# ceiling (1.2.1 redesign: calm walls, big repeats).
		var tw: float = float(item.get("tile", tile))
		var th: float = float(item.get("tile_h", tw))
		var k := Vector2(t.get_width() / tw, t.get_height() / th)
		var flip: bool = item.get("floor_anchor", false)
		var uv := PackedVector2Array()
		var det := ax.x * ay.y - ax.y * ay.x
		for p in pts:
			var d := p - base
			var q := Vector2((d.x * ay.y - d.y * ay.x) / det, (ax.x * d.y - ax.y * d.x) / det) * k
			if flip:
				q.y = t.get_height() - q.y
			uv.append(q)
		poly.texture = t
		poly.uv = uv
		poly.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		poly.material = _tint(TINT_MUL, item, color)
		poly.material.set_shader_parameter("min_sat", 0.03)
	else:
		var c: Color = Color(house.colors[color].hex) if color >= 0 else Color(item.get("main", DEFAULT_MAIN))
		poly.color = c.lerp(Color.WHITE, 0.55)
		var m := CanvasItemMaterial.new()
		m.blend_mode = CanvasItemMaterial.BLEND_MODE_MUL
		poly.material = m
	parent.add_child(poly)
	drawn[slot_id].append(poly)

func _refresh_markers() -> void:
	for c in markers.get_children():
		c.queue_free()
	for s in room.slots:
		# A piece the player put away leaves its spot empty on purpose: no "+".
		if not _shown(s.id).is_empty() or app.profile.house_stowed(room.id, s.id):
			continue
		var at := _marker_at(s.id)
		var size := Vector2(96, 96)
		# Floor spots get a soft glow on the floor under the candy button.
		if layout.get("marker_glow", []).has(s.id) and Kit.tex("add_marker_glow"):
			var glow := Kit.picture("add_marker_glow", Vector2(145, 72))
			glow.position = at + Vector2(0, 36) - glow.size / 2
			markers.add_child(glow)
		var b := TextureButton.new()
		b.position = at - size / 2
		b.size = size
		b.pivot_offset = size / 2
		var t := Kit.tex("add_marker")
		if t:
			b.texture_normal = t
			b.ignore_texture_size = true
			b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		else:
			var p := Kit.picture("", size, "+", Color(1, 1, 1, 0.55))
			p.modulate.a = 0.9
			b.add_child(p)
		var id: String = s.id
		b.pressed.connect(func(): _open_drawer(id))
		markers.add_child(b)
		var tw := b.create_tween().set_loops()
		tw.tween_property(b, "scale", Vector2(1.08, 1.08), 0.6).set_trans(Tween.TRANS_SINE)
		tw.tween_property(b, "scale", Vector2.ONE, 0.6).set_trans(Tween.TRANS_SINE)

func _marker_at(slot_id: String) -> Vector2:
	var m: Dictionary = layout.get("markers", {})
	if m.has(slot_id):
		return Vector2(m[slot_id][0], m[slot_id][1])
	var p: Array = layout.slots[slot_id].pos
	return Vector2(p[0], p[1]) - Vector2(0, 30)

func _refresh_header() -> void:
	if not is_instance_valid(balance):
		return
	Kit.set_fit(balance, str(app.profile.data.coins), BALANCE_FONT_SIZE)

# ---------------------------------------------------------------- picking

func _on_scene_input(ev: InputEvent) -> void:
	if not (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT):
		return
	var at: Vector2 = ev.position
	if panel:
		_close_panel()
		return
	var id := _slot_at(at)
	if id == "" or id == selected:
		_select("")
	else:
		app.sound.play("tap")
		_select(id)

## The placed thing under a point, by its painted pixels (not its box):
## furniture front to back (a gift on a piece picks that piece), then the
## wall pieces and curtains, then the rug, and only then wallpaper or floor.
func _slot_at(at: Vector2) -> String:
	var kids: Array = layer.items.get_children()
	kids.reverse()
	for pass_rug in [false, true]:
		for n in kids:
			var id := _node_slot(n)
			if id == "" or (id == "rug") != pass_rug:
				continue
			if _opaque_at(n, at):
				return id
		if not pass_rug:
			var wall: Array = layer.curtain.get_children()
			wall.reverse()
			for n in wall:
				var id := _node_slot(n)
				if id != "" and _opaque_at(n, at):
					return id
	for id in ["wallpaper", "floor"]:
		for h in hit.get(id, []):
			if h is PackedVector2Array and Geometry2D.is_point_in_polygon(at, h):
				return id
	return ""

func _node_slot(n: Node) -> String:
	if n.has_meta("slot"):
		return String(n.get_meta("slot"))
	for id in drawn:
		if drawn[id].has(n):
			return id
	return ""

func _opaque_at(n: Node, at: Vector2) -> bool:
	if not (n is TextureRect) or n.texture == null or n.is_queued_for_deletion():
		return n is Control and Rect2(n.position, n.size).has_point(at)
	var r: TextureRect = n
	var p := at - r.position
	if r.has_meta("bend"):
		p = (r.get_meta("bend") as Transform2D).affine_inverse() * p
	var local := p / r.size
	if local.x < 0 or local.y < 0 or local.x >= 1 or local.y >= 1:
		return false
	# An approved beach layer is tapped on its solid-body mask: its contact
	# shading is see-through paint (alpha 0.25 inside a counter).
	var shape: Texture2D = r.get_meta("pick") if r.has_meta("pick") else r.texture
	var img: Image = alpha_cache.get(shape)
	if img == null:
		img = shape.get_image()
		if img.is_compressed():
			img.decompress()
		alpha_cache[shape] = img
	if r.flip_h:
		local.x = 1.0 - local.x
	var px := Vector2i(local * Vector2(img.get_size()))
	return img.get_pixelv(px).a > 0.3

func _select(id: String) -> void:
	selected = id
	for c in tools.get_children():
		c.queue_free()
	for n in glow:
		if is_instance_valid(n):
			n.queue_free()
	glow.clear()
	for id2 in drawn:
		for n in drawn[id2]:
			if n is CanvasItem:
				(n as CanvasItem).self_modulate = Color.WHITE
	if id != "":
		_highlight(id)
	if is_instance_valid(tag):
		tag.queue_free()
	_refresh_bar()
	if id == "":
		return
	# A fixed strip above the furniture list: what is picked, and its tools.
	# Always in the same place, never over the room or the piece itself.
	var e := _shown(id)
	var slot := _slot_def(id)
	var label := "%s · %s" % [tr(slot.name), tr(_item_def(slot, e.get("item", "")).get("name", ""))]
	# Every piece comes in its own fixed colours (three styles per spot); free
	# recolouring is gone (producer, 2026-12-01: many recoloured pieces looked bad).
	var buttons := [["tool_swap", "换", func(): _open_drawer(id)], ["tool_stow", "收", func(): _stow(id)], ["tool_back", "返", func(): _select("")]]
	# A house style is a whole painted house: it swaps, it does not recolour,
	# and the house always wears one.
	if String(slot.kind) == "shell":
		buttons = [buttons[0], buttons[2]]
	# Three buttons start at 648; a fourth takes room from the name plate.
	var x0 := 648.0 - maxf(0, buttons.size() - 3) * 136.0
	tag = Control.new()
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.position = Vector2(24, 1262)
	tag.size = Vector2(minf(600.0, x0 - 40.0), 96)
	tools.add_child(tag)
	Kit.nine(tag, "tag_plate", Rect2(Vector2.ZERO, tag.size), [42, 14, 43, 14])
	Kit.text_at(tag, label, Rect2(24, 12, tag.size.x - 48, 72), 40, Kit.BROWN)
	for i in buttons.size():
		var b := Kit.round_button(buttons[i][0], 118, buttons[i][1])
		b.name = buttons[i][0]
		b.position = Vector2(x0 + i * 136, 1250)
		b.pressed.connect(buttons[i][2])
		tools.add_child(b)
		b.scale = Vector2.ZERO
		b.create_tween().tween_property(b, "scale", Vector2.ONE, 0.2).set_delay(i * 0.05).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## The picked piece glows: a warm ring hugs its painted outline and the piece
## breathes a little brighter, for as long as it stays picked; a wallpaper or
## floor gets the ring along its edges instead. Popped once on pick.
func _highlight(id: String) -> void:
	for n in drawn.get(id, []):
		if n is TextureRect:
			var r: TextureRect = n
			var ring := TextureRect.new()
			# Outline the solid body, not the see-through shading around it.
			ring.texture = r.get_meta("pick") if r.has_meta("pick") else r.texture
			ring.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			ring.size = r.size
			# Mirrored art (the cabinets) needs a mirrored outline too.
			ring.flip_h = r.flip_h
			ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var m := ShaderMaterial.new()
			m.shader = OUTLINE
			m.set_shader_parameter("width", 11.0 * r.texture.get_width() / r.size.x)
			if r.has_meta("bend"):
				var xf: Transform2D = r.get_meta("bend")
				for k in [["bend_x", xf.x], ["bend_y", xf.y], ["bend_o", xf.origin]]:
					m.set_shader_parameter(k[0], k[1])
			ring.material = m
			r.add_child(ring)
			glow.append(ring)
			_breathe(ring, r)
			r.pivot_offset = r.size / 2
			var pop := r.create_tween()
			pop.tween_property(r, "scale", Vector2(1.06, 1.06), 0.12)
			pop.tween_property(r, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK)
		elif n is Polygon2D:
			var poly: Polygon2D = n
			var edge := Line2D.new()
			var pts := poly.polygon.duplicate()
			pts.append(pts[0])
			edge.points = pts
			edge.width = 9.0
			edge.default_color = Color(1.0, 0.86, 0.3)
			edge.joint_mode = Line2D.LINE_JOINT_ROUND
			poly.get_parent().add_child(edge)
			glow.append(edge)
			_breathe(edge, poly)

func _breathe(ring: CanvasItem, piece: CanvasItem) -> void:
	var tw := ring.create_tween().set_loops()
	tw.tween_property(ring, "modulate:a", 0.6, 0.6).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(piece, "self_modulate", Color(1.15, 1.15, 1.15), 0.6).set_trans(Tween.TRANS_SINE)
	tw.tween_property(ring, "modulate:a", 1.0, 0.6).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(piece, "self_modulate", Color.WHITE, 0.6).set_trans(Tween.TRANS_SINE)

func _bounds(id: String) -> Rect2:
	var box := Rect2()
	var first := true
	for h in hit.get(id, []):
		var r: Rect2
		if h is Rect2:
			r = h
		else:
			r = Rect2(h[0], Vector2.ZERO)
			for p in h:
				r = r.expand(p)
		box = r if first else box.merge(r)
		first = false
	return box

# ---------------------------------------------------------------- bottom panel

func _new_panel(title: String) -> Control:
	# A preview left from the previous drawer goes back first.
	_close_panel()
	panel = Control.new()
	panel.position = Vector2(0, PANEL_Y + Kit.band_shift(1.0))
	panel.size = Vector2(1080, 1920 - PANEL_Y)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)
	var deep := 1920 - PANEL_Y + Kit.extra
	if _open_air():
		# Open air: the drawer covers only the part away from the piece tried on.
		panel.position.y = (190.0 + Kit.band_shift(0.0)) if panel_top else (1920.0 - 670.0 + Kit.band_shift(1.0))
		deep = 650.0
	Kit.nine(panel, "card_wide", Rect2(14, 40, 1052, deep), [90, 90, 90, 90], Color("#FFF4DE"), 0.72)
	Kit.art(panel, "popup_ribbon", Rect2(250, -40, 580, 168))
	Kit.ribbon_title(panel, title, Rect2(250, -40, 580, 168))
	var close := Kit.art_button(panel, "button_close", Rect2(944, 34, 110, 110), "×")
	close.pressed.connect(func(): _close_panel())
	var slide := -300.0 if (_open_air() and panel_top) else 300.0
	panel.position.y += slide
	panel.create_tween().tween_property(panel, "position:y", panel.position.y - slide, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	return panel

## Closes the panel; an unbought preview goes back to what was there.
func _close_panel(restore := true) -> void:
	_shop_jump += 1
	if panel:
		panel.queue_free()
		panel = null
	if restore and not preview.is_empty():
		var id: String = preview.slot
		preview = {}
		_draw_slot(id)
		_refresh_markers()
		if selected == id:
			_select(id)

## Furniture list: ten cards (two rows of five) under the house, one per
## slot, showing what is there or "+"; a tap picks the slot exactly, so
## small or hidden pieces are as easy to reach as big ones.
func _refresh_bar() -> void:
	if bar == null:
		return
	for c in bar.get_children():
		c.queue_free()
	if _open_air():
		if is_instance_valid(list_pill):
			list_pill.visible = selected == ""
			_set_pill(list_pill, "收起清单" if list_open else "装修清单", "")
		if not list_open:
			return
		var back_card := Control.new()
		back_card.mouse_filter = Control.MOUSE_FILTER_STOP
		back_card.position = Vector2(0, 1340)
		back_card.size = Vector2(1080, 470)
		bar.add_child(back_card)
		Kit.nine(back_card, "card_wide", Rect2(14, 0, 1052, 470), [90, 90, 90, 90], Color("#FFF4DE"), 0.72)
	var cw := 192.0
	var gap := 12.0
	var x0 := (1080 - 5 * cw - 4 * gap) / 2
	for i in room.slots.size():
		var s: Dictionary = room.slots[i]
		var e: Dictionary = app.profile.house_slot(room.id, s.id)
		var card := Control.new()
		card.position = Kit.flow_rect(Rect2(x0 + (i % 5) * (cw + gap), 1384 + (i / 5) * (cw + 18), cw, cw)).position
		card.size = Vector2(cw, cw)
		bar.add_child(card)
		Kit.nine(card, "card_square", Rect2(Vector2.ZERO, card.size), [90, 90, 90, 90], Color("#FFF4DE"), 0.4)
		if s.id == selected:
			# The picked piece's card: lifted, warm-tinted, with a thick pink
			# frame and a soft gold glow that breathes with the piece.
			card.pivot_offset = card.size / 2
			card.scale = Vector2(1.06, 1.06)
			var halo := Panel.new()
			var hb := StyleBoxFlat.new()
			hb.bg_color = Color(1.0, 0.8, 0.25, 0.9)
			hb.set_corner_radius_all(40)
			hb.shadow_color = Color(1.0, 0.78, 0.2, 0.9)
			hb.shadow_size = 22
			halo.add_theme_stylebox_override("panel", hb)
			halo.position = Vector2(-6, -6)
			halo.size = card.size + Vector2(12, 12)
			halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
			card.add_child(halo)
			card.move_child(halo, 0)
			var ring := Panel.new()
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(1.0, 0.85, 0.35, 0.18)
			sb.border_color = Color("#F0508A")
			sb.set_border_width_all(10)
			sb.set_corner_radius_all(34)
			ring.add_theme_stylebox_override("panel", sb)
			ring.size = card.size
			ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
			card.add_child(ring)
			var tw := halo.create_tween().set_loops()
			tw.tween_property(halo, "modulate:a", 0.5, 0.6).set_trans(Tween.TRANS_SINE)
			tw.tween_property(halo, "modulate:a", 1.0, 0.6).set_trans(Tween.TRANS_SINE)
		if e.is_empty() and s.has("default") and not app.profile.house_stowed(room.id, s.id):
			e = {"item": String(s.default)}
		if e.is_empty():
			Kit.art(card, "add_marker", Rect2(56, 30, 80, 80), "+", Color("#F7C6D6"))
		else:
			var ic := _icon(_item_def(s, e.item))
			ic.size = Vector2(150, 108)
			ic.position = Vector2(21, 14)
			card.add_child(ic)
		Kit.text_at(card, String(s.name), Rect2(8, 126, cw - 16, 46), 34 if String(s.name).length() <= 3 or not Lang.is_zh() else 28, Kit.BROWN)
		var id: String = s.id
		var tap := Kit.hit_area(card, Rect2(Vector2.ZERO, card.size))
		tap.pressed.connect(func():
			app.sound.play("tap")
			if panel:
				_close_panel()
			if _open_air():
				list_open = false
			if app.profile.house_slot(room.id, id).is_empty():
				_open_drawer(id)
			else:
				_select(id))

func _show_preview(slot_id: String, item_id: String, color: int) -> void:
	var old: String = preview.get("slot", "")
	preview = {"slot": slot_id, "item": item_id, "color": color}
	if old != "" and old != slot_id:
		_draw_slot(old)
	_draw_slot(slot_id)
	_refresh_markers()

## Item drawer for one slot: its three styles with price or "owned".
func _open_drawer(slot_id: String) -> void:
	_select("")
	if _open_air():
		list_open = false
		_refresh_bar()
		panel_top = slot_id != "sand" and _marker_at(slot_id).y > 960.0
	var slot := _slot_def(slot_id)
	var p := _new_panel(String(slot.name))
	var current: Dictionary = app.profile.house_slot(room.id, slot_id)
	# A piece put away comes back in the colour it had.
	var color := -1
	var confirm := Kit.pill("", "pink", Vector2(620, 120))
	confirm.position = Vector2(230, 520)
	confirm.visible = false
	p.add_child(confirm)
	var cards: Array = []
	var names: Array = []
	var icons: Array = []
	const NAME_BOX := Rect2(10, 196, 296, 50)
	# Three cards fill the drawer; a slot with more shrinks them to fit.
	var n: int = slot.items.size()
	var fit := minf(1.0, 976.0 / (n * 316.0 + (n - 1) * 14.0))
	# Fewer cards than fill the row (Candy Beach: one per spot) sit centred.
	var left := 52.0 + maxf(0.0, 976.0 - (n * 316.0 + (n - 1) * 14.0)) / 2.0
	var taps: Array = []
	for i in n:
		var it: Dictionary = slot.items[i]
		var card := Control.new()
		# Arabic reads right to left: the first style on the right (qa-121);
		# a drawer with fewer styles is centred (Candy Beach).
		card.position = Kit.flow_rect(Rect2(left + i * 330 * fit, 170 + 330 * (1.0 - fit) / 2.0, 316 * fit, 330 * fit)).position
		card.size = Vector2(316, 330)
		card.scale = Vector2(fit, fit)
		p.add_child(card)
		cards.append(card)
		Kit.nine(card, "card_square", Rect2(Vector2.ZERO, card.size), [90, 90, 90, 90], Color("#FFF4DE"), 0.6)
		var icon := _icon(it)
		icon.position = Vector2(28, 14)
		card.add_child(icon)
		icons.append(icon)
		# A long name wraps onto two lines rather than going below 22 (qa-121).
		names.append(Kit.text_at(card, String(it.name), NAME_BOX, 36, Kit.BROWN))
		var owned: bool = app.profile.house_owns(it.id) or _is_default(slot, it.id)
		var in_use: bool = current.get("item", "") == it.id or (current.is_empty() and not app.profile.house_stowed(room.id, slot_id) and _is_default(slot, it.id))
		if in_use or owned:
			# Both states use the original pill artwork and its measured slices.
			var state := Kit.pill("使用中" if in_use else "已拥有", "pink" if in_use else "green", Vector2(220, 64))
			state.position = Vector2(48, 252)
			state.mouse_filter = Control.MOUSE_FILTER_IGNORE
			for child in state.get_children():
				if child is Label:
					child.add_theme_font_size_override("font_size", 36)
					child.add_theme_constant_override("outline_size", 6)
					child.position = Vector2.ZERO
					child.size = state.size
			card.add_child(state)
		elif Prices.item(it) < 0:
			# Not priced yet (producer to decide): it can be tried on only.
			var soon := Kit.pill("即将上架", "cream", Vector2(220, 64))
			soon.position = Vector2(48, 252)
			soon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			for child in soon.get_children():
				if child is Label:
					child.add_theme_font_size_override("font_size", 34)
					Kit.shrink_to_fit(child, 180)
			card.add_child(soon)
		else:
			var price_base := Kit.pill("", "cream", Vector2(220, 64))
			price_base.position = Vector2(48, 252)
			price_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
			card.add_child(price_base)
			var price_text := str(Prices.item(it))
			var price_label := Kit.text_at(card, price_text, Rect2(0, 254, 150, 58), 40, Kit.BROWN)
			var text_width: float = price_label.get_theme_font("font").get_string_size(price_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x
			# Keep the coin and three/four-digit amount together in the same pill.
			var group_left := 48.0 + (220.0 - 52.0 - 8.0 - text_width) / 2.0
			Kit.art(card, "coin_small", Rect2(group_left, 258, 52, 52))
			price_label.position.x = group_left + 52.0 + 8.0
			price_label.size.x = text_width
		var tap := Kit.hit_area(card, Rect2(Vector2.ZERO, card.size))
		taps.append(tap)
		tap.pressed.connect(func():
			app.sound.play("tap")
			for k in cards.size():
				(cards[k] as Control).modulate = Color(1.15, 1.15, 1.15) if k == i else Color(0.92, 0.92, 0.92)
			_show_preview(slot_id, it.id, color)
			_set_pill(confirm, "使用" if owned else "购买", "" if owned else str(Prices.item(it)))
			confirm.visible = not in_use and (owned or Prices.item(it) >= 0))
	# One size for the drawer's names, the longest one's (as in the garden;
	# qa-121 on 69: 24/36/36 side by side). A long name wraps onto two lines.
	var least := 999
	for l in names:
		least = mini(least, Kit.card_name_size(l, NAME_BOX, 36, NAME_BOX.end.y - (14.0 + 180.0 * 0.75 + 4.0)))
	for k in names.size():
		Kit.set_card_name(names[k], NAME_BOX, least)
		Kit.keep_picture_above(icons[k], names[k])
	confirm.pressed.connect(func(): _buy(slot_id))
	# A single piece not yet in place is shown straight away with its buy button.
	if n == 1 and String(current.get("item", "")) != String(slot.items[0].id):
		taps[0].pressed.emit()

func _set_pill(b: TextureButton, text: String, price: String) -> void:
	for c in b.get_children():
		if c is Label:
			c.text = tr(text) + ("  " + price if price != "" else "")
			c.add_theme_font_size_override("font_size", 60)
			Kit.shrink_to_fit(c, b.size.x - 80)

func _icon(it: Dictionary) -> Control:
	var t := _house_tex(it.id)
	if t == null:
		t = _house_tex(it.id + "_B")
	if t:
		var r := TextureRect.new()
		r.texture = t
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.size = Vector2(260, 180)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return r
	return Kit.picture("", Vector2(260, 180), String(it.name), Color(it.get("main", DEFAULT_MAIN)).lerp(Color.WHITE, 0.35))

## Bumped to call off a pending "too few coins" jump to the coin shop (#12).
var _shop_jump := 0

func _buy(slot_id: String) -> void:
	if preview.is_empty():
		return
	var slot := _slot_def(slot_id)
	var it := _item_def(slot, preview.item)
	# A piece put back where one was put away furnishes nothing new.
	var before: int = app.profile.house_progress(room).x
	if not app.profile.house_place(room.id, slot_id, it):
		app.sound.play("nope")
		# Say why before the coin shop opens over the room: the message
		# first, the shop a moment later (qa-121).
		if app.uses_unified_shop():
			app.toast(tr("金币不足"))
			app.prefetch_page("shop")
			# Closing the drawer in the meantime calls the jump off (#12).
			_shop_jump += 1
			var ticket := _shop_jump
			get_tree().create_timer(0.8).timeout.connect(func():
				if is_instance_valid(self) and is_inside_tree() and app.page == self and ticket == _shop_jump:
					app.open_shop("coins"))
		else:
			_say("金币不足")
		return
	if app.get("analytics"):
		app.analytics.house_placed(slot_id, String(it.id))
	preview = {}
	app.save()
	_close_panel(false)
	_draw_slot(slot_id)
	_refresh_markers()
	_drop_in(slot_id)
	_refresh_bar()
	var p: Vector2i = app.profile.house_progress(room)
	if p.x > before:
		for g in layout.get("gifts", []):
			if int(g.tier) == p.x:
				_draw_gifts(true)
				_say(tr("装修度 %d/%d,送你装修小礼物!") % [p.x, p.y])
				break
		if p.x == p.y:
			get_tree().create_timer(0.9).timeout.connect(_room_done)

## Puts the picked piece away: it lifts off and fades, the slot stays empty
## (no "+" over it), and the piece waits, owned, in the slot's drawer.
func _stow(slot_id: String) -> void:
	if not app.profile.house_stow(room.id, slot_id):
		return
	app.save()
	app.sound.play("tap")
	_select("")
	var leaving: Array = drawn.get(slot_id, [])
	drawn[slot_id] = []
	for n in leaving:
		if not is_instance_valid(n) or not n is CanvasItem:
			continue
		var tw := (n as CanvasItem).create_tween().set_parallel()
		tw.tween_property(n, "modulate:a", 0.0, 0.3)
		if n is Control:
			tw.tween_property(n, "position:y", (n as Control).position.y - 60.0, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.chain().tween_callback(n.queue_free)
	_draw_slot(slot_id)
	_draw_gifts()
	_refresh_markers()
	_refresh_bar()
	_say(tr("已收起,随时可以免费摆回来"))

## The palette colour an item's art is painted in, by hue alone (a pale
## pink wall is pink, not cream); cream is a tint, never a tone.
func _tone(c: Color) -> Color:
	var best := Color(house.colors[0].hex)
	var bd := INF
	for e in house.colors:
		if e.id == "cream":
			continue
		var h := Color(e.hex)
		var d := absf(c.h - h.h)
		d = minf(d, 1.0 - d)
		if d < bd:
			bd = d
			best = h
	return best

# ---------------------------------------------------------------- moments

## New furniture drops in with a little bounce and sparkles.
func _drop_in(slot_id: String) -> void:
	app.sound.play("unlock")
	if String(_slot_def(slot_id).kind) == "shell":
		# The whole house changes: it glows once and sparkles along the roof.
		for n in [shell_base, shell_front]:
			if n:
				n.modulate = Color(1.35, 1.35, 1.35)
				n.create_tween().tween_property(n, "modulate", Color.WHITE, 0.6)
		var spots := [Vector2(200, 330), Vector2(430, 250), Vector2(660, 280), Vector2(880, 380)]
		# Open air: the new ground sparkles on the sand, not in the sky.
		if room.get("outdoor", false):
			spots = [Vector2(260, 960), Vector2(540, 880), Vector2(820, 960), Vector2(540, 1180)]
		for at in spots:
			_sparkles(at)
		return
	for n in drawn.get(slot_id, []):
		if n is Control:
			var c: Control = n
			var to := c.position
			c.set_meta("rest", to)
			c.position = to - Vector2(0, 120)
			c.modulate.a = 0.0
			var tw := c.create_tween().set_parallel()
			tw.tween_property(c, "position", to, 0.45).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
			tw.tween_property(c, "modulate:a", 1.0, 0.15)
		elif n is Polygon2D:
			var poly: Polygon2D = n
			poly.modulate.a = 0.0
			poly.create_tween().tween_property(poly, "modulate:a", 1.0, 0.5)
	_sparkles(_bounds(slot_id).get_center())

## Short message over the garden, between the house and the furniture list
## (the app's toast would cover the list).
func _say(text: String) -> void:
	# One message at a time: a newer one replaces the one still showing.
	if is_instance_valid(said):
		said.queue_free()
	var l := Kit.label(text, 44, Kit.CREAM, Kit.OUTLINE, 10)
	said = l
	l.size = Vector2(1080, 70)
	l.position = Vector2(0, 1180 + Kit.band_shift(0.8))
	add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "position:y", l.position.y - 30, 1.6)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.5).set_delay(1.4)
	tw.tween_callback(l.queue_free)

func _sparkles(at: Vector2) -> void:
	for i in 12:
		var s := Kit.picture("fx_sparkle", Vector2(60, 60), "", Color("#FFE58A"))
		s.position = at - Vector2(30, 30)
		s.pivot_offset = Vector2(30, 30)
		layer.fx.add_child(s)
		var a := TAU * i / 12.0 + randf() * 0.3
		var tw := s.create_tween().set_parallel()
		tw.tween_property(s, "position", s.position + Vector2(cos(a), sin(a)) * randf_range(90, 170), 0.6).set_delay(0.3).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_property(s, "rotation", randf_range(-2, 2), 0.6).set_delay(0.3)
		tw.tween_property(s, "modulate:a", 0.0, 0.3).set_delay(0.6)
		tw.chain().tween_callback(s.queue_free)

## Room finished: the empty room wipes away to show the decorated one, then
## the reward (mockup H3_A).
func _room_done() -> void:
	if not app.profile.house_reward_ready(room):
		return
	_select("")
	# What wipes away is the room as it stood empty: the house art, or an
	# open-air place's ground (Candy Beach has no room_base).
	var base: Texture2D = shell_base.texture if shell_base else _house_tex("room_base")
	var clip := Control.new()
	clip.clip_contents = true
	clip.position = scene.position
	clip.scale = scene.scale
	clip.size = Vector2(1080, PANEL_Y)
	if design_view:
		# The empty design picture over the finished one, wiped away.
		var rect := _exact_rect(_exact_canvas().position, _exact_canvas().size)
		clip.position = rect.position
		clip.size = rect.size
	clip.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(clip)
	# Over the room only; the header and the list stay on top.
	move_child(clip, scene.get_index() + 1)
	if base:
		var wipe := TextureRect.new()
		wipe.texture = base
		wipe.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if design_view and shell_base:
			# The ground as shown: shell_base's place, in the clip's coordinates.
			var k := float(_exact().scale)
			wipe.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			wipe.position = shell_base.position - _exact_rect(_exact_canvas().position, Vector2.ZERO).position
			wipe.size = shell_base.size
		clip.add_child(wipe)
	else:
		var c := ColorRect.new()
		c.color = Color("#FCE4EC")
		c.size = clip.size
		clip.add_child(c)
	var tw := clip.create_tween()
	tw.tween_interval(0.5)
	tw.tween_property(clip, "size:x", 0.0, 1.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func():
		clip.queue_free()
		for i in 4:
			_sparkles(Vector2(randf_range(200, 880), randf_range(400, 1000)))
		var r: Dictionary = app.profile.claim_house_reward(room)
		app.save()
		app.popups.reward(r, Callable(), "装修完成!"))
