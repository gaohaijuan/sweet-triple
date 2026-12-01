extends Control
## One dessert tile. Draws sliced art when present, a placeholder otherwise.

const Art = preload("res://scripts/game/art.gd")

var tile_id := -1
var type := 0:
	set(value):
		type = value
		queue_redraw()
## Overlay for covered tiles; replaced by the colour measured from the mockup.
static var cover_tint := Color(0.18, 0.12, 0.2, 0.5)
## Where the visible biscuit sits inside tile_base.png (texture pixels): the face
## alone, and the face plus its thickness edge. The face is scaled to fill
## `face_fill` of the cell so tiles look the same size in the board and the tray.
static var face_box := Rect2(17, 18, 349, 336)
static var visible_box := Rect2(17, 18, 349, 370)
static var face_fill := 0.97
## Multiply colour for covered tiles when real art is used (measured from the mockup).
static var cover_multiply := Color(0.62, 0.55, 0.55)
var dim := 0.0:
	set(value):
		dim = value
		queue_redraw()
## Mystery or buried box tile: the dessert is drawn face-down until revealed.
var face_down := false:
	set(value):
		face_down = value
		queue_redraw()
## Key badge id (-1 none), lock id (-1 none) and candle steps (-1 none).
var key_id := -1:
	set(value):
		key_id = value
		queue_redraw()
var lock_id := -1:
	set(value):
		lock_id = value
		queue_redraw()
var fuse := -1:
	set(value):
		fuse = value
		queue_redraw()
## On the board the candle's step badge is drawn by the board's badge layer
## (game_view.gd), above every tile, so a tile lying over a candle never hides
## its count (1.1.9). Off the board the tile draws it itself.
var badge_outside := false:
	set(value):
		badge_outside = value
		queue_redraw()
const KEY_COLORS := [Color("#F2B233"), Color("#7CC8B4"), Color("#B58BE0")]
## Buried box tile: only the plain biscuit shows, no dessert and no cover.
var blank := false:
	set(value):
		blank = value
		queue_redraw()
## Remaining ice; 0 means not frozen.
var ice := 0:
	set(value):
		ice = value
		queue_redraw()
## Glass dome: the dessert painted on it (-1 none).
var cloche := -1:
	set(value):
		cloche = value
		queue_redraw()
## Shut gift box drawn over the top tile of a gift.
var gift_closed := false:
	set(value):
		gift_closed = value
		queue_redraw()
## Ribbon to the twin drawn before this tile: the offset from this tile to
## it (zero = none). Drawn by the later tile so it lies over both.
var ribbon_to := Vector2.ZERO:
	set(value):
		ribbon_to = value
		queue_redraw()
## A ribbon-only view: draws just the twins' frame and bow, sitting on
## `follow` (the later twin) but ordered above the rest of its layer so the
## next row of tiles does not hide the frame's lower edge.
var follow: Control = null

func _process(_delta: float) -> void:
	if follow == null:
		return
	if not is_instance_valid(follow):
		queue_free()
		return
	position = follow.position
	modulate = follow.modulate
	visible = follow.visible

func _init(id: int, kind: int, side: float) -> void:
	tile_id = id
	type = kind
	size = Vector2(side, side)
	pivot_offset = size / 2
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_side(side: float) -> void:
	size = Vector2(side, side)
	pivot_offset = size / 2
	queue_redraw()

