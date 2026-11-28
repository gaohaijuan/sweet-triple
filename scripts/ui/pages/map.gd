extends Control
## Level map (mockup M5_B): a winding cream road through one landscape per
## chapter of ten levels, scrolled to the current level. The tenth level of a
## chapter is a chest. Tapping an unlocked node opens the level start popup.

const Kit = preload("res://scripts/ui/kit.gd")
const Lang = preload("res://scripts/core/lang.gd")
const Common = preload("res://scripts/ui/pages/_common.gd")
const PER := 10
const BLOCK := 2300.0       # height of one chapter's landscape
const FIRST := 270.0        # first node of a chapter, above the chapter's bottom
const FADE := 260.0         # landscapes overlap and blend over this height
const STEP := 192.0         # vertical distance between levels
const TOP_PAD := 230.0      # room under the fixed header
const BOTTOM_PAD := 240.0   # room above the fixed bottom bar
## Horizontal zigzag of the ten nodes in a chapter (from the mockup).
const XS := [497, 275, 518, 351, 639, 544, 752, 551, 300, 520]

var app
var scroll: ScrollContainer
var height := 0.0
var chapters := 1
var map_origin := 0.0
var history_height := 0.0

func setup(owner_app, _args: Dictionary) -> void:
	app = owner_app
	var bg := ColorRect.new()
	bg.color = Color("#9CCB5A")
	bg.position = Kit.screen_rect().position
	bg.size = Kit.screen_rect().size
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var n: int = app.levels.size()
	chapters = ceili(n / float(PER))
	height = chapters * BLOCK + TOP_PAD + BOTTOM_PAD
	var current: int = _current_index()
	var viewport_height: float = Kit.screen_rect().size.y
	# Keep the map's original physical top/bottom: never add empty space to
	# centre an endpoint. Between them, the current centred screen is the
	# furthest allowed future view. Native bounds also constrain inertia.
	var natural_end := maxf(0.0, height - viewport_height)
	if current == 0:
		map_origin = natural_end
	elif current == n - 1:
		map_origin = 0.0
	else:
		map_origin = clampf(_original_node_y(current) - viewport_height / 2.0, 0.0, natural_end)
	history_height = natural_end - map_origin
	scroll = ScrollContainer.new()
	scroll.position = Kit.screen_rect().position
	scroll.size = Kit.screen_rect().size
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.scroll_deadzone = 12
	add_child(scroll)
	var content := Control.new()
	content.custom_minimum_size = Vector2(1080, height - map_origin)
	content.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll.add_child(content)
	_landscapes(content)
	var points: Array[Vector2] = []
	for i in n:
		points.append(_node_pos(i))
	_road(content, points)
	for i in n:
		# Desktop unlock-all previews must not reveal or open future levels.
		var state := "done" if i < current else ("current" if i == current else "locked")
		_node(content, i, points[i], state)
	_header()
	_bottom_bar()
	await get_tree().process_frame
	scroll.scroll_vertical = 0


func _current_index() -> int:
	return clampi(int(app.profile.data.unlocked) - 1, 0, app.levels.size() - 1)


func _original_node_y(i: int) -> float:
	return height - BOTTOM_PAD - (i / PER) * BLOCK - FIRST - (i % PER) * STEP


## Chapter c spans [top, top + BLOCK); chapter 0 is at the bottom.
func _block_top(c: int) -> float:
	return height - BOTTOM_PAD - (c + 1) * BLOCK - map_origin

func _node_pos(i: int) -> Vector2:
	var j := i % PER
	var y := _original_node_y(i) - map_origin
	return Vector2(XS[j], y)

func _landscapes(content: Control) -> void:
	var t := Kit.tex("map_bg")
	if t == null:
		return
	# The art has a transparent rim; show only its painted frame.
	var frame := AtlasTexture.new()
	frame.atlas = t
	frame.region = Rect2(27, 81, 1279, 3837)
	var fade := preload("res://shaders/fade_bottom.gdshader")
	for c in chapters:
		var top := _block_top(c)
		var bottom := top + BLOCK
		if c == chapters - 1:
			top = -map_origin
		var r := TextureRect.new()
		if c == 0:
			bottom = height - map_origin
		else:
			# Reach down over the chapter below and fade into it.
			bottom += FADE
			var m := ShaderMaterial.new()
			m.shader = fade
			m.set_shader_parameter("h", bottom - top)
			m.set_shader_parameter("fade", FADE)
			r.material = m
		r.texture = frame
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		r.position = Vector2(0, top)
		r.size = Vector2(1080, bottom - top)
		r.clip_contents = true
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(r)

