extends Control
## The garden outside the candy house (1.2.1, art version 11, approved by the
## producer 2026-12-02). The home page's house button opens it; the little
## house at the top leads into the living room.
##
## The garden is drawn 1:1 from the approved layers (data/yard.json, built by
## tools/art/yard_build.py): a 1080 x 1620 base, the house (z 5) and four
## areas, tea (10), garden (20), falls (30) and play (40), each one PNG at
## its original size placed at its crop corner. The garden sits at (0, 150)
## on the 1080 x 1920 canvas and is never scaled, so a native frame matches
## the reference pictures (tools/yard_shots.gd + verify_game_frames.py).
##
## The house outside follows the living room's wallpaper (no price of its
## own): none or strawberry -> strawberry cream house, vanilla -> gingerbread,
## peach -> ice-cream wafer. Each area's three looks are sold one by one like
## furniture (prices in data/house_prices.json, yard_<area>_<A/B/C>; unpriced
## = try-on only); a bought look comes back free, bare ground is always free,
## and the other areas stay as they are.

const Kit = preload("res://scripts/ui/kit.gd")
const Art = preload("res://scripts/game/art.gd")
const Lang = preload("res://scripts/core/lang.gd")
const Prices = preload("res://scripts/house/prices.gd")
const EDGE_FILL = preload("res://scripts/house/edge_fill.gdshader")
const YARD_GLOW = preload("res://scripts/house/yard_glow.gdshader")

const ORIGIN := Vector2(0, 150)          # garden top-left on the 1080 x 1920 canvas
const STYLES := ["A", "B", "C", "empty"] # every look an area can show
## The drawer shows the three looks only; bare ground is not offered
## (producer, 2026-12-02: bare ground need not be shown).
const DRAWER_STYLES := ["A", "B", "C"]
const PANEL_H := 640.0
const NAME_BOX := Rect2(16, 222, 268, 46)
const SHOP_AFTER_TOAST := 0.8            # seconds the "too few coins" note shows alone
var _shop_jump := 0                       # bumped to call off a pending coin-shop jump (#12)
## Card pictures: the look's own centrepiece drawn alone by the art session
## (assets/yard/icons/<area>_<look>.png); until one is in, this part of the
## area art (inside its border) stands in.
const ICON_CROP := {"tea": Rect2(100, 160, 360, 310), "garden": Rect2(40, 70, 490, 410),
	"falls": Rect2(20, 60, 420, 480), "play": Rect2(60, 100, 500, 380)}

var app
var yard: Dictionary
var scene: Control                       # the garden, 1080 x 1620, unscaled
var house_node: TextureRect
var enter: TextureButton                 # "decorate inside", hidden while a drawer is open
var zone_node := {}                      # zone id -> TextureRect
var overlay: Control                     # highlight on the picked area
var marks: Control                       # "+" on bare areas (like the living room)
var hud: Array = []                      # everything hidden for a clean frame
var panel: Control
var preview := {}                        # {"zone", "style"} shown, not saved
var balance: Label
var said: Label
var fx: Control
var lit := ""                            # the area glowing while its drawer is open
var lit_tween: Tween

func setup(owner_app, _args: Dictionary) -> void:
	app = owner_app
	yard = JSON.parse_string(FileAccess.get_file_as_string("res://data/yard.json"))
	_build_scene()
	var top := Kit.band(self, 0.0)
	hud.append(top)
	var back := Kit.back_button(top, Rect2(18, 10, 131, 132))
	back.pressed.connect(func(): app.goto("home"))
	var pill := Kit.flow_rect(Rect2(1080 - 18 - 300, 26, 300, 86))
	Kit.art(top, "coin_pill", pill)
	balance = Kit.caption(top, "0", Kit.pill_text_rect("coin_pill", pill), 44, Kit.BROWN)
	balance.set_meta("face_src", "art:coin_pill")
	var bottom := Kit.band(self, 1.0)
	hud.append(bottom)
	enter = Kit.pill("进屋装修", "pink", Vector2(560, 126))
	# Off the screen edge, and wholly behind an open drawer (at 1782 its
	# bottom showed under the drawer: producer 2026-12-02).
	enter.position = Vector2((1080 - 560) / 2.0, 1758)
	enter.pressed.connect(_enter_house)
	bottom.add_child(enter)
	app.wallet_changed.connect(_refresh_header)
	_refresh_header()
	# The garden is the first house's place: the home page comes back here.
	var rooms: Array = app.house_data().rooms
	if not rooms.is_empty():
		app.profile.set_house_current(String(rooms[0].id))
	# Candy Beach open: a blinking arrow on the right goes there (§11); none
	# before it opens, not even a locked one.
	for r in app.profile.house_rooms_open(rooms):
		if bool(r.get("outdoor", false)):
			var beach: Dictionary = r
			Kit.scene_switch(self, 1, 2, 0, 1890.0, func(): _go_beach(beach))
			break

