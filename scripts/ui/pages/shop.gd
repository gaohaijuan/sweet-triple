extends Control
## Unified shop. The artwork is a single backdrop behind responsive controls.

const Kit = preload("res://scripts/ui/kit.gd")
const Lang = preload("res://scripts/core/lang.gd")
const DailyCoinAds = preload("res://scripts/services/daily_coin_ads.gd")
const BACKDROP = preload("res://assets/ui/shop_boutique/background.png")
const PAGE_WIDTH := 1080.0
const SHELF_MARGIN := 68.0
const SHELF_WIDTH := PAGE_WIDTH - 2.0 * SHELF_MARGIN
const GUTTER := 22.0
const CARD_WIDTH := SHELF_WIDTH - 24.0
const GRID_WIDTH := (CARD_WIDTH - GUTTER) / 2.0
const BOOSTER_HEIGHT := 186.0
const BOOSTER_GAP := 17.0
const COIN_HEIGHT := 400.0
const GIFT_HEIGHT := 195.0
const DAILY_HEIGHT := 250.0
const GIFT_HEADING_HEIGHT := 132.0
const INK := Color("#5A3538")
const SECONDARY := Color("#78565A")
const BERRY := Color("#A93851")
const IVORY := Color("#FFF8ED")
const CARD_FILL := Color("#FFF7EB")
const CARD_LINE := Color("#E1B399")
const SHADOW := Color("#693B4226")
const BOOSTERS := [
	["undo", "撤回", "撤回上次未消除的拿取"],
	["move_out", "移出", "将最多三个甜点暂存"],
	["shuffle", "洗牌", "重新排列场上的甜点"],
	["extra_slot", "多一格", "本局托盘总格数增至八格"],
	["magnet", "磁铁", "吸取三个同类甜点消除"],
]
const GIFTS := ["starter", "limited", "no_ads"]

var app
var tab := "boosters"
var shell: Control
var scroll: ScrollContainer
var body: Control
var _tabs: Control
var _balance: Label
var _booster_rows := {}
var _product_offsets := {}
var _tab_scroll := {"boosters": 0, "coins": 0}
var _daily_reward: Label
var _daily_count: Label
var _daily_action: Button
var daily_action_label: Label

func setup(owner, args: Dictionary) -> void:
	app = owner
	shell = Control.new()
	shell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shell)
	var screen := Kit.screen_rect()
	_picture(shell, "ShopBackground", BACKDROP, screen, true)
	var top := screen.position.y + maxf(112.0, Kit.inset_top + 22.0)
	var bottom := screen.end.y - maxf(46.0, Kit.inset_bottom + 22.0)
	if Kit.android_safe_area.has_area():
		top = maxf(top, Kit.android_safe_area.position.y + 22.0)
		bottom = minf(bottom, Kit.android_safe_area.end.y - 22.0)
	_add_header(top)
	var footer_top := bottom - 138.0
	_add_footer(footer_top)
	scroll = ScrollContainer.new()
	scroll.name = "ShopShelfScroll"
	scroll.position = Vector2(SHELF_MARGIN, top + 390.0)
	scroll.size = Vector2(SHELF_WIDTH, maxf(300.0, footer_top - scroll.position.y - 20.0))
	scroll.clip_contents = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	shell.add_child(scroll)
	body = Control.new()
	body.name = "ShopShelf"
	body.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll.add_child(body)
	tab = "coins" if args.get("tab", "boosters") == "coins" else "boosters"
	_tab_scroll[tab] = int(args.get("scroll", 0))
	_draw_tabs()
	_draw_shelf(String(args.get("product", "")))
	app.wallet_changed.connect(_refresh_wallet)
	app.daily_coins.changed.connect(_refresh_daily_coins)