## The road: the path art's centre strip tiled along a smooth curve.
func _road(content: Control, points: Array[Vector2]) -> void:
	var curve := Curve2D.new()
	for k in points.size():
		var p := points[k]
		var prev := points[maxi(k - 1, 0)]
		var next := points[mini(k + 1, points.size() - 1)]
		# Leave each node sideways so the road swings in wide S-bends.
		var dir := signf(next.x - prev.x)
		if dir == 0.0:
			dir = 1.0
		var tangent := Vector2(dir * 150.0, -40.0)
		curve.add_point(p, -tangent, tangent)
	var line := Line2D.new()
	line.points = curve.tessellate(5, 3)
	line.width = 92
	line.joint_mode = Line2D.LINE_JOINT_ROUND
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	var t := Kit.tex("map_path")
	if t:
		var img := t.get_image()
		if img.is_compressed():
			img.decompress()
		line.texture = ImageTexture.create_from_image(img.get_region(Rect2i(205, 2, 102, 54)))
		line.texture_mode = Line2D.LINE_TEXTURE_TILE
		line.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	else:
		line.default_color = Color("#FFF1DC")
	content.add_child(line)

func _node(content: Control, i: int, p: Vector2, state: String) -> void:
	var chest := i % PER == PER - 1
	var art: String
	var sz: Vector2
	if chest:
		art = "chest_open" if state == "done" else "chest_closed"
		sz = Vector2(227, 268) if state == "done" else Vector2(230, 192)
	else:
		art = {"done": "node_done", "open": "node_done", "current": "node_current", "locked": "node_locked"}[state]
		sz = {"done": Vector2(186, 150), "open": Vector2(186, 150), "current": Vector2(217, 173), "locked": Vector2(166, 128)}[state]
	var rect := Rect2(p - sz / 2, sz)
	if chest and state == "done":
		# The open chest's base ends 40 px above its art's bottom (of 300):
		# set it on the number plate like the shut chest.
		rect.position.y -= 18
	if state == "current":
		var glow := Kit.picture("glow_rays", Vector2(520, 520))
		glow.position = p - glow.size / 2 + Vector2(0, -30)
		glow.pivot_offset = glow.size / 2
		glow.modulate.a = 0.75
		content.add_child(glow)
		glow.create_tween().set_loops().tween_property(glow, "rotation", TAU, 14.0).from(0.0)
	var b := Kit.art_button(content, art, rect, "锁" if state == "locked" else "", {"done": Color("#26A69A"), "open": Color("#80CBC4"), "current": Color("#F0508A"), "locked": Color("#9E9E9E")}[state])
	b.set_meta("level_index", i)
	b.set_meta("level_state", state)
	b.mouse_filter = Control.MOUSE_FILTER_PASS
	if state != "locked":
		var idx := i
		b.pressed.connect(func():
			if idx <= _current_index():
				app.popups.level_start(idx))
	var num := str(i + 1)
	if chest:
		# Open or shut, the chest's number sits on the same small plate on
		# the path under it (the open chest's art no longer carries one).
		Kit.nine(content, "tag_plate", Rect2(p.x - 62, p.y + 70, 124, 56), [42, 14, 43, 14], Color("#FFF4DE"), 56.0 / 79.0)
		Kit.text_at(content, num, Rect2(p.x - 62, p.y + 72, 124, 50), 40, Kit.BROWN)
	elif state != "locked":
		var outline := Color("#B2133A") if state == "current" else Color("#047363")
		# Raised 0.06 (sweet-update-30: the digits' ink sat ~10% low on the disc
		# face); 54 for two digits so they clear the face's rim (producer 2026-11-12),
		# which left them 7-8 px high: lowered 0.04 (sweet-update-33)
		var ty := 0.18 if state == "current" else 0.20
		Kit.text_at(b, num, Rect2(sz.x * 0.2, sz.y * ty, sz.x * 0.6, sz.y * 0.48), 62 if num.length() < 2 else 54, Color.WHITE, outline, 9)
	# No cupcake flag on the current node (producer 2026-11-12): its pink
	# disc and the glow already mark it.
	if state == "done" and not chest:
		var stars := int(app.profile.data.stars.get(str(i + 1), 0))
		var s := 56.0
		for k in stars:
			var star := Kit.picture("map_star_small", Vector2(s, s), "★", Color("#FFC233"))
			star.position = Vector2(p.x - stars * s * 0.5 + k * s, p.y + 62)
			content.add_child(star)
		# Producer 2026-11-09: a three-star win leaves a chest on the stars;
		# tapping the stars (or the chest) opens it once.
		if app.profile.perfect_chest_ready(i + 1):
			var idx := i
			var cb := Kit.art_button(content, "chest_small", Rect2(p.x + 84, p.y + 18, 86, 86), "箱")
			cb.mouse_filter = Control.MOUSE_FILTER_PASS
			cb.pivot_offset = cb.size / 2
			cb.create_tween().set_loops().tween_property(cb, "rotation", 0.1, 0.18).from(-0.1).set_trans(Tween.TRANS_SINE)
			var hit := Button.new()
			hit.flat = true
			hit.mouse_filter = Control.MOUSE_FILTER_PASS
			hit.position = Vector2(p.x - stars * s * 0.5, p.y + 50)
			hit.size = Vector2(stars * s, s + 20)
			content.add_child(hit)
			var claim := func():
				app.popups.perfect_chest(idx, func():
					cb.queue_free()
					hit.queue_free())
			cb.pressed.connect(claim)
			hit.pressed.connect(claim)
	var tag: String = app.difficulty(i)
	if tag != "normal" and state != "locked" and state != "done":
		# Pressed onto the top of its node's disc, centred over it (producer
		# 2026-11-12 and 2026-11-15); 1.35x the first cut (audit-4: words
		# 12-15 px tall).
		var tr := Rect2(p.x - 101, rect.position.y - 101 + 34, 202, 101)
		tr.position.x = clampf(tr.position.x, 16, 1064 - tr.size.x)
		Kit.art(content, "tag_hard" if tag == "hard" else "tag_super", tr, "", Color("#E53935") if tag == "hard" else Color("#8E24AA"))
		# The plate's face is (20, 35)-(182, 81) here: words 4 px higher than
		# before and narrowed by the 7 px outline (sweet-update-33)
		var words := Kit.text_at(content, "困难" if tag == "hard" else "超难", Rect2(tr.position.x + 30, tr.position.y + 30, 142, 42), 42, Kit.CREAM, Color("#8E1E25"), 7)
		Kit.shrink_to_fit(words, 142.0 - 14.0)
		# The long en/ja/ko "super" words shrink, and the smaller ink then
		# sits 5-7 px high in the box (sweet-update-34).
		if tag != "hard" and not Lang.is_zh():
			words.position.y += {"ja": 7.0}.get(Lang.code, 5.0)

