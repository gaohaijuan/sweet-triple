extends RefCounted
## Shared UI building blocks for every page and popup. Each block uses the
## sliced art when it exists (assets/ui/<name>.png) and a clean placeholder
## otherwise, so pages work before their art arrives.

const Lang = preload("res://scripts/core/lang.gd")
const Art = preload("res://scripts/game/art.gd")
const Store = preload("res://scripts/services/purchase_service.gd")

const BROWN := Color("#6B2404")
const CREAM := Color("#FFF6D5")
const PINK := Color("#F06292")
const OUTLINE := Color("#742507")

static var layout: Dictionary = {}
## Extra height above and below the 1080x1920 design canvas on screens taller
## than 9:16 (the canvas is centred; full-screen layers extend by this much).
static var extra := 0.0

## A full-screen rect in canvas coordinates that covers the whole screen.
static func screen_rect() -> Rect2:
	return Rect2(0, -extra, 1080, 1920 + 2 * extra)

## Screen-edge insets (camera cutout, gesture bar) in canvas units.
static var inset_top := 0.0
static var inset_bottom := 0.0
const EDGE_TOP := 40.0
const EDGE_BOTTOM := 24.0

## Android's safe area in the app's design coordinates. Only the home and game
## bands use this; an empty rect keeps their existing layouts on other hosts.
static var android_safe_area := Rect2()

static func fit_android_band(band: Control, bounds: Rect2, preferred_y: float, clear_above := -INF, clear_below := INF) -> void:
	var safe := android_safe_area
	var top := maxf(safe.position.y, clear_above) + 8.0
	var bottom := minf(safe.end.y, clear_below) - 8.0
	if not safe.has_area() or not bounds.has_area() or bottom <= top:
		return
	# Keep the authored size and spacing whenever the row fits.
	var factor := minf(1.0, minf(safe.size.x / bounds.size.x, (bottom - top) / bounds.size.y))
	var x := clampf(540.0 * (1.0 - factor), safe.position.x - bounds.position.x * factor, safe.end.x - bounds.end.x * factor)
	var y := clampf(bounds.position.y + preferred_y, top, bottom - bounds.size.y * factor)
	band.position = Vector2(x, y - bounds.position.y * factor)
	band.scale = Vector2.ONE * factor

## Mirror a navigation rectangle in its own canvas rather than the game board.
static func flow_rect(rect: Rect2, width := 1080.0) -> Rect2:
	return Rect2(width - rect.end.x, rect.position.y, rect.size.x, rect.size.y) if Lang.is_rtl() else rect

static func leading_alignment() -> HorizontalAlignment:
	return HORIZONTAL_ALIGNMENT_RIGHT if Lang.is_rtl() else HORIZONTAL_ALIGNMENT_LEFT

static func header_shift(reference_y: float) -> float:
	return band_shift(0.0)

static func header_rect(rect: Rect2) -> Rect2:
	return Rect2(rect.position + Vector2(0, header_shift(rect.get_center().y)), rect.size)

## On tall screens the top menu moves up towards the screen top and the bottom
## menu down towards the bottom, each keeping a small gap from the edge (and
## clear of any cutout). Bands between move by a share of both, so the empty
## space is spread between the parts instead of piling up at the ends.
## t = 0 is the top menu, 1 the bottom menu.
static func band_shift(t: float) -> float:
	var up := -maxf(0.0, extra - maxf(inset_top, EDGE_TOP))
	var down := maxf(0.0, extra - maxf(inset_bottom, EDGE_BOTTOM))
	return lerpf(up, down, t)

## A full-canvas container for one band; build the band's widgets into it.
## Scene switching between the garden and Candy Beach (producer 2026-12-02,
## docs/candy_house_design.md §11): one blinking, half-clear arrow at the
## screen edge's middle (`side` -1 left, 1 right) and a dot per scene in the
## bottom band at `dot_y`, the `at`-th one lit. Named RoomPrev / RoomNext and
## RoomDot<i>.
static func scene_switch(parent: Control, side: int, n: int, at: int, dot_y: float, go: Callable) -> void:
	var mid := band(parent, 0.5)
	var b := Button.new()
	b.name = "RoomPrev" if side < 0 else "RoomNext"
	b.text = "‹" if side < 0 else "›"
	b.position = Vector2(18.0 if side < 0 else 1080.0 - 18.0 - 96.0, 912.0)
	b.size = Vector2(96, 96)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 84)
	b.add_theme_color_override("font_color", CREAM)
	b.add_theme_color_override("font_outline_color", Color("#9C3219"))
	b.add_theme_constant_override("outline_size", 10)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.94, 0.42, 0.62, 0.8)
	sb.set_corner_radius_all(48)
	for st in ["normal", "hover", "pressed", "disabled"]:
		b.add_theme_stylebox_override(st, sb)
	b.pressed.connect(go)
	mid.add_child(b)
	var tw := b.create_tween().set_loops()
	tw.tween_property(b, "modulate:a", 0.45, 0.7).set_trans(Tween.TRANS_SINE)
	tw.tween_property(b, "modulate:a", 1.0, 0.7).set_trans(Tween.TRANS_SINE)
	var low := band(parent, 1.0)
	for i in n:
		var d := Panel.new()
		d.name = "RoomDot%d" % i
		var dot := StyleBoxFlat.new()
		dot.bg_color = Color("#F06A9E") if i == at else Color(1, 1, 1, 0.85)
		dot.set_corner_radius_all(11)
		dot.border_color = Color("#C2477A")
		dot.set_border_width_all(2)
		d.add_theme_stylebox_override("panel", dot)
		d.size = Vector2(22, 22)
		d.position = Vector2(540 - n * 18 + i * 36 + 2, dot_y)
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		low.add_child(d)

static func band(parent: Control, t: float) -> Control:
	var c := Control.new()
	c.size = Vector2(1080, 1920)
	c.position.y = band_shift(t)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(c)
	return c

