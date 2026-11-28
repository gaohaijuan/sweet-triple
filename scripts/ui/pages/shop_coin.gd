extends Control
## Coin-only shop. Reuses the original game's profile, save, audio and routes.
## All artwork and text below belong exclusively to this page.

const Kit = preload("res://scripts/ui/kit.gd")
const Lang = preload("res://scripts/core/lang.gd")
const Art = preload("res://scripts/game/art.gd")
const TEXT_PRIMARY := Color("#4A1D08")
const TEXT_SECONDARY := Color("#603014")
const TEXT_STATUS := Color("#7A2A43")
const TEXT_PRICE := Color("#572504")
const TEXT_OUTLINE := Color("#FFF2CD")
const BUY_FONT_SIZE := 35
# The last two painted buttons sit slightly above their row's regular grid.
const BUY_Y_OFFSETS := {"extra_slot": -4.5, "magnet": -6.0}
const ROWS := [
	["undo", "撤回", "撤回上次未消除的拿取", 544.0],
	["move_out", "移出", "将最多三个甜点暂存", 735.0],
	["shuffle", "洗牌", "重新排列场上的甜点", 924.0],
	["extra_slot", "多一格", "本局托盘总格数增至八格", 1114.0],
	["magnet", "磁铁", "吸取三个同类甜点消除", 1305.0],
]
const PAGE_WIDTH := 941.0
const PANEL_HEIGHT := 1050.0
const HEADER_TITLE_Y := 122.0
const CARD_TOPS := [450.0, 640.0, 830.0, 1020.0, 1210.0]


var app
var canvas: Control
var balance: Label
var rows: Dictionary = {}

func setup(owner_app, args: Dictionary) -> void:
	app = owner_app
	# The shop is painted as eight opaque strips. Keep its controls proportional
	# and extend only the original backdrop between cards on taller screens.
	var k := 1080.0 / PAGE_WIDTH
	canvas = Control.new()
	canvas.size = Vector2(PAGE_WIDTH, Kit.screen_rect().size.y / k)
	canvas.scale = Vector2(k, k)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(canvas)
	var screen := Kit.screen_rect()
	var header_top := Kit.header_shift(HEADER_TITLE_Y * k) / k
	var wallet_top := header_top + 245.0
	var panel_top := wallet_top + 150.0
	var footer_top := maxf(panel_top + PANEL_HEIGHT, screen.end.y / k - 227.0)
	var panel_height := footer_top - panel_top
	var row_gap := maxf(0.0, (panel_height - PANEL_HEIGHT) / 4.0)
	var top_fill := header_top - screen.position.y / k
	if top_fill > 0.0:
		# Mirror the original small sky/awning strip; do not stretch a pixel
		# row into bars or resize the painted title.
		_region("header", Rect2(0, 0, PAGE_WIDTH, minf(245.0, top_fill + 4.0)), Rect2(0, screen.position.y / k, PAGE_WIDTH, top_fill + 4.0), true)
	_region("header", Rect2(0, 0, PAGE_WIDTH, 245), Rect2(0, header_top, PAGE_WIDTH, 245))
	_region("wallet", Rect2(0, 0, PAGE_WIDTH, 150), Rect2(0, wallet_top, PAGE_WIDTH, 150))
	var centers: Array[float] = []
	for i in ROWS.size():
		var card_top := panel_top + 55.0 + i * (190.0 + row_gap)
		if i > 0 and row_gap > 0.0:
			var gap_top := card_top - row_gap
			var previous := "row_%d" % i
			var edge_y := 244.0 if i == 1 else 189.0
			# Extend only the blank backing and straight outer rails between
			# complete original card strips; their rounded corners stay intact.
			_region("row_1", Rect2(450, 41, 12, 12), Rect2(70, gap_top, 804, row_gap))
			_region(previous, Rect2(0, edge_y, 70, 1), Rect2(0, gap_top, 70, row_gap))
			_region(previous, Rect2(874, edge_y, 67, 1), Rect2(874, gap_top, 67, row_gap))
		var source_height := 245.0 if i == 0 else (235.0 if i == 4 else 190.0)
		var strip_top := panel_top if i == 0 else card_top
		_region("row_%d" % (i + 1), Rect2(0, 0, PAGE_WIDTH, source_height), Rect2(0, strip_top, PAGE_WIDTH, source_height))
		centers.append(float(ROWS[i][3]) + card_top - float(CARD_TOPS[i]))
	_region("footer", Rect2(0, 0, PAGE_WIDTH, 227), Rect2(0, footer_top, PAGE_WIDTH, 227))
	var back_rect := Rect2(16, 27, 100, 104)
	back_rect.position.y += Kit.header_shift(back_rect.get_center().y * k) / k
	if Lang.is_rtl():
		var back := Kit.back_button(canvas, back_rect, PAGE_WIDTH)
		back.pressed.connect(func():
			app.sound.play("tap")
			app.goto(String(args.get("back", "home"))))
	else:
		Kit.art(canvas, "button_back", back_rect)
		_hit(back_rect, func(): app.goto(String(args.get("back", "home"))))
	var title_label := _label("商店", Rect2(322, 82 + header_top, 300, 80), 64, Kit.CREAM, true, Kit.OUTLINE)
	title_label.add_theme_constant_override("outline_size", 4)
	# The bundled CJK font raises this label above its requested 80px height.
	# Centre the actual label box, not the smaller requested rectangle.
	title_label.size.y = maxf(80.0, title_label.get_combined_minimum_size().y)
	title_label.position.y = HEADER_TITLE_Y + header_top - title_label.size.y / 2.0
	var wallet_shift := wallet_top - 245.0
	_label("我的金币", Rect2(205, 294 + wallet_shift, 220, 52), 40)
	Kit.art(canvas, "coin_small", Rect2(438, 280 + wallet_shift, 78, 80))
	balance = _label("", Rect2(530, 289 + wallet_shift, 188, 60), 44)
	balance.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	for i in ROWS.size():
		_add_row(ROWS[i], centers[i])
	# Footer words and touch targets move together with their original artwork.
	var footer_shift := footer_top - 1445.0
	_label("每日签到", Rect2(158, 1490 + footer_shift, 280, 86), 40)
	_label("闯关赚金币", Rect2(498, 1490 + footer_shift, 284, 86), 40, Color.WHITE, true, TEXT_PRIMARY)
	_hit(Rect2(147, 1484 + footer_shift, 303, 99), func(): app.popups.checkin())
	_hit(Rect2(488, 1484 + footer_shift, 304, 99), func(): app.goto("map"))
	app.wallet_changed.connect(_refresh)
	_refresh()