func _add_header(y: float) -> void:
	var ribbon := Rect2(258, y - 30, 564, 164)
	_icon(shell, "ShopTitleRibbon", "popup_ribbon", ribbon)
	Kit.ribbon_title(shell, "商店", ribbon).name = "ShopTitle"
	var back := Kit.back_button(shell, Rect2(76, y - 1, 130, 123), PAGE_WIDTH)
	back.name = "CloseShop"
	back.pressed.connect(func():
		app.sound.play("tap")
		app.shop_back())

	var wallet := _action(shell, "ShopWallet", "",
		Rect2(289, y + 141, 502, 101), "quiet", open_tab.bind("coins"), 96, 36)
	_icon(wallet, "BalanceCoin", "coin_small", Kit.flow_rect(Rect2(24, 14, 75, 75), wallet.size.x))
	_text(wallet, "WalletLabel", "我的金币", Kit.flow_rect(Rect2(105, 20, 171, 60), wallet.size.x), 36, SECONDARY)
	_balance = _text(wallet, "SharedShopBalance", "", Kit.flow_rect(Rect2(289, 18, 186, 64), wallet.size.x), 46, INK)

	_tabs = Control.new()
	_tabs.name = "ShopTabs"
	_tabs.position.y = y + 265.0
	_tabs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shell.add_child(_tabs)

func _add_footer(y: float) -> void:
	_action(shell, "CheckinShortcut", "每日签到", Kit.flow_rect(Rect2(92, y + 3, 434, 130), PAGE_WIDTH),
		"quiet", func(): app.popups.checkin(), 89, 40)
	_action(shell, "PlayShortcut", "闯关赚金币", Kit.flow_rect(Rect2(554, y + 3, 434, 130), PAGE_WIDTH),
		"berry", func(): app.goto("map"), 89, 40)

func _draw_tabs() -> void:
	_clear(_tabs)
	_tab_button("boosters", "全部道具", Rect2(79, 0, 450, 108))
	_tab_button("coins", "金币与礼包", Rect2(551, 0, 450, 108))

func _tab_button(key: String, caption: String, rect: Rect2) -> void:
	var button := _action(_tabs, "Tab_" + key, caption, Kit.flow_rect(rect, PAGE_WIDTH),
		"berry" if key == tab else "plain", open_tab.bind(key), 85, 45)
	button.disabled = key == tab

func position_in_shop() -> Dictionary:
	return {"tab": tab, "scroll": scroll.scroll_vertical}

func open_tab(key: String, product := "") -> void:
	if key not in ["boosters", "coins"]:
		return
	if key == tab:
		_focus_product(product)
		return
	_tab_scroll[tab] = scroll.scroll_vertical
	tab = key
	_draw_tabs()
	_draw_shelf(product)

func refresh_prices() -> void:
	if tab == "coins":
		_tab_scroll[tab] = scroll.scroll_vertical
		_draw_shelf("")

func _draw_shelf(product: String) -> void:
	_clear(body)
	_booster_rows.clear()
	_product_offsets.clear()
	_daily_action = null
	var height := _draw_boosters() if tab == "boosters" else _draw_coins()
	body.custom_minimum_size = Vector2(SHELF_WIDTH, height)
	_refresh_wallet()
	scroll.set_deferred("scroll_vertical", _tab_scroll[tab])
	_focus_product(product)

func _focus_product(product: String) -> void:
	if _product_offsets.has(product):
		scroll.set_deferred("scroll_vertical", maxi(0, int(_product_offsets[product] - 11.0)))