static func _layout() -> Dictionary:
	if layout.is_empty():
		layout = JSON.parse_string(FileAccess.get_file_as_string("res://data/layout.json"))
	return layout

static func tex(name: String) -> Texture2D:
	return Art.ui(name)

static func words(name: String) -> Texture2D:
	return Art.ui_words(name)

## Text in the game's rounded font. `outline` is drawn only when size > 0.
static func label(text: String, size: int, color := BROWN, outline := Color.TRANSPARENT, outline_size := 0) -> Label:
	var l := Label.new()
	l.text = text
	if is_number_text(text):
		l.add_theme_font_override("font", number_font())
	if Lang.is_rtl():
		l.text_direction = Control.TEXT_DIRECTION_AUTO
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if outline_size > 0:
		l.add_theme_color_override("font_outline_color", outline)
		l.add_theme_constant_override("outline_size", outline_size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## Picture from assets/ui, or a soft rounded placeholder with a short caption.
static func picture(name: String, size: Vector2, placeholder_text := "", placeholder_color := Color("#F7C6D6")) -> Control:
	var t := tex(name)
	if t:
		var r := TextureRect.new()
		r.texture = t
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.custom_minimum_size = size
		r.size = size
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return r
	var p := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = placeholder_color
	sb.border_color = placeholder_color.darkened(0.25)
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(int(minf(size.x, size.y) * 0.25))
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = size
	p.size = size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if placeholder_text != "":
		var l := label(placeholder_text, int(minf(size.y * 0.32, size.x * 0.5 / maxf(1.0, placeholder_text.length() * 0.6))), BROWN)
		l.size = size
		p.add_child(l)
	return p

## Picture placed at a rect measured from the approved page mockup.
static func art(parent: Control, name: String, rect: Rect2, placeholder_text := "", placeholder_color := Color("#F7C6D6")) -> Control:
	var c := picture(name, rect.size, placeholder_text, placeholder_color)
	c.position = rect.position
	parent.add_child(c)
	return c

## Nine-slice picture stretched to `rect` (margins in texture pixels).
## `k` scales the texture (and its corners) before stretching.
static func nine(parent: Control, name: String, rect: Rect2, m: Array, placeholder_color := Color("#FFF1DC"), k := 1.0) -> Control:
	var t := tex(name)
	if t == null:
		return art(parent, name, rect, "", placeholder_color)
	var np := NinePatchRect.new()
	np.texture = t
	np.patch_margin_left = int(m[0]); np.patch_margin_top = int(m[1])
	np.patch_margin_right = int(m[2]); np.patch_margin_bottom = int(m[3])
	np.position = rect.position
	np.size = rect.size / k
	np.scale = Vector2(k, k)
	np.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(np)
	return np

## Text box placed at a rect measured from the mockup; shrinks long text.
static func text_at(parent: Control, text: String, rect: Rect2, size: int, color := BROWN, outline := Color.TRANSPARENT, outline_size := 0, font_override: Font = null) -> Label:
	var l := label(text, size, color, outline, outline_size)
	if font_override:
		l.add_theme_font_override("font", font_override)
	l.position = rect.position
	l.clip_text = true
	parent.add_child(l)
	shrink_to_fit(l, rect.size.x, rect.size.y)
	l.size = rect.size
	l.set_meta("fit", [size, rect.size])
	return l

## Price-less burst art (Google Play sets the price, so none is painted in)
## -> [art size, blank in the art's own pixels, tilt]. The blank is the flat
## red middle of the burst, measured on the art.
const PRICE_BLANKS := {
	"icon_pack_limited_blank": [Vector2(560, 478), Rect2(172, 88, 256, 96), -0.05],
	"sticker_price_blank": [Vector2(600, 492), Rect2(105, 166, 390, 140), -0.05],
}

## The pack's price written into a price-less burst the way the old art
## painted it (yellow candy letters, dark red rim). `art` shows the picture
## keep-aspect centred; the words are its child, so they move with it.
static func price_on(art: Control, art_name: String, price: String) -> Label:
	var spec: Array = PRICE_BLANKS[art_name]
	var k: float = minf(art.size.x / spec[0].x, art.size.y / spec[0].y)
	var at: Vector2 = (art.size - spec[0] * k) / 2 + spec[1].position * k
	var r := Rect2(at, spec[1].size * k)
	var l := text_at(art, price, r, int(r.size.y * 1.05), Color("#FFE45C"), Color("#8E1E12"), maxi(4, int(r.size.y * 0.2)))
	l.add_theme_color_override("font_shadow_color", Color("#6E0F0A"))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", maxi(2, int(r.size.y * 0.07)))
	l.add_theme_constant_override("shadow_outline_size", maxi(4, int(r.size.y * 0.2)))
	l.pivot_offset = r.size / 2
	l.rotation = spec[2]
	return l

## One row of like labels (tabs, booster names) all take the smallest size
## any of them had to shrink to, so they share one size and baseline.
static func same_size(ls: Array) -> void:
	var fs := 1 << 20
	for l in ls:
		fs = mini(fs, l.get_theme_font_size("font_size"))
	for l in ls:
		l.add_theme_font_size_override("font_size", fs)

## Prices are always the checkout offer from Google Play.
static func price_text(product: Dictionary) -> String:
	var price := Store.play_price(String(product.get("id", "")))
	return Lang.t("购买") if price.is_empty() else price

## Reward counts and amounts (+100, ×1, 3300): dark brown with a cream
## outline and a soft shadow, the same everywhere.
static func count_label(parent: Control, text: String, rect: Rect2, size: int) -> Label:
	var l := text_at(parent, text, rect, size, Color("#672709"), Color("#FFF7DD"), 10)
	l.add_theme_color_override("font_shadow_color", Color(0.4, 0.15, 0.05, 0.3))
	l.add_theme_constant_override("shadow_offset_y", 4)
	return l

## Invisible tap area over art (keeps the art's own look, adds press feedback).
static func art_button(parent: Control, name: String, rect: Rect2, glyph := "", ring := PINK) -> TextureButton:
	var b := round_button(name, minf(rect.size.x, rect.size.y), glyph, ring)
	b.size = rect.size
	b.custom_minimum_size = rect.size
	b.pivot_offset = rect.size / 2
	for ch in b.get_children():
		(ch as Control).size = rect.size
	b.position = rect.position
	parent.add_child(b)
	return b

static func back_button(parent: Control, rect: Rect2, width := 1080.0) -> TextureButton:
	var button := art_button(parent, "button_back", flow_rect(rect, width), "→" if Lang.is_rtl() else "返")
	if Lang.is_rtl() and button.get_child(0) is TextureRect:
		(button.get_child(0) as TextureRect).flip_h = true
	return button

## Invisible tap area.
static func hit_area(parent: Control, rect: Rect2) -> Button:
	var b := Button.new()
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.position = rect.position
	b.size = rect.size
	parent.add_child(b)
	return b

## Candy pill button (pink / green / cream) stretched by nine-slice.
static func pill(text: String, style := "pink", sz := Vector2(700, 160)) -> TextureButton:
	var b := TextureButton.new()
	b.custom_minimum_size = sz
	b.size = sz
	b.pivot_offset = sz / 2
	b.focus_mode = Control.FOCUS_NONE
	# An RTL row (Arabic) orders the pills but must not mirror the scaled
	# face inside one; the caption keeps its own text direction.
	b.layout_direction = Control.LAYOUT_DIRECTION_LTR
	_press_feedback(b)
	b.add_child(pill_face(style, sz))
	# Words on the pill's flat front (its rim, top gloss and bottom lip left
	# out), clear of the rounded ends, centred on their letters.
	# One line: a pill's words keep their translation key (no split).
	caption(b, text, pill_text_face(style, sz), int(sz.y * 0.42), BROWN if style == "cream" else CREAM, CREAM if style == "cream" else OUTLINE, 6 if style == "cream" else 12, HORIZONTAL_ALIGNMENT_CENTER, false).set_meta("face_src", "pill:" + style)
	return b

## The flat front of a pill of size `sz` (button coordinates): the art's
## measured face (layout.json popup.pill.<style>.face, texture px), scaled
## like pill_face, then kept clear of the rounded ends.
static func pill_text_face(style: String, sz: Vector2) -> Rect2:
	var pm: Dictionary = _layout().get("popup", {}).get("pill", {}).get(style, {})
	var y0 := sz.y * 0.06
	var y1 := sz.y * 0.9
	if pm.has("face") and pm.has("visible"):
		var vis: Array = pm.visible
		var f: Array = pm.face
		var k: float = sz.y / float(vis[3])
		y0 = (float(f[1]) - float(vis[1])) * k
		y1 = (float(f[3]) - float(vis[1])) * k
	var cap := (y1 - y0) * 0.5
	return Rect2(cap, y0, maxf(1.0, sz.x - cap * 2.0), y1 - y0)

## The full painted pill face, shared by controls with custom hit areas.
static func pill_face(style: String, sz: Vector2) -> Control:
	var t := tex("button_pill_" + style)
	var pm: Dictionary = _layout().get("popup", {}).get("pill", {}).get(style, {})
	if t and not pm.is_empty():
		var vis: Array = pm.visible
		var nine: Array = pm.nine
		var k: float = sz.y / float(vis[3])
		var np := NinePatchRect.new()
		np.texture = t
		np.patch_margin_left = int(nine[0]); np.patch_margin_right = int(nine[1])
		np.patch_margin_top = int(nine[2]); np.patch_margin_bottom = int(nine[3])
		np.scale = Vector2(k, k)
		np.position = -Vector2(vis[0], vis[1]) * k
		np.size = Vector2(sz.x / k + (t.get_width() - float(vis[2])), t.get_height())
		np.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return np
	else:
		var fill: Variant = {"pink": Color("#F0508A"), "green": Color("#7CC84A"), "cream": Color("#FFF1DC")}[style]
		var p := Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = fill
		sb.border_color = Color("#E0457E") if style == "cream" else fill.darkened(0.2)
		sb.set_border_width_all(6)
		sb.set_corner_radius_all(int(sz.y / 2))
		p.add_theme_stylebox_override("panel", sb)
		p.size = sz
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return p

## Puts an icon at the left end of a pill and keeps the text to its right.
## The icon and the words then sit together as one group centred on the
## pill's face, a small fixed gap apart (an icon pinned to the end drifts
## away from short words).
static func pill_icon(b: TextureButton, icon: String) -> void:
	var old: Label = null
	var src := ""
	for c in b.get_children():
		if c is Label and c.has_meta("face"):
			old = c
			src = String(c.get_meta("face_src", ""))
	if old == null:
		return
	var face: Rect2 = old.get_meta("face")
	var fill := old.get_theme_color("font_color")
	var stroke := old.get_theme_color("font_outline_color")
	var stroke_size := old.get_theme_constant("outline_size")
	var text := old.text
	b.remove_child(old)
	old.free()
	var pic := picture(icon, Vector2.ONE * face.size.y * 0.86, "▶", Color("#FFF6D5"))
	var l := icon_caption(b, null, face.size.y * 0.86, text, face, int(b.size.y * 0.4), fill, stroke, stroke_size, pic)
	if src != "":
		l.set_meta("face_src", src)

## Round icon button; `glyph` is a placeholder caption when the art is missing.
static func round_button(icon: String, sz: float, glyph := "", ring := PINK) -> TextureButton:
	var b := TextureButton.new()
	b.custom_minimum_size = Vector2(sz, sz)
	b.size = Vector2(sz, sz)
	b.pivot_offset = b.size / 2
	b.focus_mode = Control.FOCUS_NONE
	_press_feedback(b)
	var t := tex(icon)
	if t:
		var r := TextureRect.new()
		r.texture = t
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.size = b.size
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(r)
	else:
		var p := Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("#FFF6EA")
		sb.border_color = ring
		sb.set_border_width_all(int(sz * 0.07))
		sb.set_corner_radius_all(int(sz / 2))
		sb.shadow_color = Color(0.5, 0.25, 0.2, 0.3)
		sb.shadow_size = 6
		sb.shadow_offset = Vector2(0, 6)
		p.add_theme_stylebox_override("panel", sb)
		p.size = b.size
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(p)
		var l := label(glyph, int(sz * (0.42 if glyph.length() <= 1 else 0.3)), BROWN)
		l.size = b.size
		b.add_child(l)
	return b

static func _press_feedback(b: BaseButton) -> void:
	b.button_down.connect(func(): b.create_tween().tween_property(b, "scale", Vector2(0.93, 0.93), 0.06))
	b.button_up.connect(func(): b.create_tween().tween_property(b, "scale", Vector2.ONE, 0.1).set_trans(Tween.TRANS_BACK))

## Shrinks the font so the widest line fits `max_w` (default: the label's
## width; pass it explicitly when the text may already have widened the label).
## Where the number goes on the coin / life pill art (594 x 168): the cream
## between the icon and the "+", inset 12 px (measured 2026-11-11; the coin
## pill's cream runs x 157-462, the life pill's 177-461; the box sits high
## because digits ink below their line box: measured ink 12 px low at y 40).
## That raise overshoots by about 5 screen px on both pill sizes (home bar
## 117 high, producer 2026-11-12; map/shop/house 92 high, sweet-update-31):
## measured against the pill's inner cream face, so PILL_DY lowers it back.
## 2026-12-02 (producer, garden header): the digits sat 3.5 px above the coin and
## the "+" (measured centres 65.0 against 68.5 on the 86-high pill): lowered 4.
const PILL_DY := 4.0
const PILL_TEXT := {"coin_pill": Rect2(169, 22, 281, 114), "life_pill": Rect2(189, 23, 260, 115)}

static func pill_text_rect(art: String, rect: Rect2) -> Rect2:
	var k := rect.size / Vector2(594, 168)
	var box: Rect2 = PILL_TEXT.get(art, PILL_TEXT.coin_pill)
	return Rect2(rect.position + box.position * k + Vector2(0, PILL_DY), box.size * k)

## Sets a label's text at its base size, shrinking it to its own width.
## Only digits and number signs (2580, +50, ×3, 1/5, 05:12): drawn in the
## game font itself in every language, with no other script's font behind
## it, whose taller lines would shrink and lower the numbers (Lang.font_for).
static func is_number_text(text: String) -> bool:
	return RegEx.create_from_string("^[\\s\\x{2066}-\\x{2069}+\\-−×x/:.,%]*[0-9][\\s\\x{2066}-\\x{2069}0-9+\\-−×x/:.,%]*$").search(text) != null

static func number_font() -> Font:
	return Lang.font_for("zh")

## Sets a label's text; number-only text takes the game font itself, at the
## box's own size (a box made empty was shrunk for a taller script's font).
static func set_number(l: Label, text: String) -> void:
	l.text = text
	if is_number_text(text):
		l.add_theme_font_override("font", number_font())
		if l.has_meta("fit"):
			var fit: Array = l.get_meta("fit")
			l.add_theme_font_size_override("font_size", fit[0])
			shrink_to_fit(l, fit[1].x, fit[1].y)
	elif l.has_theme_font_override("font") and l.get_theme_font("font") == number_font():
		# Words again: back to the language's own font.
		l.remove_theme_font_override("font")
	# A caption keeps its letters centred on its face whatever it now says.
	if l.has_meta("face"):
		place_caption(l, l.get_meta("face"))

static func set_fit(l: Label, text: String, base: int) -> void:
	set_number(l, text)
	l.add_theme_font_size_override("font_size", base)
	if l.has_meta("face"):
		var face: Rect2 = l.get_meta("face")
		shrink_to_fit(l, face.size.x, face.size.y)
		place_caption(l, face)
		return
	shrink_to_fit(l, l.size.x, l.size.y)

static func shrink_to_fit(l: Label, max_w := 0.0, max_h := 0.0) -> void:
	var w := max_w if max_w > 0.0 else l.size.x
	var fs := l.get_theme_font_size("font_size")
	var font := l.get_theme_font("font")
	if Lang.code in Lang.COMPLEX_SCRIPTS and not l.is_inside_tree() and not l.has_theme_font_override("font"):
		font = Art.font
	var widest := 0.0
	var lines := TranslationServer.translate(l.text).split("\n")
	for line in lines:
		widest = maxf(widest, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	var fitted := fs
	if widest > w and widest > 0:
		fitted = int(fs * w / widest)
	# Taller scripts' lines are kept inside the box; numbers in the game font
	# itself stand as tall as in every other language.
	if Lang.code in Lang.COMPLEX_SCRIPTS and max_h > 0.0 and font != number_font():
		var line_height := font.get_height(fs) * lines.size()
		if line_height > max_h:
			fitted = mini(fitted, int(fs * max_h / line_height))
	if fitted < fs:
		l.add_theme_font_size_override("font_size", maxi(1, fitted))

## Card names (garden and living-room drawers): one line while it stays at
## SINGLE_GOOD or bigger; otherwise two lines when they allow bigger letters,
## never below CARD_NAME_MIN (qa-121 on 68: Russian names had dropped to 15 px). Returns the
## size the name takes; `max_h` caps a two-line block so the picture above
## keeps at least 3/4 of its height (the drawer's three names share the
## smallest size). `box` is the one-line box; two lines grow it upwards
## only, into the picture's empty bottom margin, so the price row below keeps
## its gap (the second line touched the coins when centred).
const CARD_NAME_MIN := 22
const SINGLE_GOOD := 30   # one line at this size or more needs no second line

static func card_name_size(l: Label, box: Rect2, base: int, max_h := INF) -> int:
	var font := l.get_theme_font("font")
	var text := TranslationServer.translate(l.text)
	var one := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, base).x
	var single := base if one <= box.size.x else int(base * box.size.x / one)
	if single >= SINGLE_GOOD:
		return single
	# Two lines when they give the bigger letters ("Strawberry Milk
	# Panelling" stood at 24 on one line, its neighbours at 36).
	for fs in range(base, CARD_NAME_MIN - 1, -1):
		if fs <= single:
			break
		if _wraps_in_two(font, text, box.size.x, fs) and _two_lines(l, fs).y <= max_h:
			return fs
	return maxi(single, CARD_NAME_MIN)

## [line spacing, block height] of a name on two lines at `fs`, from the drawn
## line height (fallback fonts included: Arabic lines stand much taller than
## the game font's own, so they are drawn closer together).
static func _two_lines(l: Label, fs: int) -> Vector2:
	var had := l.get_theme_font_size("font_size")
	l.add_theme_font_size_override("font_size", fs)
	var line := maxf(l.get_theme_font("font").get_height(fs), float(l.get_line_height()))
	l.add_theme_font_size_override("font_size", had)
	var spacing := -6.0
	if line > fs * 1.6:
		spacing = -roundf(line - fs * 1.45)
	return Vector2(spacing, line * 2.0 + spacing)

static func _wraps_in_two(font: Font, text: String, w: float, fs: int) -> bool:
	# No single word may be wider than the box (it would be cut mid-word).
	for word in text.split(" ", false):
		if font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
			return false
	var h := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, w, fs).y
	return h <= font.get_height(fs) * 2.0 + 1.0