func _region(source_name: String, source: Rect2, target: Rect2, flip := false, mirror := false) -> void:
	var atlas := AtlasTexture.new()
	atlas.atlas = load("res://assets/ui/coin_shop/%s.png" % source_name)
	atlas.region = source
	atlas.filter_clip = true
	var image := TextureRect.new()
	image.texture = atlas
	image.flip_v = flip
	image.flip_h = mirror
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_SCALE
	# Adjacent atlas strips can land between device pixels after scaling.
	# Bleed the painted backdrop by one source unit at each vertical edge;
	# labels, card centres and touch targets keep their exact layout.
	var bleed := 0.0 if flip else 1.0
	image.position = target.position - Vector2(0, bleed)
	image.size = target.size + Vector2(0, bleed * 2.0)
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(image)

func _label(value: String, rect: Rect2, font_size: int, color := TEXT_PRIMARY, outline := false, outline_color := TEXT_OUTLINE) -> Label:
	var label := Kit.label(value, font_size, color, outline_color if outline else Color.TRANSPARENT, 2 if outline else 0)
	label.add_theme_font_override("font", Art.font)
	label.position = rect.position
	if Lang.code in Lang.COMPLEX_SCRIPTS:
		label.clip_text = true
		Kit.shrink_to_fit(label, rect.size.x, rect.size.y)
	label.size = rect.size
	canvas.add_child(label)
	return label

func _hit(rect: Rect2, action: Callable) -> Button:
	var button := Kit.hit_area(canvas, rect)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	button.pressed.connect(func():
		app.sound.play("tap")
		action.call())
	return button

func _mirror(rect: Rect2, mirror: bool) -> Rect2:
	return Kit.flow_rect(rect, PAGE_WIDTH) if mirror else rect