func _draw_boosters() -> float:
	var y := 12.0
	for item: Array in BOOSTERS:
		var kind: String = item[0]
		var card := _card("BoosterCard_" + kind, Rect2(12, y, CARD_WIDTH, BOOSTER_HEIGHT))
		_icon(card, "BoosterIcon_" + kind, "icon_" + kind, _flow(card, Rect2(35, 29, 128, 128)))
		_text(card, "BoosterName", item[1], _flow(card, Rect2(174, 12, 420, 54)), 45, INK)
		_text(card, "BoosterDescription", item[2], _flow(card, Rect2(174, 68, 420, 64)), 34, SECONDARY, true)
		var owned := _text(card, "BoosterOwned", "", _flow(card, Rect2(174, 133, 420, 46)), 32, BERRY)
		var button := _booster_button(card, kind, _buy_booster.bind(kind))
		_booster_rows[kind] = {"owned": owned, "button": button, "price": int(app.economy.booster_price[kind])}
		y += BOOSTER_HEIGHT + BOOSTER_GAP
	var bundle := _card("BoosterCard_bundle", Rect2(12, y, CARD_WIDTH, BOOSTER_HEIGHT))
	var icons := Control.new()
	icons.name = "BoosterIcon_bundle"
	icons.position = _flow(bundle, Rect2(34, 25, 130, 130)).position
	icons.size = Vector2(130, 130)
	icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bundle.add_child(icons)
	_icon(icons, "BundleUndo", "icon_undo", Rect2(34, 0, 62, 62))
	_icon(icons, "BundleMoveOut", "icon_move_out", Rect2(2, 60, 62, 62))
	_icon(icons, "BundleShuffle", "icon_shuffle", Rect2(66, 60, 62, 62))
	_text(bundle, "BoosterName", "道具组合包", _flow(bundle, Rect2(174, 36, 420, 60)), 45, INK)
	_text(bundle, "BoosterDescription", tr("撤回、移出、洗牌 各 %d 个") % int(app.economy.booster_bundle.each),
		_flow(bundle, Rect2(174, 100, 420, 67)), 35, SECONDARY, true)
	var pack_price: int = app.economy.booster_bundle.price
	var buy := _booster_button(bundle, "bundle", _buy_bundle)
	buy.name = "BoosterBundle"
	_booster_rows["bundle"] = {"button": buy, "price": pack_price}
	return y + BOOSTER_HEIGHT + 16.0

func _booster_button(card: Control, kind: String, callback: Callable) -> Button:
	var area := _flow(card, Rect2(610, 12, 282, 158))
	var button := _action(card, "Booster_" + kind, "", area, "green", callback, 130, 44)
	var caption := button.get_node("Caption") as Label
	caption.add_theme_constant_override("line_spacing", -13)
	return button

func _refresh_wallet() -> void:
	var coins := int(app.profile.data.coins)
	_fit_text(_balance, str(coins), 46)
	for kind: String in _booster_rows:
		var row: Dictionary = _booster_rows[kind]
		var button: Button = row.button
		var affordable := coins >= int(row.price)
		var caption := button.get_node("Caption") as Label
		var price := tr("%d 金币") % int(row.price)
		var action := tr("购买 ×1" if affordable else "金币不足")
		_paint_button(button, "green" if affordable else "quiet")
		_fit_text(caption, "%s\n%s" % [price, action], 44)
		if row.has("owned"):
			_fit_text(row.owned, tr("已拥有 %d 个") % app.profile.booster_count(kind), 32)

func _buy_booster(kind: String) -> void:
	if not app.profile.buy_booster(kind):
		open_tab("coins")
		return
	app.save()
	for item: Array in BOOSTERS:
		if item[0] == kind:
			app.toast(tr("已购买%s ×1") % tr(item[1]))
			break

func _buy_bundle() -> void:
	if not app.profile.buy_bundle():
		open_tab("coins")
		return
	app.sound.play("booster")
	app.save()
	app.toast("获得道具组合包")

func _draw_coins() -> float:
	var y := 12.0
	if app.daily_coins.visible_in_shop:
		_daily_card(y)
		y += DAILY_HEIGHT + 32.0
	y = _heading("礼包与权益", y, GIFT_HEADING_HEIGHT)
	for id: String in GIFTS:
		if app.profile.iap_available(id, app.now()):
			_gift_card(app.profile.iap(id), y)
			y += GIFT_HEIGHT + GUTTER
	y = _heading("金币包", y)
	var items: Array = app.economy.iap.filter(func(item): return String(item.id).begins_with("coins_"))
	for index in items.size():
		var column := index % 2
		var row := floori(index / 2.0)
		var at := Vector2(12.0 + column * (GRID_WIDTH + GUTTER), y + row * (COIN_HEIGHT + GUTTER))
		_coin_card(items[index], index + 1, at)
	y += ceili(items.size() / 2.0) * (COIN_HEIGHT + GUTTER)
	return y + 12.0