func _draw() -> void:
	if follow != null:
		if ribbon_to != Vector2.ZERO:
			_draw_ribbon(Color.WHITE)
		return
	var s := size.x
	var base := Art.ui("tile_base")
	var icon := Art.dessert_icon(type)
	var shade := Color.WHITE.lerp(cover_multiply, dim) if base else Color.WHITE
	var icon_rect := Rect2(size * 0.12, size * 0.76)
	if base:
		var k := (s * face_fill) / face_box.size.x
		var origin := (Vector2(s, s) - visible_box.size * k) / 2 - visible_box.position * k
		draw_texture_rect(base, Rect2(origin, Vector2(base.get_width(), base.get_height()) * k), false, shade)
		var face := Rect2(origin + face_box.position * k, face_box.size * k)
		icon_rect = face.grow(-face.size.x * 0.1)
	else:
		var face := StyleBoxFlat.new()
		face.bg_color = Color("#FFF6E6")
		face.border_color = Color("#E9B98F")
		face.set_border_width_all(int(s * 0.035))
		face.set_corner_radius_all(int(s * 0.2))
		face.shadow_color = Color(0.55, 0.35, 0.25, 0.35)
		face.shadow_size = int(s * 0.05)
		face.shadow_offset = Vector2(0, s * 0.06)
		draw_style_box(face, Rect2(Vector2.ZERO, size))
	if cloche >= 0 and not gift_closed:
		_draw_cloche_back(shade)
		icon_rect = _cloche_inner()
	if gift_closed:
		_draw_gift(shade)
	elif blank:
		pass
	elif face_down:
		_draw_mystery(icon_rect, shade)
	elif icon:
		draw_texture_rect(icon, icon_rect, false, shade)
	else:
		var d: Dictionary = Art.DESSERTS[type]
		draw_circle(Vector2(s / 2, s * 0.42), s * 0.24, d.color)
		draw_circle(Vector2(s * 0.43, s * 0.35), s * 0.07, Color(1, 1, 1, 0.55))
		var label: String = d.name.substr(0, 2)
		var fs := int(s * 0.17)
		var w := Art.font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(Art.font, Vector2((s - w) / 2, s * 0.86), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("#7A4A32"))
	if ice > 0:
		_draw_ice(icon_rect.grow(icon_rect.size.x * 0.12))
	if lock_id >= 0:
		_draw_lock(icon_rect, shade)
	if key_id >= 0 and not face_down:
		_draw_key(icon_rect, shade)
	if fuse >= 0 and not face_down:
		_draw_candle(icon_rect, shade)
	if cloche >= 0 and not gift_closed:
		_draw_cloche(shade)
	if ribbon_to != Vector2.ZERO:
		_draw_ribbon(shade)
	if dim > 0.0 and not base:
		var overlay := StyleBoxFlat.new()
		overlay.bg_color = Color(cover_tint, cover_tint.a * dim)
		overlay.set_corner_radius_all(int(s * 0.2))
		draw_style_box(overlay, Rect2(Vector2.ZERO, size))

## Cover art boxes (texture pixels) for drawing overlays over the tile face.
static var mystery_visible := Rect2(9, 9, 378, 382)
static var ice_visible := Rect2(10, 9, 388, 382)
# The whole dome (knob to base, no badge) in cloche_glass/back/front pixels.
const CLOCHE_BOX := Rect2(59, 45, 389, 500)

## The dome stands on its own tile's face, badge included, so it never
## covers the tiles beside or behind it.
func _cloche_box() -> Rect2:
	var face := _face_rect()
	var h := face.size.y * 0.76
	var w := h * CLOCHE_BOX.size.x / CLOCHE_BOX.size.y
	return Rect2(face.position.x + (face.size.x - w) / 2, face.end.y - face.size.y * 0.02 - h, w, h)

## The dessert under the dome: a square inside the glass, on the plate.
func _cloche_inner() -> Rect2:
	var box := _cloche_box()
	var k := box.size / CLOCHE_BOX.size
	var inner := Rect2(box.position + (Vector2(89, 195) - CLOCHE_BOX.position) * k, Vector2(335, 291) * k)
	var side := minf(inner.size.x, inner.size.y) * 0.92
	return Rect2(inner.get_center() - Vector2(side, side) / 2, Vector2(side, side))

func _face_rect() -> Rect2:
	var s := size.x
	var k := (s * face_fill) / face_box.size.x
	var origin := (Vector2(s, s) - visible_box.size * k) / 2 - visible_box.position * k
	return Rect2(origin + face_box.position * k, face_box.size * k)

## The whole biscuit (face and its lower edge) in this tile's own space.
func _base_rect() -> Rect2:
	var s := size.x
	var k := (s * face_fill) / face_box.size.x
	var origin := (Vector2(s, s) - visible_box.size * k) / 2 - visible_box.position * k
	return Rect2(origin + visible_box.position * k, visible_box.size * k)