static func set_card_name(l: Label, box: Rect2, fs: int) -> void:
	var font := l.get_theme_font("font")
	var text := TranslationServer.translate(l.text)
	l.add_theme_font_size_override("font_size", fs)
	# Arabic, Thai and Hindi letters reach below their line: kept 6 px higher
	# so they clear the price pill under the name (qa-121 on 70: Arabic
	# touched it by 1 px).
	if Lang.code in Lang.COMPLEX_SCRIPTS:
		box.position.y -= 10.0
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= box.size.x:
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		l.position = box.position
		l.size = box.size
		return
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.max_lines_visible = 2
	l.size = Vector2(box.size.x, box.size.y)
	var two := _two_lines(l, fs)
	l.add_theme_constant_override("line_spacing", int(two.x))
	var h := maxf(box.size.y, two.y)
	l.position = Vector2(box.position.x, box.position.y + box.size.y - h)
	l.size = Vector2(box.size.x, h)

## A card's picture ends above its name: a name on two lines (taller scripts
## like Arabic most of all) ran over the picture (qa-121 on 69). The picture
## keeps its aspect, centred in what is left.
static func keep_picture_above(pic: Control, name_label: Label, gap := 4.0) -> void:
	if not pic is TextureRect:
		return
	var limit := name_label.position.y - gap
	if pic.position.y + pic.size.y > limit:
		pic.size.y = maxf(40.0, limit - pic.position.y)