func _heading(title: String, y: float, height := 82.0) -> float:
	_text(body, "SectionHeading", title,
		Rect2(100, y + (height - 75.0) / 2.0, SHELF_WIDTH - 200, 75), 43, BERRY)
	return y + height

func _coin_card(item: Dictionary, tier: int, at: Vector2) -> void:
	var id := String(item.id)
	var card := _product_card(id, Rect2(at, Vector2(GRID_WIDTH, COIN_HEIGHT)))
	_text(card, "ProductName", app.popups._product_name(id, item),
		Rect2(23, 17, card.size.x - 46, 65), 47, INK)
	_icon(card, "ProductIcon", "coin_tier_%d" % tier, Rect2((card.size.x - 204) / 2.0, 83, 204, 204))
	if item.has("bonus"):
		var badge := Rect2(card.size.x - 111.0, 105, 94, 51)
		_panel(card, badge, Color("#F4DCE1"), Color("#ECC6CD"), 23)
		_text(card, "ProductBonus", String(item.bonus), badge.grow(-2), 35, BERRY)
	_paid_button(card, item, Rect2(32, 291, card.size.x - 64, 99), app.popups.purchase.bind(id))

func _gift_card(item: Dictionary, y: float) -> void:
	var id := String(item.id)
	var card := _product_card(id, Rect2(12, y, CARD_WIDTH, GIFT_HEIGHT))
	var starter := id == "starter"
	var art_rect := Rect2(24, 10, 228, 117) if starter else Rect2(50, 10, 175, 175)
	var title_rect := Rect2(245, 12, 312, 66)
	if starter:
		title_rect = Rect2(24, 131, 228, 52)
	elif id == "no_ads":
		title_rect = Rect2(259, 22, 301, 151)
	_icon(card, "ProductIcon", app.popups._product_art(id), _flow(card, art_rect))
	var title := _text(card, "ProductName", app.popups._product_name(id, item),
		_flow(card, title_rect), 39 if starter else 44, INK, not starter)
	var action: Callable = app.popups.purchase.bind(id)
	if id in ["starter", "limited"]:
		var units := 0
		for amount in item.boosters.values():
			units += int(amount)
		var details_text := tr("%d 金币 + %d 个道具") % [int(item.coins), units]
		var parts := details_text.split("+", true, 1)
		var content := "%s\n%s" % [parts[0].strip_edges(), parts[1].strip_edges()] if parts.size() == 2 else details_text
		var contents_rect := Rect2(270, 31, 284, 133) if starter else Rect2(270, 82, 284, 105)
		_text(card, "ProductContents", content, _flow(card, contents_rect), 37, INK)
		action = app.popups.offer.bind(id)
		var details := Kit.hit_area(card, _flow(card, Rect2(28, 19, 573, 157)))
		details.name = "Details_" + id
		details.pressed.connect(func():
			app.sound.play("tap")
			action.call())
		var arrow := _icon(card, "DetailsArrow", "row_arrow", _flow(card, Rect2(572, 77, 18, 36)))
		arrow.flip_h = Lang.is_rtl()
	else:
		title.position.y = (card.size.y - title.size.y) / 2.0
	_paid_button(card, item, _flow(card, Rect2(623, 22, 258, 151)), action)

func _product_card(id: String, rect: Rect2) -> Control:
	_product_offsets[id] = rect.position.y
	return _card("Product_" + id, rect)