## Draws `tex` so its visible box lands exactly on `target`.
func _draw_onto(tex: Texture2D, vis: Rect2, target: Rect2, modulate_color := Color.WHITE) -> void:
	var k := target.size / vis.size
	var full := Rect2(target.position - vis.position * k, Vector2(tex.get_width(), tex.get_height()) * k)
	draw_texture_rect(tex, full, false, modulate_color)

func _draw_mystery(rect: Rect2, shade: Color) -> void:
	var cover := Art.ui("mystery_cover")
	if cover:
		_draw_onto(cover, mystery_visible, _face_rect().grow(-size.x * 0.01), shade)
		return
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#F7A8C4") * shade
	sb.border_color = Color("#E06A97") * shade
	sb.set_border_width_all(int(rect.size.x * 0.05))
	sb.set_corner_radius_all(int(rect.size.x * 0.22))
	draw_style_box(sb, rect)
	var fs := int(rect.size.y * 0.7)
	var w := Art.font.get_string_size("?", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(Art.font, Vector2(rect.get_center().x - w / 2, rect.position.y + rect.size.y * 0.78), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE * shade)

func _draw_ice(rect: Rect2) -> void:
	var overlay := Art.ui("ice_overlay")
	if overlay:
		# The ice art is lighter than the approved mockup (centre alpha ~0.26);
		# drawing it twice gives ~0.45, matching the mockup without repainting.
		_draw_onto(overlay, ice_visible, _face_rect())
		_draw_onto(overlay, ice_visible, _face_rect())
	else:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.72, 0.9, 1.0, 0.55)
		sb.border_color = Color(0.92, 0.98, 1.0, 0.95)
		sb.set_border_width_all(int(rect.size.x * 0.05))
		sb.set_corner_radius_all(int(rect.size.x * 0.2))
		draw_style_box(sb, rect)
	var face := _face_rect()
	var r := face.size.x * 0.17
	var c := face.position + Vector2(face.size.x - r * 0.55, r * 0.55)
	var badge := Art.ui("ice_badge")
	if badge:
		draw_texture_rect(badge, Rect2(c - Vector2(r, r), Vector2(r, r) * 2), false)
	else:
		draw_circle(c, r, Color.WHITE)
		draw_circle(c, r, Color("#4FA3E0"), false, r * 0.18)
	var label := str(ice)
	var fs := int(r * 1.45)
	var w := Art.font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(Art.font, Vector2(c.x - w / 2, c.y + fs * 0.36), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("#1E5FB4"))

## Places `tex` so that its pixel `anchor` lands at `uv` on the tile face and
## its `measure` (pixels) spans `ratio` of the face `axis` (0 = width, 1 = height).
func _draw_on_face(tex: Texture2D, anchor: Vector2, uv: Vector2, measure: float, ratio: float, axis: int, tint := Color.WHITE) -> void:
	var face := _face_rect()
	var k := ratio * (face.size.x if axis == 0 else face.size.y) / measure
	var at := face.position + uv * face.size - anchor * k
	draw_texture_rect(tex, Rect2(at, Vector2(tex.get_width(), tex.get_height()) * k), false, tint)

func _badge_number(center: Vector2, radius: float, text: String, fill: Color, outline: Color, ci: CanvasItem = null) -> void:
	if ci == null:
		ci = self
	var fs := int(radius * 1.25)
	var w := Art.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var pos := Vector2(center.x - w / 2, center.y + fs * 0.36)
	ci.draw_string_outline(Art.font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, maxi(2, int(fs * 0.12)), outline)
	ci.draw_string(Art.font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, fill)

func _badge_circle(c: Vector2, r: float, fill: Color, ring: Color) -> void:
	draw_circle(c + Vector2(0, r * 0.12), r, Color(0, 0, 0, 0.18))
	draw_circle(c, r, fill)
	draw_circle(c, r, ring, false, r * 0.16)