## To Candy Beach. The first visit is its opening, whichever way the player
## comes (#30: an arrow tapped before the home page's "Go" popup skipped the
## unlock gift): the same one-time gift, intro and "seen" as that popup.
func _go_beach(beach: Dictionary) -> void:
	var gift: Dictionary = app.profile.open_house_room(beach)
	app.profile.set_house_current(String(beach.id))
	app.save()
	if gift.is_empty():
		app.goto("house", {"room": String(beach.id)})
	else:
		app.goto("house", {"room": String(beach.id), "intro": true, "gift": gift})

# ---------------------------------------------------------------- drawing

func _tex(name: String) -> Texture2D:
	return Art.texture("res://assets/yard/%s.png" % name)

func _build_scene() -> void:
	var base := _tex(String(yard.base))
	# Beyond the 1080 x 1620 garden (tall screens and the bands) the base's own
	# outer rows fade into their average green.
	var screen := Kit.screen_rect()
	var above := ORIGIN.y - screen.position.y
	var below := screen.end.y - (ORIGIN.y + 1620.0)
	_edge(base, Rect2(0, screen.position.y, 1080, above), true)
	_edge(base, Rect2(0, ORIGIN.y + 1620.0, 1080, below), false)
	scene = Control.new()
	scene.position = ORIGIN
	scene.size = Vector2(1080, 1620)
	scene.mouse_filter = Control.MOUSE_FILTER_STOP
	scene.gui_input.connect(_on_input)
	add_child(scene)
	_layer(base, Vector2.ZERO)
	var parts: Array = [{"z": int(yard.house.z), "id": ""}]
	for z in yard.zones:
		parts.append({"z": int(z.z), "id": String(z.id)})
	parts.sort_custom(func(a, b): return a.z < b.z)
	for p in parts:
		if p.id == "":
			house_node = _layer(_tex(_house_art()), Vector2(yard.house.at[0], yard.house.at[1]))
			_roof_hit()
		else:
			var z := _zone(p.id)
			zone_node[p.id] = _layer(_tex(_style_art(z, app.profile.yard_style(p.id))), Vector2(z.at[0], z.at[1]))
	overlay = Control.new()
	overlay.size = scene.size
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scene.add_child(overlay)
	hud.append(overlay)
	marks = Control.new()
	marks.size = scene.size
	marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scene.add_child(marks)
	hud.append(marks)
	_refresh_marks()
	fx = Control.new()
	fx.size = scene.size
	fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scene.add_child(fx)

## One approved layer at its original size, corner on its crop corner.
func _layer(t: Texture2D, at: Vector2) -> TextureRect:
	var r := TextureRect.new()
	r.texture = t
	r.position = at
	r.size = t.get_size() if t else Vector2.ZERO
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scene.add_child(r)
	return r

## The area above or below the picture: its outer rows mirrored briefly,
## fading into their average colour (scripts/house/edge_fill.gdshader).
func _edge(base: Texture2D, target: Rect2, is_above: bool) -> void:
	if base == null or target.size.y <= 0.0:
		return
	var img := base.get_image()
	var rows := Rect2i(0, 0 if is_above else 1620 - 24, 1080, 24)
	var sum := Color(0, 0, 0)
	var n := 0
	for y in range(rows.position.y, rows.end.y, 4):
		for x in range(0, 1080, 12):
			sum += img.get_pixel(x, y)
			n += 1
	var mat := ShaderMaterial.new()
	mat.shader = EDGE_FILL
	mat.set_shader_parameter("art", base)
	mat.set_shader_parameter("art_size", Vector2(1080, 1620))
	mat.set_shader_parameter("edge_y", 0.0 if is_above else 1619.0)
	mat.set_shader_parameter("dir", -1.0 if is_above else 1.0)
	mat.set_shader_parameter("height_px", target.size.y)
	mat.set_shader_parameter("above", 1.0 if is_above else 0.0)
	mat.set_shader_parameter("flat_color", sum / maxf(1.0, float(n)))
	var r := ColorRect.new()
	r.material = mat
	r.position = target.position
	r.size = target.size
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)