## Caption colours for each candy face, from the approved shop art (A3/B3,
## 2026-11-22): cream letters with a dark rim of the face's own hue on
## coloured faces, warm brown on cream. Never near-black: the producer finds
## dark letters on a coloured button hard to read and ugly.
const FACE_TEXT := {
	"green": [Color("#FEF1CA"), Color("#286E0C")],
	"pink": [Color("#FEF1CA"), Color("#D12441")],
	"cream": [Color("#7D3012"), Color.TRANSPARENT],
}

static var _ink_raise := {}

## How far a one-line label must move up so its letters, not its line box,
## sit on the middle: the line box adds the font's descent below the letters
## and spare ascent above them (measured on "H", the height of capitals and
## digits).
static func ink_raise(font: Font, size: int) -> float:
	var key := "%d:%d" % [font.get_instance_id(), size]
	if _ink_raise.has(key):
		return _ink_raise[key]
	var raise := 0.0
	var rids := font.get_rids()
	if not rids.is_empty():
		var ts := TextServerManager.get_primary_interface()
		var at := Vector2i(size, 0)
		var glyph := ts.font_get_glyph_index(rids[0], size, "H".unicode_at(0), 0)
		ts.font_render_glyph(rids[0], at, glyph)
		var top := ts.font_get_glyph_offset(rids[0], at, glyph).y
		var tall := ts.font_get_glyph_size(rids[0], at, glyph).y
		if tall > 0.0:
			raise = font.get_ascent(size) + top + tall / 2.0 - font.get_height(size) / 2.0
	_ink_raise[key] = raise
	return raise