func _draw_lock(rect: Rect2, shade: Color) -> void:
	var tex := Art.ui("lock_mint" if lock_id % 2 == 1 else "lock_gold")
	if tex:
		# Measured on approved mockup B: lock body centre at (0.51, 0.81) of the
		# face, visible width 0.61 of the face width.
		var tint := shade if lock_id < 2 else shade * Color(0.85, 0.8, 1.0)
		_draw_on_face(tex, Vector2(144.5, 208.0), Vector2(0.51, 0.75), tex.get_width() - 12.0, 0.61, 0, tint)
		return
	var col: Color = KEY_COLORS[lock_id % KEY_COLORS.size()]
	draw_rect(rect.grow(rect.size.x * 0.1), Color(1.0, 0.85, 0.4, 0.18 * shade.r))
	var w := rect.size.x * 0.56
	var body := Rect2(rect.get_center() - Vector2(w / 2, w * 0.15), Vector2(w, w * 0.78))
	draw_arc(Vector2(body.get_center().x, body.position.y), w * 0.3, PI, TAU, 16, Color("#8A6A3A") * shade, w * 0.12)
	var sb := StyleBoxFlat.new()
	sb.bg_color = col * shade
	sb.border_color = Color("#8A5A20") * shade
	sb.set_border_width_all(int(w * 0.07))
	sb.set_corner_radius_all(int(w * 0.18))
	draw_style_box(sb, body)
	draw_circle(body.get_center() - Vector2(0, w * 0.06), w * 0.09, Color("#5A3A18") * shade)
	draw_rect(Rect2(body.get_center() + Vector2(-w * 0.03, -w * 0.02), Vector2(w * 0.06, w * 0.18)), Color("#5A3A18") * shade)

func _draw_key(rect: Rect2, shade: Color) -> void:
	var tex := Art.ui("key_badge_mint" if key_id % 2 == 1 else "key_badge_gold")
	if tex:
		# Mockup B: badge centre at (0.26, 0.17) of the face, diameter 0.52 of its width.
		var tint := shade if key_id < 2 else shade * Color(0.85, 0.8, 1.0)
		_draw_on_face(tex, Vector2(78.4, 80.0), Vector2(0.2, 0.17), 146.8, 0.46, 0, tint)
		return
	var r := rect.size.x * 0.2
	var c := rect.position + Vector2(r * 0.7, r * 0.7)
	var col: Color = KEY_COLORS[key_id % KEY_COLORS.size()]
	_badge_circle(c, r, Color.WHITE * shade, col * shade)
	draw_circle(c + Vector2(-r * 0.25, 0), r * 0.28, col * shade, false, r * 0.14)
	draw_line(c + Vector2(0, 0), c + Vector2(r * 0.55, 0), col * shade, r * 0.16)
	draw_line(c + Vector2(r * 0.4, 0), c + Vector2(r * 0.4, r * 0.25), col * shade, r * 0.14)

func _draw_candle(rect: Rect2, shade: Color) -> void:
	var danger := fuse <= 3
	var candle := Art.ui("candle")
	if candle:
		# Mockup B: candle base at (0.79, 0.43) of the face, 0.63 of its height;
		# step badge centre at (0.80, 0.56), diameter 0.41 of the face width.
		_draw_on_face(candle, Vector2(69.3, 291.6), Vector2(0.80, 0.42), 286.0, 0.63, 1, shade)
		if not badge_outside:
			draw_step_badge(self, shade)
		return
	var r := rect.size.x * 0.22
	var c := rect.position + Vector2(rect.size.x - r * 0.6, r * 0.6)
	if false:
		pass
	else:
		_badge_circle(c, r, Color("#FFF4E0") * shade, (Color("#E5484D") if danger else Color("#F2A33A")) * shade)
		var flame := c + Vector2(0, -r * 1.05)
		draw_circle(flame, r * 0.26, Color("#FFB020"))
		draw_circle(flame + Vector2(0, r * 0.06), r * 0.13, Color("#FFF1A8"))
	var label := str(fuse)
	var fs := int(r * 1.3)
	var w := Art.font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(Art.font, Vector2(c.x - w / 2, c.y + fs * 0.36), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, (Color("#D32F2F") if danger else Color("#8A4A12")) * shade)

## Size of the candle's step badge: radius as a share of the face width.
## 1.1.9: 0.205 -> 0.25 so the count reads at a glance.
const STEP_BADGE_RADIUS := 0.25