func _zone(id: String) -> Dictionary:
	for z in yard.zones:
		if z.id == id:
			return z
	return {}

func _style_art(z: Dictionary, style: String) -> String:
	return String(z.styles.get(style, z.styles.empty).art)

## The living room's wallpaper (placed, not put away) picks the house.
func _house_art() -> String:
	var e: Dictionary = app.profile.house_slot("living", "wallpaper")
	var by: Dictionary = yard.house.by_wallpaper
	return String(by.get(String(e.get("item", "")), by.default))

## What an area shows now: the preview if there is one, else the saved look.
func _shown(id: String) -> String:
	if preview.get("zone", "") == id:
		return String(preview.style)
	return app.profile.yard_style(id)

func _redraw(id: String) -> void:
	(zone_node[id] as TextureRect).texture = _tex(_style_art(_zone(id), _shown(id)))
	_refresh_marks()

## A bare area shows the living room's breathing "+" at its middle, so a
## new garden says where to tap; it opens that area's drawer.
func _refresh_marks() -> void:
	if marks == null:
		return
	for c in marks.get_children():
		c.queue_free()
	for z in yard.zones:
		if _shown(String(z.id)) != "empty":
			continue
		var at := _middle(z)
		var size := Vector2(96, 96)
		if Kit.tex("add_marker_glow"):
			var glow := Kit.picture("add_marker_glow", Vector2(145, 72))
			glow.position = at + Vector2(0, 36) - glow.size / 2
			glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
			marks.add_child(glow)
		var b := TextureButton.new()
		b.position = at - size / 2
		b.size = size
		b.pivot_offset = size / 2
		var t := Kit.tex("add_marker")
		if t:
			b.texture_normal = t
			b.ignore_texture_size = true
			b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		var id := String(z.id)
		b.pressed.connect(func():
			app.sound.play("tap")
			open_zone(id))
		marks.add_child(b)
		var tw := b.create_tween().set_loops()
		tw.tween_property(b, "scale", Vector2(1.08, 1.08), 0.6).set_trans(Tween.TRANS_SINE)
		tw.tween_property(b, "scale", Vector2.ONE, 0.6).set_trans(Tween.TRANS_SINE)

## The middle of an area's tap outline (area-weighted centroid).
func _middle(z: Dictionary) -> Vector2:
	var pts: Array = z.mask
	var a := 0.0
	var c := Vector2.ZERO
	for i in pts.size():
		var p := Vector2(pts[i][0], pts[i][1])
		var q := Vector2(pts[(i + 1) % pts.size()][0], pts[(i + 1) % pts.size()][1])
		var cr := p.x * q.y - q.x * p.y
		a += cr
		c += (p + q) * cr
	if absf(a) < 1.0:
		return Vector2(z.at[0] + z.size[0] / 2.0, z.at[1] + z.size[1] / 2.0)
	return c / (3.0 * a)

func _refresh_header() -> void:
	if balance:
		balance.text = str(app.profile.data.coins)

## Hides (or shows again) the menus, the highlight and any open drawer, for a
## clean frame of the garden alone.
func set_hud_visible(on: bool) -> void:
	for n in hud:
		if is_instance_valid(n):
			n.visible = on
	if is_instance_valid(panel):
		panel.visible = on
	if is_instance_valid(said):
		said.visible = on

# ---------------------------------------------------------------- tapping

func _on_input(ev: InputEvent) -> void:
	var tap: bool = (ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and not ev.pressed) \
		or (ev is InputEventScreenTouch and not ev.pressed)
	if not tap:
		return
	var at: Vector2 = ev.position
	if _on_house(at):
		_enter_house()
		return
	var id := zone_at(at)
	if id != "":
		app.sound.play("tap")
		open_zone(id)
	elif panel:
		_close_panel()