func _paid_button(card: Control, item: Dictionary, area: Rect2, action: Callable) -> void:
	var id := String(item.id)
	var available: bool = app.iap.can_buy(id)
	var caption := Kit.price_text(item) if available else tr("购买")
	var button := _action(card, "Paid_" + id, caption, area, "berry", action, 82, 37)
	button.disabled = not available

func _daily_card(y: float) -> void:
	var card := _card("DailyCoinAd", Rect2(12, y, CARD_WIDTH, DAILY_HEIGHT))
	_icon(card, "DailyCoinIcon", "icon_free_coins", _flow(card, Rect2(28, 17, 235, 156)))
	_daily_reward = _text(card, "DailyCoinReward", "", _flow(card, Rect2(28, 180, 235, 55)), 37, BERRY)
	_text(card, "DailyCoinTitle", "每日广告金币", Rect2(285, 67, 350, 116), 55, INK)
	_daily_action = _action(card, "DailyCoinAction", "", _flow(card, Rect2(640, 24, 246, 149)),
		"green", app.daily_coins.activate, 86, 37)
	_daily_count = _text(card, "DailyCoinCount", "", _flow(card, Rect2(640, 176, 246, 59)), 34, INK)
	daily_action_label = _daily_action.get_node("Caption") as Label
	_refresh_daily_coins()

func _refresh_daily_coins() -> void:
	if tab != "coins" or not is_instance_valid(_daily_action) or _daily_action.is_queued_for_deletion():
		return
	var task: DailyCoinAds = app.daily_coins
	var reward_key := "每次 %d 金币" if Lang.code in ["zh", "zh_TW"] else "+%d 金币"
	_fit_text(_daily_reward, tr(reward_key) % task.amount(), 37)
	_fit_text(_daily_count, tr("今日剩余 %d/%d") % [task.remaining(), task.limit()], 34)
	var status := task.state()
	var titles := {
		DailyCoinAds.State.READY: "观看广告",
		DailyCoinAds.State.UNAVAILABLE: "广告暂不可用",
		DailyCoinAds.State.WATCHING: "广告播放中",
		DailyCoinAds.State.FULL: "今日次数已用完",
		DailyCoinAds.State.RETRY: "重试领取",
	}
	_fit_text(daily_action_label, tr(titles[status]), 37)
	_daily_action.disabled = status not in [DailyCoinAds.State.READY, DailyCoinAds.State.RETRY]
	_paint_button(_daily_action, "muted" if _daily_action.disabled else "green")

func _card(node_name: String, rect: Rect2) -> Control:
	var card := Control.new()
	card.name = node_name
	card.position = Kit.flow_rect(rect, SHELF_WIDTH).position
	card.size = rect.size
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(card)
	var frame := Rect2(Vector2.ZERO, card.size)
	_panel(card, frame, CARD_FILL, CARD_LINE, 39, true)
	_panel(card, frame.grow(-5), Color.TRANSPARENT, Color("#FFFCF5"), 34)
	return card

func _text(parent: Control, node_name: String, caption: String, rect: Rect2, size: int,
		color: Color, wrap := false) -> Label:
	var label := Kit.label(caption, size, color)
	label.name = node_name
	label.position = rect.position
	label.clip_text = true
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.set_meta("caption_bounds", rect.size)
	parent.add_child(label)
	_fit_text(label, caption, size)
	return label