## Text on `face`, the flat front of a button or frame (without its rim,
## bottom lip or gloss): shrunk to fit and centred on its letters, so every
## caption sits in the visual middle in every language.
static func caption(parent: Control, text: String, face: Rect2, size: int, fill: Color, stroke := Color.TRANSPARENT, stroke_size := 0, align := HORIZONTAL_ALIGNMENT_CENTER, two_lines := true) -> Label:
	var l := label(text, size, fill, stroke, stroke_size)
	l.horizontal_alignment = align
	parent.add_child(l)
	var font := l.get_theme_font("font")
	var lines := TranslationServer.translate(text).count("\n") + 1
	var fs := size
	while fs > 8 and font.get_height(fs) * lines > face.size.y * 1.12:
		fs -= 1
	l.add_theme_font_size_override("font_size", fs)
	shrink_to_fit(l, face.size.x, face.size.y)
	if two_lines:
		_two_lines_if_tiny(l, face, size)
	place_caption(l, face)
	_fit_ink(l, face)
	return l

## The advance width can be narrower than the letters' ink (outlines,
## overhanging glyphs): shrink until the ink fits the face too.
static func _fit_ink(l: Label, face: Rect2) -> void:
	var guard := 0
	while guard < 30 and l.get_theme_font_size("font_size") > 8 and l.autowrap_mode == TextServer.AUTOWRAP_OFF and ink_rect(l).size.x > face.size.x:
		guard += 1
		l.add_theme_font_size_override("font_size", l.get_theme_font_size("font_size") - 1)
		place_caption(l, face)