## A house taller than the garden's top edge pokes its roof above y = 0,
## where the scene gets no input: a strip over that part forwards taps to the
## same handler (painted pixels only). The menus are added later, so they
## still win where they overlap.
func _roof_hit() -> void:
	if float(yard.house.at[1]) >= 0.0:
		return
	var roof := Control.new()
	roof.name = "RoofHit"
	roof.position = house_node.position
	roof.size = Vector2(house_node.size.x, -house_node.position.y)
	roof.mouse_filter = Control.MOUSE_FILTER_STOP
	roof.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton or ev is InputEventScreenTouch:
			var moved: InputEvent = ev.duplicate()
			moved.position = ev.position + roof.position
			_on_input(moved))
	scene.add_child(roof)

## The house is hit on its painted pixels only (its box overlaps the paths).
func _on_house(at: Vector2) -> bool:
	var r := Rect2(house_node.position, house_node.size)
	if not r.has_point(at):
		return false
	var img := house_node.texture.get_image()
	if img == null:
		return true
	var p := Vector2i(at - r.position)
	return img.get_pixelv(p).a > 0.5

## The area under a garden point by its outline (topmost first), or "".
func zone_at(at: Vector2) -> String:
	var order: Array = yard.zones.duplicate()
	order.sort_custom(func(a, b): return int(a.z) > int(b.z))
	for z in order:
		var poly := PackedVector2Array()
		for p in z.mask:
			poly.append(Vector2(p[0], p[1]))
		if Geometry2D.is_point_in_polygon(at, poly):
			return String(z.id)
	return ""

func _enter_house() -> void:
	app.sound.play("tap")
	app.goto("house")

# ---------------------------------------------------------------- the drawer

## The picked area glows (its own picture brightens and softens back),
## so the highlight follows the art exactly; the old traced outline came
## out uneven (producer, 2026-12-02).
func _highlight(id: String) -> void:
	if lit_tween:
		lit_tween.kill()
		lit_tween = null
	if lit != "" and zone_node.has(lit):
		var was: CanvasItem = zone_node[lit]
		if was.material:
			(was.material as ShaderMaterial).set_shader_parameter("glow", 0.0)
	lit = id
	if id == "" or not zone_node.has(id):
		return
	# Only inside the area's outline, with a soft edge: brightening the whole
	# picture showed its rectangle-ish edge as a faint dark line over the
	# walls and paths (producer 2026-12-02). Masks: tools/make_yard_glow.py.
	var node: CanvasItem = zone_node[id]
	if node.material == null:
		var m := ShaderMaterial.new()
		m.shader = YARD_GLOW
		m.set_shader_parameter("glow_mask", _tex("glow_" + id))
		node.material = m
	var mat := node.material as ShaderMaterial
	lit_tween = node.create_tween().set_loops()
	lit_tween.tween_method(func(v: float): mat.set_shader_parameter("glow", v), 0.0, 1.0, 0.55).set_trans(Tween.TRANS_SINE)
	lit_tween.tween_method(func(v: float): mat.set_shader_parameter("glow", v), 1.0, 0.0, 0.55).set_trans(Tween.TRANS_SINE)

func _card_picture(z: Dictionary, st: String) -> Texture2D:
	var own := "res://assets/yard/icons/%s_%s.png" % [z.id, st]
	if ResourceLoader.exists(own):
		return load(own)
	var a := AtlasTexture.new()
	a.atlas = _tex(_style_art(z, st))
	a.region = ICON_CROP.get(String(z.id), Rect2(Vector2.ZERO, a.atlas.get_size()))
	return a

