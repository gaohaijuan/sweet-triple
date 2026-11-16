extends Control
## Coin-only shop. Reuses the original game's profile, save, audio and routes.
## All artwork and text below belong exclusively to this page.

const Kit = preload("res://scripts/ui/kit.gd")
const Common = preload("res://scripts/ui/pages/_common.gd")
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
const SLICES := [
	["header", 0.0, 245.0], ["wallet", 245.0, 150.0],
	["row_1", 395.0, 245.0], ["row_2", 640.0, 190.0],
	["row_3", 830.0, 190.0], ["row_4", 1020.0, 190.0],
	["row_5", 1210.0, 235.0], ["footer", 1445.0, 227.0],
]

var app
var canvas: Control
var balance: Label
var rows: Dictionary = {}

func setup(owner_app, _args: Dictionary) -> void:
	app = owner_app
	Common.background(self, "shop_bg")
	canvas = Control.new()
	canvas.size = Vector2(941, 1672)
	canvas.scale = Vector2(1080.0 / 941.0, 1920.0 / 1672.0)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(canvas)
	for slice in SLICES:
		var image := TextureRect.new()
		image.texture = load("res://assets/ui/coin_shop/%s.png" % slice[0])
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_SCALE
		image.position = Vector2(0, float(slice[1]))
		image.size = Vector2(941, float(slice[2]))
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		canvas.add_child(image)
	Kit.art(canvas, "button_back", Rect2(16, 27, 100, 104))
	_hit(Rect2(16, 27, 100, 104), func(): app.goto("home"))
	var title_label := _label("商店", Rect2(322, 82, 300, 80), 64, Kit.CREAM, true, Kit.OUTLINE)
	title_label.add_theme_constant_override("outline_size", 4)
	_label("我的金币", Rect2(205, 294, 220, 52), 40)
	Kit.art(canvas, "coin_small", Rect2(438, 280, 78, 80))
	balance = _label("", Rect2(530, 289, 188, 60), 44)
	balance.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	for definition in ROWS:
		_add_row(definition)
	# Footer words fill their buttons, centred on the painted pill.
	_label("每日签到", Rect2(158, 1490, 280, 86), 40)
	_label("闯关赚金币", Rect2(498, 1490, 284, 86), 40, Color.WHITE, true, TEXT_PRIMARY)
	_hit(Rect2(147, 1484, 303, 99), func(): app.popups.checkin())
	_hit(Rect2(488, 1484, 304, 99), func(): app.goto("map"))
	app.wallet_changed.connect(_refresh)
	_refresh()

func _label(value: String, rect: Rect2, font_size: int, color := TEXT_PRIMARY, outline := false, outline_color := TEXT_OUTLINE) -> Label:
	var label := Kit.label(value, font_size, color, outline_color if outline else Color.TRANSPARENT, 2 if outline else 0)
	label.add_theme_font_override("font", Art.font)
	label.position = rect.position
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

func _add_row(definition: Array) -> void:
	var kind: String = definition[0]
	var center: float = definition[3]
	Kit.art(canvas, "icon_" + kind, Rect2(116, center - 61, 124, 124))
	var name_label := _label(definition[1], Rect2(275, center - 74, 290, 50), 39)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var description := _label(definition[2], Rect2(275, center - 22, 312, 38), 25, TEXT_SECONDARY)
	description.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	Kit.set_fit(description, tr(definition[2]), 25)
	var count := _label("", Rect2(275, center + 26, 312, 44), 30, TEXT_STATUS)
	var deficit := _label("", Rect2(275, center + 26, 312, 44), 30, TEXT_STATUS)
	deficit.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var price: int = int(app.economy.booster_price[kind])
	var price_text: String = tr("%d 金币") % price
	# Coin and price sit together, centred over the buy button in the strip
	# between the card's top edge and the button.
	var price_width: float = Art.font.get_string_size(price_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 36).x
	var coin_left: float = 717.0 - (48.0 + price_width) / 2.0
	Kit.art(canvas, "coin_small", Rect2(coin_left, center - 71, 38, 39))
	var price_label := _label(price_text, Rect2(coin_left + 48, center - 76, price_width + 2, 48), 36, TEXT_PRICE)
	price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var button_y: float = center - 20.0 + float(BUY_Y_OFFSETS.get(kind, 0.0))
	var button_rect := Rect2(603, button_y, 232, 84)
	var muted := Panel.new()
	muted.position = button_rect.position
	muted.size = button_rect.size
	muted.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#fff8e5bb")
	style.set_corner_radius_all(42)
	muted.add_theme_stylebox_override("panel", style)
	canvas.add_child(muted)
	var action_label := _label("", Rect2(Vector2(610, button_y), Vector2(216, 84)), BUY_FONT_SIZE, Color.WHITE, true, TEXT_PRIMARY)
	# Slight simulated weight on the existing font; no replacement font asset.
	var buy_font := FontVariation.new()
	buy_font.base_font = Art.font
	buy_font.variation_embolden = 0.5
	action_label.add_theme_font_override("font", buy_font)
	_hit(button_rect, _buy.bind(kind))
	rows[kind] = {"center": center, "count": count, "deficit": deficit, "muted": muted, "action": action_label}

func _refresh() -> void:
	Kit.set_fit(balance, str(int(app.profile.data.coins)), 44)
	for kind in rows:
		var row: Dictionary = rows[kind]
		var center: float = row.center
		var price: int = int(app.economy.booster_price[kind])
		var enough: bool = int(app.profile.data.coins) >= price
		var count: Label = row.count
		count.position = Vector2(275, center + 26) if enough else Vector2(423, center - 72)
		count.size = Vector2(312, 44) if enough else Vector2(164, 44)
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if enough else HORIZONTAL_ALIGNMENT_RIGHT
		Kit.set_fit(count, tr("已拥有 %d 个") % app.profile.booster_count(kind), 30)
		row.deficit.visible = not enough
		row.deficit.text = tr("还差 %d 金币") % maxi(0, price - int(app.profile.data.coins))
		row.muted.visible = not enough
		row.action.text = "购买 ×1" if enough else "金币不足"

func _buy(kind: String) -> void:
	if not app.profile.buy_booster(kind):
		app.toast("金币不足，可通过通关、签到和宝箱获得")
		return
	app.save()
	app.toast(tr("已购买%s ×1") % tr(str(ROWS.filter(func(row): return row[0] == kind)[0][1])))