## Words on a picture drawn keep-aspect-centred into `art_rect` (Kit.art,
## art_button), centred on the art's measured face (layout.json "faces",
## `key` names a sub-plate such as "badge_timer:bar"); `inset` keeps them
## clear of rounded ends.
static func art_caption(parent: Control, art_name: String, art_rect: Rect2, key: String, text: String, size: int, fill: Color, stroke := Color.TRANSPARENT, stroke_size := 0, inset := Vector2.ZERO) -> Label:
	var f := art_face(art_name, art_rect.size, key)
	var face := Rect2(art_rect.position + f.position, f.size).grow_individual(-inset.x, -inset.y, -inset.x, -inset.y)
	var l := caption(parent, text, face, size, fill, stroke, stroke_size)
	l.set_meta("face_src", "faces:" + (key if key != "" else art_name))
	return l

## The flat face of a picture drawn keep-aspect-centred into `size` (as
## art_button / art do), from layout.json "faces" (texture px: x0, y0, x1, y1,
## measured on the art); the whole box when the art has no entry.
static func art_face(name: String, size: Vector2, key := "") -> Rect2:
	var t := tex(name)
	var f: Array = _layout().get("faces", {}).get(key if key != "" else name, [])
	if t == null or f.size() != 4:
		return Rect2(Vector2.ZERO, size)
	var ts := Vector2(t.get_width(), t.get_height())
	var k := minf(size.x / ts.x, size.y / ts.y)
	var at := (size - ts * k) / 2.0
	return Rect2(at + Vector2(f[0], f[1]) * k, Vector2(float(f[2]) - float(f[0]), float(f[3]) - float(f[1])) * k)

## A long caption that had to shrink a lot (German, Russian) reads better
## as two lines at a bigger size, when the face is tall enough for two.
static func _two_lines_if_tiny(l: Label, face: Rect2, size: int) -> void:
	var words := String(TranslationServer.translate(l.text))
	var fs := l.get_theme_font_size("font_size")
	if fs >= size * 0.75 or words.contains("\n") or not words.contains(" "):
		return
	var middle := words.length() / 2
	var cut := -1
	for i in words.length():
		if words[i] == " " and (cut < 0 or absi(i - middle) < absi(cut - middle)):
			cut = i
	var split := words.substr(0, cut) + "\n" + words.substr(cut + 1)
	var font := l.get_theme_font("font")
	var wide := 0.0
	for line in split.split("\n"):
		wide = maxf(wide, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x)
	var two := mini(size, int(size * face.size.x / maxf(1.0, wide)))
	while two > 8 and font.get_height(two) * 2.0 > face.size.y * 1.12:
		two -= 1
	if two > fs:
		l.text = split
		l.add_theme_font_size_override("font_size", two)
		l.add_theme_constant_override("line_spacing", -int(two * 0.18))

## Re-centres a caption on its face after its text or size changed.
static func place_caption(l: Label, face: Rect2) -> void:
	var fs := l.get_theme_font_size("font_size")
	var font := l.get_theme_font("font")
	var lines := TranslationServer.translate(l.text).count("\n") + 1
	# One line keeps the face's height (its ink is centred below, whatever the
	# script's line height); several lines get the room they need.
	if l.autowrap_mode != TextServer.AUTOWRAP_OFF:
		lines = _wrapped_lines(l, face.size.x)
	var h := face.size.y if lines == 1 else maxf(face.size.y, font.get_height(fs) * lines + 4.0)
	l.size = Vector2(face.size.x, h)
	l.position = Vector2(face.position.x, face.get_center().y - h / 2.0)
	# Centre the letters' own ink (measured glyph by glyph, fallback fonts
	# included), so Chinese, Thai or Arabic sit as centred as Latin capitals;
	# across the face only when the words are centred there.
	var ink := ink_rect(l)
	if ink.size != Vector2.ZERO:
		var c := ink.get_center()
		l.position.y += face.get_center().y - (l.position.y + c.y)
		if l.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
			l.position.x += face.get_center().x - (l.position.x + c.x)
	# tests/button_text_tests.gd centres the letters on this face.
	l.set_meta("face", face)
	# Out of the tree the label may not have its final font yet (theme
	# fonts resolve once it is added): centre it again when it enters.
	if not l.is_inside_tree() and not l.has_meta("recentre"):
		l.set_meta("recentre", true)
		l.tree_entered.connect(func():
			l.remove_meta("recentre")
			if is_instance_valid(l) and l.has_meta("face") and not l.has_meta("group"):
				place_caption(l, l.get_meta("face"))
				_fit_ink(l, l.get_meta("face"))
				if l.has_meta("icon"):
					_place_icon_group(l), CONNECT_ONE_SHOT)

## How many lines an autowrapped label breaks into at `width`.
static func _wrapped_lines(l: Label, width: float) -> int:
	var n := 0
	for line in String(TranslationServer.translate(l.text)).split("\n"):
		var para := TextParagraph.new()
		para.add_string(line, l.get_theme_font("font"), l.get_theme_font_size("font_size"))
		para.width = width
		para.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
		n += maxi(1, para.get_line_count())
	return maxi(1, n)