## The drawer for one area: its three looks and bare ground. It opens on the
## side away from the area so the try-on stays in sight.
func open_zone(id: String) -> void:
	_close_panel()
	var z := _zone(id)
	_highlight(id)
	var centre_y: float = ORIGIN.y + z.at[1] + z.size[1] / 2.0
	var at_top := centre_y > 960.0
	panel = Control.new()
	# The drawer's face is a little see-through: the button behind it showed.
	if enter:
		enter.visible = false
	panel.size = Vector2(1080, PANEL_H)
	panel.position = Vector2(0, (160.0 + Kit.band_shift(0.0)) if at_top else (1920.0 - PANEL_H - 20.0 + Kit.band_shift(1.0)))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)
	Kit.nine(panel, "card_wide", Rect2(14, 40, 1052, PANEL_H - 40), [90, 90, 90, 90], Color("#FFF4DE"), 0.72)
	Kit.art(panel, "popup_ribbon", Rect2(250, -30, 580, 150))
	Kit.ribbon_title(panel, String(z.name), Rect2(250, -30, 580, 150))
	var close := Kit.art_button(panel, "button_close", Rect2(944, 40, 100, 100), "×")
	# Cards start below the close button so none runs under it.
	close.pressed.connect(func(): _close_panel())
	var current: String = app.profile.yard_style(id)
	var confirm := Kit.pill("", "pink", Vector2(600, 112))
	confirm.position = Vector2(240, PANEL_H - 132)
	confirm.visible = false
	panel.add_child(confirm)
	var note := Kit.text_at(panel, "", Rect2(60, PANEL_H - 124, 960, 90), 38, Kit.BROWN)
	note.visible = false
	var cards: Array = []
	var names: Array = []
	var pics: Array = []
	for i in DRAWER_STYLES.size():
		var st: String = DRAWER_STYLES[i]
		var card := Control.new()
		# Arabic reads right to left: the first look on the right (qa-121).
		card.position = Kit.flow_rect(Rect2(60 + i * 330, 158, 300, 340)).position
		card.size = Vector2(300, 340)
		panel.add_child(card)
		cards.append(card)
		Kit.nine(card, "card_square", Rect2(Vector2.ZERO, card.size), [90, 90, 90, 90], Color("#FFF4DE"), 0.5)
		var pic := TextureRect.new()
		pic.texture = _card_picture(z, st)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.position = Vector2(24, 22)
		pic.size = Vector2(252, 194)
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(pic)
		pics.append(pic)
		var name_label := Kit.text_at(card, String(z.styles[st].name), NAME_BOX, 32, Kit.BROWN)
		names.append(name_label)
		var owned: bool = app.profile.yard_owns(id, st)
		var price := _price(id, st)
		var state := ""
		if st == current:
			state = "使用中"
		elif st == "empty":
			state = "免费"
		elif owned:
			state = "已拥有"
		elif price < 0:
			state = "即将上架"
		if state != "":
			var tag := Kit.text_at(card, state, Rect2(16, 272, 268, 40), 28, Color("#E2457F") if st == current else Kit.BROWN)
			Kit.shrink_to_fit(tag, 268)
		else:
			# Coin and price together, centred under the name.
			var txt := str(price)
			# Kept inside the card's inner face (it ran over the frame at 260 high).
			var pl := Kit.text_at(card, txt, Rect2(0, 272, 150, 40), 32, Kit.BROWN)
			var tw: float = pl.get_theme_font("font").get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 32).x
			var left := (300.0 - 38.0 - 8.0 - tw) / 2.0
			Kit.art(card, "coin_small", Rect2(left, 273, 38, 38))
			pl.position.x = left + 46.0
			pl.size.x = tw
		var tap := Kit.hit_area(card, Rect2(Vector2.ZERO, card.size))
		tap.pressed.connect(func():
			app.sound.play("tap")
			for k in cards.size():
				(cards[k] as Control).modulate = Color(1.15, 1.15, 1.15) if k == i else Color(0.92, 0.92, 0.92)
			show_preview(id, st)
			note.visible = false
			confirm.disabled = false
			if st == current:
				confirm.visible = false
			elif owned:
				_pill_text(confirm, tr("使用"))
				confirm.visible = true
			elif price >= 0:
				_pill_text(confirm, tr("购买") + "  " + str(price))
				confirm.visible = true
			else:
				# Not priced: try-on only.
				confirm.visible = false)
	# The three names at one size: the longest one's (no card's name smaller
	# than its neighbours').
	# A long name wraps onto two lines rather than going below 22 (qa-121).
	var least := 999
	for l in names:
		least = mini(least, Kit.card_name_size(l, NAME_BOX, 32, NAME_BOX.end.y - (22.0 + 194.0 * 0.75 + 4.0)))
	for k in names.size():
		Kit.set_card_name(names[k], NAME_BOX, least)
		Kit.keep_picture_above(pics[k], names[k])
	confirm.pressed.connect(func():
		# One purchase per tap: the button is off until this one is done.
		confirm.disabled = true
		apply(id, String(preview.get("style", current))))