func _header() -> void:
	var top := Kit.band(self, 0.0)
	# Header rects include their screen-band or native capsule offset once.
	top.position.y = 0.0
	var back := Kit.back_button(top, Kit.header_rect(Rect2(14, 25, 141, 141)))
	back.pressed.connect(func(): app.goto("home"))
	# No chapter titles: the map shows only the level path (producer, 2026-11-10).
	# Same pill as the shop and the candy house (the smaller one left a
	# five-digit balance touching the "+").
	# WeChat: larger, at the top centre, clear of the menu capsule.
	var capsule: bool = app.build_on("capsule")
	var pill := Kit.flow_rect(Kit.header_rect(Rect2(385, 52, 310, 105) if capsule else Rect2(792, 40, 272, 92)))
	var wallet_scale := 1.2 if capsule else 1.0
	# Preserve the original artwork, digits and plus as one centred group.
	# A very narrow native row keeps the full-size wallet just below it.
	if Kit.native_header_active and pill.get_center().x + pill.size.x * wallet_scale / 2.0 > Kit.native_capsule_left - 12.0:
		pill.position.y += 120.0
	var wallet := Control.new()
	wallet.position = pill.position
	wallet.size = pill.size
	wallet.pivot_offset = wallet.size / 2.0
	wallet.scale = Vector2(wallet_scale, wallet_scale)
	wallet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(wallet)
	var local_pill := Rect2(Vector2.ZERO, pill.size)
	Kit.art(wallet, "coin_pill", local_pill)
	var fs := 48 if capsule else 42
	var coins := Kit.text_at(wallet, str(app.profile.data.coins), Kit.pill_text_rect("coin_pill", local_pill), fs, Kit.BROWN)
	var hit := Kit.hit_area(wallet, local_pill)
	hit.pressed.connect(func(): app.open_shop("coins"))
	app.wallet_changed.connect(func():
		if is_instance_valid(coins):
			Kit.set_fit(coins, str(app.profile.data.coins), fs))

func _bottom_bar() -> void:
	var bottom := Kit.band(self, 1.0)
	# The original 1000x187 art fits this rect by height. Its cream face is
	# centred 80 canvas units below the rect's top, above the lower gold rim.
	var r := Rect2(53, 1682, 994, 172)
	Kit.art(bottom, "map_bottom_bar", r, "", Color("#FFF4DE"))
	var mid := r.position.y + 80
	Kit.art(bottom, "star", Rect2(176, mid - 52, 110, 104), "★", Color("#FFC233"))
	var pr: Vector2i = app.profile.chest_progress()
	var ready := pr.x >= pr.y
	Kit.text_at(bottom, "%d/%d" % [mini(pr.x, pr.y), pr.y], Rect2(300, mid - 56, 480, 100), 80, Kit.BROWN)
	var chest := Kit.art_button(bottom, "chest_closed", Rect2(790, mid - 55, 148, 110), "箱")
	chest.pressed.connect(func(): app.popups.star_chest())
	if ready:
		chest.create_tween().set_loops().tween_property(chest, "rotation", 0.08, 0.15).from(-0.08).set_trans(Tween.TRANS_SINE)
	var hit := Kit.hit_area(bottom, r)
	hit.pressed.connect(func(): app.popups.star_chest())
	bottom.move_child(chest, bottom.get_child_count() - 1)