## The letters' ink of a label in its own coordinates, measured from its
## shaped glyphs (fallback fonts included), for Label's centred/leading/
## trailing alignment and vertical centring. Rect2() when nothing is drawn.
static func ink_rect(l: Label) -> Rect2:
	var font := l.get_theme_font("font")
	var fs := l.get_theme_font_size("font_size")
	var spacing := float(l.get_theme_constant("line_spacing"))
	var lines := String(TranslationServer.translate(l.text)).split("\n")
	var shaped: Array = []
	var total := 0.0
	if l.autowrap_mode != TextServer.AUTOWRAP_OFF:
		# Wrapped like the label itself: one shaped line per wrapped line.
		var wrapped: Array[String] = []
		for line in lines:
			var para := TextParagraph.new()
			para.add_string(line, font, fs)
			para.width = l.size.x
			para.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
			var ts0 := TextServerManager.get_primary_interface()
			for i in para.get_line_count():
				var r := ts0.shaped_text_get_range(para.get_line_rid(i))
				wrapped.append(line.substr(r.x, r.y - r.x).strip_edges())
		lines = PackedStringArray(wrapped)
	for line in lines:
		var tl := TextLine.new()
		if Lang.is_rtl():
			tl.direction = TextServer.DIRECTION_AUTO
		tl.add_string(line, font, fs)
		shaped.append(tl)
		total += tl.get_size().y
	total += spacing * maxf(0.0, lines.size() - 1)
	var y := (l.size.y - total) / 2.0
	if l.vertical_alignment == VERTICAL_ALIGNMENT_TOP:
		y = 0.0
	elif l.vertical_alignment == VERTICAL_ALIGNMENT_BOTTOM:
		y = l.size.y - total
	var ts := TextServerManager.get_primary_interface()
	var out := Rect2()
	var have := false
	for tl in shaped:
		var w: float = tl.get_size().x
		var x := (l.size.x - w) / 2.0
		if l.horizontal_alignment == HORIZONTAL_ALIGNMENT_LEFT:
			x = 0.0
		elif l.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT:
			x = l.size.x - w
		var baseline: float = y + tl.get_line_ascent()
		var pen := 0.0
		for g in ts.shaped_text_get_glyphs(tl.get_rid()):
			var frid: RID = g.get("font_rid", RID())
			var idx: int = int(g.get("index", 0))
			var gsize: int = int(g.get("font_size", fs))
			var off: Vector2 = g.get("offset", Vector2.ZERO)
			for r in maxi(1, int(g.get("repeat", 1))):
				if frid.is_valid() and idx != 0:
					var at := Vector2i(gsize, 0)
					ts.font_render_glyph(frid, at, idx)
					var go: Vector2 = ts.font_get_glyph_offset(frid, at, idx)
					var gs: Vector2 = ts.font_get_glyph_size(frid, at, idx)
					if gs.x > 0.5 and gs.y > 0.5:
						var box := Rect2(Vector2(x + pen + off.x + go.x, baseline + off.y + go.y), gs)
						out = box if not have else out.merge(box)
						have = true
				pen += float(g.get("advance", 0.0))
		y += tl.get_size().y + spacing
	return out if have else Rect2()

## An icon and its words as one group centred on `face`, a small fixed gap
## apart: an icon pinned to the end of a wide button drifts away from its
## words. Returns the label; the icon is its sibling.
static func icon_caption(parent: Control, icon: Texture2D, icon_size: float, text: String, face: Rect2, size: int, fill: Color, stroke := Color.TRANSPARENT, stroke_size := 0, picture_node: Control = null, at_start := false) -> Label:
	var gap := icon_size * 0.14
	var room := Rect2(face.position, Vector2(face.size.x - icon_size - gap, face.size.y))
	var l := caption(parent, text, room, size, fill, stroke, stroke_size)
	var pic: Control = picture_node
	if pic == null:
		var tr_pic := TextureRect.new()
		tr_pic.texture = icon
		tr_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic = tr_pic
	pic.size = Vector2(icon_size, icon_size)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(pic)
	l.set_meta("face", face)
	l.set_meta("icon", pic)
	l.set_meta("icon_gap", gap)
	if at_start:
		l.set_meta("icon_at_start", true)
	_place_icon_group(l)
	return l

## Centres an icon_caption's icon and words together on its face: the words'
## ink width (not their advance) and the icon make the group.
static func _place_icon_group(l: Label) -> void:
	var face: Rect2 = l.get_meta("face")
	var pic: Control = l.get_meta("icon")
	if not is_instance_valid(pic):
		return
	var gap: float = l.get_meta("icon_gap", pic.size.x * 0.14)
	var icon_size := pic.size.x
	var ink := ink_rect(l)
	var words := ink.size.x
	var x := face.get_center().x - (icon_size + gap + words) / 2.0
	if l.has_meta("icon_at_start"):
		# Leading-aligned group (a row under a leading-aligned title).
		x = face.end.x - (icon_size + gap + words) if Lang.is_rtl() else face.position.x
	var words_x := x if Lang.is_rtl() else x + icon_size + gap
	l.position.x += words_x - (l.position.x + ink.position.x)
	pic.position = Vector2(x + words + gap if Lang.is_rtl() else x, face.get_center().y - icon_size / 2.0)