## Whether this tile shows a candle step badge right now.
func shows_step_badge() -> bool:
	return fuse >= 0 and not face_down and follow == null and Art.ui("candle") != null

## The candle's step badge and count, in this tile's own space, onto `ci`
## (this tile, or the board's badge layer with this tile's transform set).
func draw_step_badge(ci: CanvasItem, shade: Color) -> void:
	var danger := fuse <= 3
	var face := _face_rect()
	var badge := Art.ui("step_badge_danger" if danger else "step_badge")
	var center := face.position + Vector2(0.78, 0.62) * face.size
	var radius := face.size.x * STEP_BADGE_RADIUS
	if badge:
		var anchor := Vector2(90.7, 92.6) if danger else Vector2(67.6, 68.9)
		var r_png := 61.9 if danger else 62.9
		var k := radius / r_png
		ci.draw_texture_rect(badge, Rect2(center - anchor * k, Vector2(badge.get_width(), badge.get_height()) * k), false, shade)
	if danger:
		_badge_number(center, radius, str(fuse), Color("#FDF8F8") * shade, Color("#C9302C") * shade, ci)
	else:
		_badge_number(center, radius, str(fuse), Color("#6E2E09") * shade, Color("#FFF2D8") * shade, ci)

## The shade this tile draws with (dimmed while covered).
func current_shade() -> Color:
	return Color.WHITE.lerp(cover_multiply, dim) if Art.ui("tile_base") else Color.WHITE

## The back half of the dome's gold base and plate, drawn before the dessert
## so the dessert stands on it instead of under its far rim.
func _draw_cloche_back(shade: Color) -> void:
	var back := Art.ui("cloche_back")
	if back and Art.ui("cloche_front"):
		_draw_onto(back, CLOCHE_BOX, _cloche_box(), shade)

## Placeholder art until the approved slices arrive: a glass dome over the
## face with the dessert that lifts it on a round plate at the top.
func _draw_cloche(shade: Color) -> void:
	var face := _face_rect()
	# cloche_back/cloche_front are cloche_glass cut along the base: the
	# back half is already under the dessert, the rest goes over it.
	var split := Art.ui("cloche_back") != null and Art.ui("cloche_front") != null
	var tex := Art.ui("cloche_front") if split else Art.ui("cloche_glass")
	# The dome art (512x588) lands by CLOCHE_BOX; the knob's top is at y 47
	# and the badge sits on it.
	var knob_top := face.position.y - face.size.y * 0.06
	if tex:
		_draw_onto(tex, CLOCHE_BOX, _cloche_box(), shade)
		knob_top = _cloche_box().position.y + 2.0 * _cloche_box().size.y / CLOCHE_BOX.size.y
	else:
		var glass := StyleBoxFlat.new()
		glass.bg_color = Color(0.86, 0.95, 1.0, 0.38)
		glass.border_color = Color(1, 1, 1, 0.9) * shade
		glass.set_border_width_all(int(face.size.x * 0.035))
		glass.corner_radius_top_left = int(face.size.x * 0.48)
		glass.corner_radius_top_right = int(face.size.x * 0.48)
		glass.corner_radius_bottom_left = int(face.size.x * 0.1)
		glass.corner_radius_bottom_right = int(face.size.x * 0.1)
		draw_style_box(glass, face.grow(face.size.x * 0.04))
		draw_line(face.position + face.size * Vector2(0.22, 0.3), face.position + face.size * Vector2(0.3, 0.16), Color(1, 1, 1, 0.85), face.size.x * 0.05)
	var r := face.size.x * 0.11
	var c := Vector2(face.get_center().x, knob_top - r * 0.8)
	var plate := Art.ui("cloche_badge")
	if plate:
		# cloche_badge.png (256): the cream inside is a circle of radius 102.
		draw_texture_rect(plate, Rect2(c - Vector2(r, r) * 1.255, Vector2(r, r) * 2.51), false, shade)
	else:
		_badge_circle(c, r, Color("#FFF8EE") * shade, Color("#E9A8C0") * shade)
	var icon := Art.dessert_icon(cloche)
	if icon:
		draw_texture_rect(icon, Rect2(c - Vector2(r, r) * 0.78, Vector2(r, r) * 1.56), false, shade)