## One look's price (data/house_prices.json), or Prices.NOT_FOR_SALE.
func _price(id: String, style: String) -> int:
	return 0 if style == "empty" else Prices.of("yard_%s_%s" % [id, style])

func _pill_text(b: TextureButton, text: String) -> void:
	for c in b.get_children():
		if c is Label:
			c.text = text
			c.add_theme_font_size_override("font_size", 52)
			Kit.shrink_to_fit(c, b.size.x - 80)

func show_preview(id: String, style: String) -> void:
	var old: String = preview.get("zone", "")
	preview = {"zone": id, "style": style}
	if old != "" and old != id:
		_redraw(old)
	_redraw(id)

func _close_panel(restore := true) -> void:
	_shop_jump += 1
	if panel:
		panel.queue_free()
		panel = null
	if enter:
		enter.visible = true
	_highlight("")
	if restore and not preview.is_empty():
		var id: String = preview.zone
		preview = {}
		_redraw(id)

## Shows `style` in an area, buying that look first if needed (one charge,
## saved together with the look). Returns whether it took.
func apply(id: String, style: String) -> bool:
	var bought := false
	if not app.profile.yard_owns(id, style):
		if not app.profile.yard_buy(id, style, _price(id, style)):
			app.sound.play("nope")
			if _price(id, style) >= 0:
				# Say why before the coin shop opens over the garden: the
				# message first, the shop a moment later (qa-121).
				if not app.uses_unified_shop():
					_say(tr("金币不足"))
			if panel:
				open_zone(id)
			if _price(id, style) >= 0 and app.uses_unified_shop():
				app.toast(tr("金币不足"))
				app.prefetch_page("shop")
				# Closing the panel in the meantime calls the jump off (#12);
				# taken after open_zone, which rebuilds the panel.
				_shop_jump += 1
				var ticket := _shop_jump
				get_tree().create_timer(SHOP_AFTER_TOAST).timeout.connect(func():
					if is_instance_valid(self) and is_inside_tree() and app.page == self and ticket == _shop_jump:
						app.open_shop("coins"))
			return false
		bought = true
	app.profile.yard_set(id, style)
	if app.get("analytics"):
		app.analytics.house_placed("yard_" + id, style)
	preview = {}
	app.save()
	_close_panel(false)
	_redraw(id)
	_refresh_header()
	_celebrate(id, bought)
	return true

func _celebrate(id: String, bought: bool) -> void:
	app.sound.play("unlock")
	var n: TextureRect = zone_node[id]
	n.modulate = Color(1.3, 1.3, 1.3)
	n.create_tween().tween_property(n, "modulate", Color.WHITE, 0.5)
	var z := _zone(id)
	var centre := Vector2(z.at[0] + z.size[0] / 2.0, z.at[1] + z.size[1] / 2.0)
	for i in 12:
		var s := Kit.picture("fx_sparkle", Vector2(60, 60), "", Color("#FFE58A"))
		s.position = centre - Vector2(30, 30)
		s.pivot_offset = Vector2(30, 30)
		fx.add_child(s)
		var a := TAU * i / 12.0 + randf() * 0.3
		var tw := s.create_tween().set_parallel()
		tw.tween_property(s, "position", s.position + Vector2(cos(a), sin(a)) * randf_range(90, 170), 0.6).set_delay(0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_property(s, "modulate:a", 0.0, 0.3).set_delay(0.5)
		tw.chain().tween_callback(s.queue_free)
	if bought:
		_say(tr("买好了，以后随时免费换回"))

func _say(text: String) -> void:
	if is_instance_valid(said):
		said.queue_free()
	var l := Kit.label(text, 44, Kit.CREAM, Kit.OUTLINE, 10)
	said = l
	l.size = Vector2(1080, 70)
	l.position = Vector2(0, 1680 + Kit.band_shift(1.0))
	add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "position:y", l.position.y - 30, 1.6)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.5).set_delay(1.4)
	tw.tween_callback(l.queue_free)