func _fit_text(label: Label, caption: String, font_size: int) -> void:
	var bounds: Vector2 = label.get_meta("caption_bounds")
	var font := label.get_theme_font("font")
	var translated := tr(caption)
	var available_width := bounds.x - 4.0
	var available_height := bounds.y - 2.0
	var multiline := translated.contains("\n")
	if label.autowrap_mode == TextServer.AUTOWRAP_OFF and not multiline:
		while font_size > 1 and (font.get_height(font_size) > available_height
				or font.get_string_size(translated, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size).x > available_width):
			font_size -= 1
	else:
		var paragraph := TextParagraph.new()
		paragraph.width = available_width
		paragraph.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
		paragraph.direction = TextServer.DIRECTION_RTL if Lang.is_rtl() else TextServer.DIRECTION_AUTO
		while font_size > 1:
			paragraph.clear()
			paragraph.add_string(translated, font, font_size, Lang.code)
			var lines := paragraph.get_line_count()
			var height := maxf(paragraph.get_size().y, font.get_height(font_size) * lines)
			height += label.get_theme_constant("line_spacing") * maxi(lines - 1, 0)
			if lines <= 2 and height <= available_height:
				break
			font_size -= 1
	label.text = caption
	label.add_theme_font_size_override("font_size", font_size)
	label.size = bounds

func _icon(parent: Control, node_name: String, asset: String, rect: Rect2) -> TextureRect:
	return _picture(parent, node_name, Kit.tex(asset), rect)

func _picture(parent: Control, node_name: String, texture: Texture2D, rect: Rect2, cover := false) -> TextureRect:
	var art := TextureRect.new()
	art.name = node_name
	art.texture = texture
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if cover else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.position = rect.position
	art.size = rect.size
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(art)
	return art

func _panel(parent: Control, rect: Rect2, fill: Color, line: Color, radius: int, shadow := false) -> Panel:
	var panel := Panel.new()
	panel.position = rect.position
	panel.size = rect.size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _surface(fill, line, radius, shadow))
	parent.add_child(panel)
	return panel

func _surface(fill: Color, line: Color, radius: int, shadow: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = line
	style.set_border_width_all(3)
	style.set_corner_radius_all(radius)
	if shadow:
		style.shadow_color = SHADOW
		style.shadow_size = 8
		style.shadow_offset = Vector2(0, 4)
	return style

func _action(parent: Control, node_name: String, text: String, rect: Rect2, tone: String,
		action: Callable, face_height: float, font_size: int) -> Button:
	var button := Button.new()
	button.name = node_name
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.position = rect.position
	button.size = rect.size
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		button.add_theme_stylebox_override(state, empty)
	parent.add_child(button)
	var face := Control.new()
	face.name = "Face"
	face.position.y = (rect.size.y - face_height) / 2.0
	face.size = Vector2(rect.size.x, face_height)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(face)
	var caption_height := face_height - 9.0
	_text(button, "Caption", text,
		Rect2(13, (rect.size.y - caption_height) / 2.0, rect.size.x - 26.0, caption_height), font_size, INK)
	_paint_button(button, tone)
	button.button_down.connect(func(): face.modulate = Color("#E9CFD3"))
	button.button_up.connect(func(): face.modulate = Color.WHITE)
	button.pressed.connect(func():
		app.sound.play("tap")
		action.call())
	return button

func _paint_button(button: Button, tone: String) -> void:
	var face := button.get_node("Face") as Control
	var caption := button.get_node("Caption") as Label
	var style := "cream"
	if tone == "berry":
		style = "pink"
	elif tone == "green":
		style = "green"
	if face.get_meta("pill_style", "") != style:
		_clear(face)
		face.add_child(Kit.pill_face(style, face.size))
		face.set_meta("pill_style", style)
	# Keep genuinely unavailable ad states visually distinct.
	face.get_child(0).modulate = Color("#DAC9BC") if tone == "muted" else Color.WHITE
	var ink := Kit.BROWN
	var outline := Kit.OUTLINE
	var thickness := 0
	if style == "green":
		ink = Color("#153919")
		outline = Color("#EAF7D8")
		thickness = 2
	elif style == "pink":
		ink = Kit.CREAM
		thickness = 5
	caption.add_theme_color_override("font_color", ink)
	caption.add_theme_color_override("font_outline_color", outline)
	caption.add_theme_constant_override("outline_size", thickness)

func _flow(card: Control, rect: Rect2) -> Rect2:
	return Kit.flow_rect(rect, card.size.x)

func _clear(container: Control) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		app.shop_back()