## A shut gift box over the whole tile.
func _draw_gift(shade: Color) -> void:
	var face := _face_rect()
	var tex := Art.ui("gift_box")
	if tex:
		_draw_onto(tex, Rect2(0, 0, tex.get_width(), tex.get_height()), face.grow(face.size.x * 0.02), shade)
		return
	var box := StyleBoxFlat.new()
	box.bg_color = Color("#F48FB1") * shade
	box.border_color = Color("#C2185B") * shade
	box.set_border_width_all(int(face.size.x * 0.04))
	box.set_corner_radius_all(int(face.size.x * 0.16))
	draw_style_box(box, face.grow(-face.size.x * 0.04))
	var gold := Color("#FFD54F") * shade
	draw_rect(Rect2(face.position + Vector2(face.size.x * 0.43, face.size.y * 0.04), Vector2(face.size.x * 0.14, face.size.y * 0.92)), gold)
	draw_rect(Rect2(face.position + Vector2(face.size.x * 0.04, face.size.y * 0.43), Vector2(face.size.x * 0.92, face.size.y * 0.14)), gold)
	var top := face.position + Vector2(face.size.x / 2, face.size.y * 0.12)
	draw_circle(top + Vector2(-face.size.x * 0.12, 0), face.size.x * 0.11, gold)
	draw_circle(top + Vector2(face.size.x * 0.12, 0), face.size.x * 0.11, gold)
	draw_circle(top, face.size.x * 0.07, Color("#FFB300") * shade)

## A ribbon frame round this tile and its twin with a bow on the seam (at
## the bottom of a side-by-side pair). Both tiles draw the same frame and
## bow, so whichever is drawn last still shows them whole over its face.
func _draw_ribbon(shade: Color) -> void:
	var face := _face_rect()
	var a := face.get_center()
	var b := a + ribbon_to
	var mid := (a + b) / 2
	var horizontal := absf(ribbon_to.x) > absf(ribbon_to.y)
	var frame := Art.ui("twin_frame")
	var bow := Art.ui("twin_bow")
	if frame and bow:
		var vis := _base_rect()
		var both := vis.merge(Rect2(vis.position + ribbon_to, vis.size))
		# twin_frame.png (512): a 28 px band starting 24 px in, nine-slice
		# margins 112; drawn so the band is 6% of a tile and hugs the pair.
		var k := size.x * 0.06 / 28.0
		var box := both.grow(size.x * 0.035 + 24.0 * k)
		var sb := StyleBoxTexture.new()
		sb.texture = frame
		sb.set_texture_margin_all(112)
		sb.modulate_color = shade
		draw_set_transform(box.position, 0.0, Vector2(k, k))
		draw_style_box(sb, Rect2(Vector2.ZERO, box.size / k))
		draw_set_transform(Vector2.ZERO)
		# twin_bow.png (400x260): the knot's centre is (200, 108). The knot
		# sits on the seam between the two; side by side, the bow turns to
		# lie along the upright seam (producer 2026-11-15).
		var w := size.x * (0.6 if horizontal else 0.72)
		var bk := w / 400.0
		draw_set_transform(mid, PI / 2.0 if horizontal else 0.0)
		draw_texture_rect(bow, Rect2(-Vector2(200, 108) * bk, Vector2(400, 260) * bk), false, shade)
		draw_set_transform(Vector2.ZERO)
		return
	var band := face.size.x * 0.13
	var pink := Color("#EC5F93") * shade
	draw_line(a, b, Color("#B83B6B") * shade, band * 1.25)
	draw_line(a, b, pink, band)
	var along := (b - a).normalized()
	for k: float in [-1.0, 1.0]:
		var loop: Vector2 = mid + along * k * band * 1.1
		draw_circle(loop, band * 0.95, Color("#B83B6B") * shade)
		draw_circle(loop, band * 0.75, pink)
	draw_circle(mid, band * 0.6, Color("#FFD1E1") * shade)