## Title words for a popup_ribbon drawn into `rect` (the art keeps its
## proportions, centred): inside the ribbon's flat band, clear of the gloss
## strip above and the fold line below, sized from the band so every
## ribbon in the game reads the same.
static func ribbon_title(parent: Control, text: String, rect: Rect2) -> Label:
	var t := tex("popup_ribbon")
	var art := Vector2(t.get_width(), t.get_height()) if t else Vector2(762, 258)
	var k := minf(rect.size.x / art.x, rect.size.y / art.y)
	var o := rect.position + (rect.size - art * k) / 2
	var tb: Array = _layout().get("popup", {}).get("ribbon_text_box", [177, 40, 408, 110])
	var band := Rect2(o + Vector2(tb[0], tb[1]) * k, Vector2(tb[2], tb[3]) * k)
	var fs := int(band.size.y * 0.64)
	var l := label(text, fs, CREAM, OUTLINE, maxi(6, int(fs * 0.14)))
	l.add_theme_color_override("font_shadow_color", Color(0.39, 0.1, 0.03, 0.68))
	l.add_theme_constant_override("shadow_offset_y", maxi(3, int(fs * 0.07)))
	# Long titles may run onto the ribbon's front face beyond the flat band
	# (face is art x 120..645 at band height) before the letters shrink.
	shrink_to_fit(l, band.size.x * 1.1, band.size.y)
	# Centred on the ink, not the line box (re-measured 2026-11-11 after the
	# producer saw titles sitting low: the glyph middle lands 0.16 of the
	# size below the band's middle with the old 0.11 / 0.22 nudges).
	var ink := l.get_theme_font_size("font_size")
	l.position = band.position + Vector2(0, ink * (-0.04 if Lang.code == "en" else 0.06))
	l.size = band.size
	parent.add_child(l)
	return l

## Ribbon title over a pink-framed cream panel. Returns {root, panel, body, close}.
## Add content to `body` (a VBoxContainer), then call `finish_popup(info)`.
static func popup(host: Control, title: String, width := 907.0, closable := false) -> Dictionary:
	var root := Control.new()
	root.size = Vector2(1080, 1920)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(root)
	var dim: Array = _layout().get("popup_dim", [47, 11, 0, 0.6])
	var dimmer := ColorRect.new()
	dimmer.color = Color8(int(dim[0]), int(dim[1]), int(dim[2]), int(float(dim[3]) * 255))
	var sr := screen_rect()
	dimmer.position = sr.position
	dimmer.size = sr.size
	root.add_child(dimmer)
	var panel := Control.new()
	panel.size = Vector2(width, 400)
	root.add_child(panel)
	var pl: Dictionary = _layout().get("popup", {})
	var frame: Control
	var ptex := tex("popup_panel")
	if ptex and pl.has("panel_nine_slice"):
		var np := NinePatchRect.new()
		np.texture = ptex
		var m: Array = pl.panel_nine_slice
		np.patch_margin_left = int(m[0]); np.patch_margin_right = int(m[1])
		np.patch_margin_top = int(m[2]); np.patch_margin_bottom = int(m[3])
		var vis: Array = pl.panel_visible
		var k: float = width / float(vis[2])
		np.scale = Vector2(k, k)
		np.position = -Vector2(vis[0], vis[1]) * k
		frame = np
	else:
		var flat := Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("#FFF9F0"); sb.border_color = Color("#F06292")
		sb.set_border_width_all(14); sb.set_corner_radius_all(60)
		flat.add_theme_stylebox_override("panel", sb)
		frame = flat
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(frame)
	var rtex := tex("popup_ribbon")
	var rb: Array = pl.get("ribbon_rect", [100, -104, 707, 239])
	var rr := Rect2(rb[0] * width / 907.0, rb[1], rb[2] * width / 907.0, rb[3])
	if rtex:
		var ribbon := TextureRect.new()
		ribbon.texture = rtex
		ribbon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ribbon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ribbon.position = rr.position
		ribbon.size = rr.size
		ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(ribbon)
	# The ribbon's flat band, between its gloss strip and its lower fold line.
	ribbon_title(panel, title, rr)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 28)
	body.alignment = BoxContainer.ALIGNMENT_BEGIN
	body.position = Vector2(70, float(pl.get("content_top", 170)))
	body.size = Vector2(width - 140, 10)
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(body)
	var info := {"root": root, "panel": panel, "frame": frame, "body": body, "width": width}
	if closable:
		var c := round_button("button_close", 120, "×", Color("#E0457E"))
		c.position = flow_rect(Rect2(width - 95, -25, 120, 120), width).position
		panel.add_child(c)
		info.close = c
	return info

## Sizes the panel to its content, centres it and plays the pop-in.
static func finish_popup(info: Dictionary, bottom_pad := 70.0) -> void:
	var panel: Control = info.panel
	var body: VBoxContainer = info.body
	var h := body.get_combined_minimum_size().y
	body.size.y = h
	panel.size.y = body.position.y + h + bottom_pad
	var frame: Control = info.frame
	if frame is NinePatchRect:
		var t: Texture2D = frame.texture
		var vis: Array = _layout().popup.panel_visible
		frame.size = panel.size / frame.scale.x + Vector2(t.get_width() - float(vis[2]), t.get_height() - float(vis[3]))
	else:
		frame.size = panel.size
	panel.position = (Vector2(1080, 1920) - panel.size) / 2 + Vector2(0, 40)
	panel.pivot_offset = panel.size / 2
	panel.scale = Vector2(0.7, 0.7)
	panel.modulate.a = 0.0
	var tw := panel.create_tween().set_parallel()
	tw.tween_property(panel, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(panel, "modulate:a", 1.0, 0.15)

## A centred row inside a popup body.
static func row(children: Array, height: float, gap := 24.0) -> HBoxContainer:
	var h := HBoxContainer.new()
	if Lang.is_rtl():
		h.layout_direction = Control.LAYOUT_DIRECTION_RTL
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", int(gap))
	h.custom_minimum_size = Vector2(0, height)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in children:
		h.add_child(c)
	return h

## A body line of text (word-wrapped to the popup width).
static func text_block(text: String, size := 56, color := BROWN) -> Label:
	var l := label(text, size, color, CREAM, 4)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(700, 0)
	return l

## A pill button wrapped so a VBox keeps its fixed size and centres it.
static func centered(c: Control) -> CenterContainer:
	var cc := CenterContainer.new()
	cc.custom_minimum_size = Vector2(0, c.custom_minimum_size.y)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.add_child(c)
	return cc