func _add_row(definition: Array, center: float, mirror := false) -> void:
	var kind: String = definition[0]
	Kit.art(canvas, "icon_" + kind, _mirror(Rect2(116, center - 61, 124, 124), mirror))
	var name_label := _label(definition[1], _mirror(Rect2(275, center - 74, 290, 50), mirror), 39)
	name_label.horizontal_alignment = Kit.leading_alignment() if mirror else HORIZONTAL_ALIGNMENT_LEFT
	var description := _label(definition[2], _mirror(Rect2(275, center - 22, 312, 38), mirror), 25, TEXT_SECONDARY)
	description.horizontal_alignment = Kit.leading_alignment() if mirror else HORIZONTAL_ALIGNMENT_LEFT
	Kit.set_fit(description, tr(definition[2]), 25)
	var count := _label("", Rect2(275, center + 26, 312, 44), 30, TEXT_STATUS)
	var deficit := _label("", _mirror(Rect2(275, center + 26, 312, 44), mirror), 30, TEXT_STATUS)
	deficit.horizontal_alignment = Kit.leading_alignment() if mirror else HORIZONTAL_ALIGNMENT_LEFT
	var price: int = int(app.economy.booster_price[kind])
	var price_text: String = tr("%d 金币") % price
	# Coin and price sit together, centred over the buy button in the strip
	# between the card's top edge and the button.
	var price_width: float = Art.font.get_string_size(price_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 36).x
	var coin_left: float = 717.0 - (48.0 + price_width) / 2.0
	Kit.art(canvas, "coin_small", _mirror(Rect2(coin_left, center - 71, 38, 39), mirror))
	var price_label := _label(price_text, _mirror(Rect2(coin_left + 48, center - 76, price_width + 2, 48), mirror), 36, TEXT_PRICE)
	price_label.horizontal_alignment = Kit.leading_alignment() if mirror else HORIZONTAL_ALIGNMENT_LEFT
	var button_y: float = center - 20.0 + float(BUY_Y_OFFSETS.get(kind, 0.0))
	var button_rect := _mirror(Rect2(603, button_y, 232, 84), mirror)
	var muted := Panel.new()
	muted.position = button_rect.position
	muted.size = button_rect.size
	muted.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#fff8e5bb")
	style.set_corner_radius_all(42)
	muted.add_theme_stylebox_override("panel", style)
	canvas.add_child(muted)
	var action_label := _label("", _mirror(Rect2(610, button_y, 216, 84), mirror), BUY_FONT_SIZE, Color.WHITE, true, TEXT_PRIMARY)
	# Slight simulated weight on the existing font; no replacement font asset.
	var buy_font := FontVariation.new()
	buy_font.base_font = Art.font
	buy_font.variation_embolden = 0.5
	action_label.add_theme_font_override("font", buy_font)
	var buy := _hit(button_rect, _buy.bind(kind))
	if mirror or app.uses_unified_shop():
		buy.name = "Booster_" + kind
	rows[kind] = {"center": center, "mirror": mirror, "count": count, "deficit": deficit, "muted": muted, "action": action_label}

func _refresh() -> void:
	Kit.set_fit(balance, str(int(app.profile.data.coins)), 44)
	for kind in rows:
		var row: Dictionary = rows[kind]
		var center: float = row.center
		var price: int = int(app.economy.booster_price[kind])
		var enough: bool = int(app.profile.data.coins) >= price
		var count: Label = row.count
		var count_rect := _mirror(Rect2(275, center + 26, 312, 44) if enough else Rect2(423, center - 72, 164, 44), row.mirror)
		count.position = count_rect.position
		count.size = count_rect.size
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if enough != bool(row.mirror) else HORIZONTAL_ALIGNMENT_RIGHT
		Kit.set_fit(count, tr("已拥有 %d 个") % app.profile.booster_count(kind), 30)
		row.deficit.visible = not enough
		row.deficit.text = tr("还差 %d 金币") % maxi(0, price - int(app.profile.data.coins))
		row.muted.visible = not enough
		if app.uses_unified_shop():
			Kit.set_fit(row.action, tr("购买 ×1" if enough else "金币不足"), BUY_FONT_SIZE)
		else:
			row.action.text = "购买 ×1" if enough else "金币不足"

func _buy(kind: String) -> void:
	if not app.profile.buy_booster(kind):
		if app.uses_unified_shop():
			app.open_shop("coins")
		else:
			app.toast("金币不足，可通过通关、签到和宝箱获得")
		return
	app.save()
	app.toast(tr("已购买%s ×1") % tr(str(ROWS.filter(func(row): return row[0] == kind)[0][1])))
