extends Control
## Home (mockup M3_B): wallet, logo, current level, the big play button,
## the starter gift and four entries. Rects are measured from the mockup.

const Kit = preload("res://scripts/ui/kit.gd")
const Common = preload("res://scripts/ui/pages/_common.gd")
const CurrencyBar = preload("res://scripts/ui/currency_bar.gd")

var app
var chest_label: Label
var chest_fill: Control
var checkin_dot: Control
var top_band: Control
var bottom_band: Control

var _mt := 0
func _mark(what: String) -> void:
	if OS.has_feature("qa"):
		print("HOMEMARK %s %d" % [what, (Time.get_ticks_usec() - _mt) / 1000])
	_mt = Time.get_ticks_usec()

func setup(owner_app, _args: Dictionary) -> void:
	_mt = Time.get_ticks_usec()
	app = owner_app
	Common.background(self, "home_bg")
	# Tall screens: the wallet row and the entries go to the screen edges.
	var top := Kit.band(self, 0.0)
	var mid := Kit.band(self, 0.4)
	var low := Kit.band(self, 0.6)
	var bottom := Kit.band(self, 1.0)
	top_band = top
	bottom_band = bottom
	var bar := Control.new()
	bar.set_script(CurrencyBar)
	top.add_child(bar)
	top.position.y = Kit.header_shift(108.5)
	bar.setup(app, true, true, Vector2(473, 54))
	_mark("bg+bands+bar")
	var gear := Kit.art_button(top, "button_settings", Rect2(894, 37, 150, 143), "设")
	gear.pressed.connect(func(): app.popups.settings())
	var logo_rect := Rect2(92, 239, 902, 543)
	if OS.has_feature("cn") or app.build_on("zh_only"):
		Kit.art(mid, "logo", logo_rect)
		if not Kit.tex("logo"):
			Common.logo(mid, Vector2(540, 510), 860)
	else:
		var logo := TextureRect.new()
		logo.name = "HomeLogo"
		logo.texture = preload("res://assets/ui/logo.png") if Kit.Lang.code in ["zh", "zh_TW"] else preload("res://assets/ui/logo_en.png")
		logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		logo.position = logo_rect.position
		logo.size = logo_rect.size
		mid.add_child(logo)
		_mark("gear+logo")
	Kit.nine(mid, "level_plaque", Rect2(302, 792, 473, 150), [185, 55, 185, 55], Color("#FFF4DE"), 150.0 / 228.0)
	# Centred between the plaque's two wheat sprigs (x 377 and 706), on its face.
	# level_plaque face y 37-192 of 228 (measured), drawn at 150/228.
	_mark("nine plaque")
	Kit.trace = OS.has_feature("qa")
	Kit.caption(mid, tr("第 %d 关") % (app.current_level_index() + 1), Rect2(386, 816, 311, 102), 64, Kit.BROWN).set_meta("face_src", "measured:level_plaque")
	Kit.caption(mid, "Level 77", Rect2(386, 816, 311, 102), 64, Kit.BROWN).queue_free()
	Kit.caption(mid, tr("第 %d 关") % 88, Rect2(386, 816, 311, 102), 64, Kit.BROWN).queue_free()
	Kit.trace = false
	_mark("plaque+level")
	var play := Kit.art_button(low, "button_play", Rect2(90, 1209, 900, 233), "开始游戏")
	play.pressed.connect(func(): app.popups.level_start(app.current_level_index()))
	_mark("play button")
	# The pink face between the rim and the bottom lip (art y 10-186, drawn 5 lower).
	var pt := Kit.art_caption(play, "button_play", Rect2(Vector2.ZERO, play.size), "button_play", "开始游戏", 108, Kit.CREAM, Kit.OUTLINE, 14)
	pt.add_theme_color_override("font_shadow_color", Color(0.45, 0.08, 0.2, 0.55))
	pt.add_theme_constant_override("shadow_offset_y", 6)
	_mark("play caption")
	var entries := [
		["home_icon_shop", "商店", "店", Rect2(34, 1516, 248, 243), func(): app.goto("shop")],
		["home_icon_checkin", "签到", "签", Rect2(296, 1516, 244, 243), func(): app.popups.checkin()],
		["home_icon_map", "选关", "图", Rect2(557, 1516, 245, 243), func(): app.goto("map")],
		["home_icon_house", "糖果屋", "屋", Rect2(808, 1516, 244, 243), func(): app.goto("house")],
	]
	var tabs: Array[Label] = []
	for e in entries:
		var r := Kit.flow_rect(e[3])
		var b := Kit.art_button(bottom, e[0], r, e[2])
		b.pressed.connect(e[4])
		tabs.append(Kit.text_at(bottom, e[1], Rect2(r.position.x, 1756, r.size.x, 72), 60, Kit.BROWN, Kit.CREAM, 8))
	Kit.same_size(tabs)
	_mark("tabs")
	checkin_dot = Kit.art(bottom, "dot_red", Kit.flow_rect(Rect2(460, 1521, 51, 55)), "", Color("#E5484D"))
	# Star chest on the right, mirroring the starter gift (swapped with the
	# candy house, producer 2026-11-10): icon, progress bar, caption plate.
	var chest := Kit.art_button(mid, "home_icon_chest", Rect2(803, 752, 244, 243), "箱")
	chest.pressed.connect(func(): app.popups.star_chest())
	Kit.nine(mid, "chest_progress_bg", Rect2(835, 906, 180, 48), [29, 10, 30, 10])
	chest_fill = Kit.nine(mid, "chest_progress_fill", Rect2(835, 906, 180, 48), [29, 10, 30, 10], Color("#7CC84A"))
	# chest_progress_bg face y 8-49 of 54, nine-sliced into 48.
	chest_label = Kit.caption(mid, "0/0", Rect2(852, 914, 146, 35), 34, Kit.BROWN, Kit.CREAM, 8)
	chest_label.set_meta("face_src", "measured:chest_progress_bg")
	Kit.nine(mid, "tag_plate", Rect2(830, 985, 190, 67), [42, 14, 43, 14])
	Kit.text_at(mid, "宝箱", Rect2(846, 994, 158, 48), 38, Kit.BROWN)
	_mark("chest")
	var now: int = app.now()
	if not app.profile.start_offers(now).is_empty():
		app.save()
	# One pack spot on the left (producer, 2026-11-10): the ¥0.1 limited pack
	# while it runs, then the 1折 pack once it is bought or over. Icons come
	# from icon_pack_<id> when sliced, else the older gift art.
	var shown := "limited" if app.profile.iap_available("limited", now) else ("starter" if app.profile.iap_available("starter", now) else "")
	_mark("offers state")
	if shown != "":
		var pk: Dictionary = app.profile.iap(shown)
		var art := "starter_gift" if shown == "starter" else "chest_small"
		# Play sets the price, so the limited pack's burst comes blank and
		# the price is written in; the older art had one painted on.
		var blank := shown == "limited" and Kit.tex("icon_pack_limited_blank") != null
		if blank:
			art = "icon_pack_limited_blank"
		var own_art := blank
		if not own_art:
			art = "starter_gift" if shown == "starter" else "chest_small"
		var gift := Kit.art_button(mid, art, Rect2(27, 760, 256, 236), "礼包", Color("#F5B82E"))
		_mark("gift button")
		if blank and app.iap.can_buy(shown):
			Kit.price_on(gift.get_child(0), art, Kit.price_text(pk))
			_mark("price")
		gift.pressed.connect(func():
			if app.uses_unified_shop():
				app.open_shop("coins", shown)
			else:
				app.popups.offer(shown))
		gift.pivot_offset = gift.size / 2
		var bob := gift.create_tween().set_loops()
		bob.tween_property(gift, "scale", Vector2(1.05, 1.05), 0.6).set_trans(Tween.TRANS_SINE)
		bob.tween_property(gift, "scale", Vector2.ONE, 0.6).set_trans(Tween.TRANS_SINE)
		# Name and time left ride on the icon (children of the button), so they
		# bob with it. Set A icons draw 236 x 201 from y 17 inside the button,
		# with a blank cream plate (x 26-207, centre y 196) for the name, in
		# the same brown as the other home plates; the older gift art had its
		# plate at x 38-218, centre y 180.
		# On the art's own blank name plate (layout.json faces "<art>:name").
		Kit.art_caption(gift, art, Rect2(Vector2.ZERO, gift.size), art + ":name", String(pk.get("name", "礼包")), 37 if own_art else 40, Kit.BROWN, Color.TRANSPARENT, 0, Vector2(10, 2))
		if pk.has("days"):
			if Kit.tex("badge_timer"):
				# The red alarm-clock plate from the offer popup, small, under
				# the icon; the words sit in its blank (measured on the art).
				Kit.art(gift, "badge_timer", Rect2(-2, 212, 240, 90))
				Kit.art_caption(gift, "badge_timer", Rect2(-2, 212, 240, 90), "badge_timer:bar", app.popups.offer_time_left(shown, true), 28, Kit.CREAM, Color("#8E1E12"), 6, Vector2(12, 4))
			else:
				Kit.nine(gift, "tag_plate", Rect2(43, 225, 172, 67), [42, 14, 43, 14])
				Kit.caption(gift, app.popups.offer_time_left(shown, true), Rect2(57, 234, 144, 48), 34, Kit.BROWN).set_meta("face_src", "measured:tag_plate")
		# The age question goes first; the pack's first showing waits for a later visit.
		if shown == "limited" and app.iap.can_buy(shown) and not app.age_question_due() and app.profile.offer_first_show("limited"):
			app.save()
			get_tree().create_timer(0.6).timeout.connect(func():
				if is_inside_tree() and app.popups.open.is_empty():
					app.popups.offer("limited"))
	app.wallet_changed.connect(_refresh)
	_mark("gift rest")
	if app.age_question_due():
		app.ask_age.call_deferred()
	fit_android_bands()
	_mark("age+fit")
	_refresh()
	_mark("refresh")

func fit_android_bands() -> void:
	Kit.fit_android_band(top_band, Rect2(46, 37, 998, 171), Kit.band_shift(0.0), -INF, 239.0 + Kit.band_shift(0.4))
	Kit.fit_android_band(bottom_band, Kit.flow_rect(Rect2(34, 1516, 1018, 312)), Kit.band_shift(1.0), 1442.0 + Kit.band_shift(0.6))

func _refresh() -> void:
	if not is_instance_valid(chest_label):
		return
	var p: Vector2i = app.profile.chest_progress()
	Kit.set_number(chest_label, "%d/%d" % [mini(p.x, p.y), p.y])
	# Fill keeps its rounded ends: the narrowest width is the two end caps.
	var k: float = clampf(float(p.x) / maxf(1.0, float(p.y)), 0.0, 1.0)
	chest_fill.visible = k > 0.0
	chest_fill.size.x = lerpf(60.0, 180.0, k)
	checkin_dot.visible = app.profile.checkin_today(app.now()) >= 0
