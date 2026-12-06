extends Control
## Unified shop, built from the approved A3 (Boosters) and B3 (Coins & Packs)
## mockups (2026-11-22) and their text-free slices in assets/ui/shop_gp.
## Every caption is drawn by code on the face measured on its slice.

const Kit = preload("res://scripts/ui/kit.gd")
const Lang = preload("res://scripts/core/lang.gd")
const DailyCoinAds = preload("res://scripts/services/daily_coin_ads.gd")
const ART := "res://assets/ui/shop_gp/%s.png"
## Slice metrics from slices.json: texture size, flat front for text, and
## nine-slice margins [left, top, right, bottom].
## Faces: the flat front words sit on (inside rim to the bottom lip, top gloss
## included), measured down each art's middle column on 2026-11-29 (the old
## values left the gloss out and sat 4-12 px low).
const SLICES := {
	"header": {"size": Vector2(1080, 420), "face": Rect2(277, 207, 526, 100)},
	"wallet": {"size": Vector2(640, 130), "face": Rect2(112, 19, 416, 91), "nine": [112, 27, 112, 22]},
	"tab_on": {"size": Vector2(440, 110), "face": Rect2(47, 14, 346, 74), "nine": [58, 32, 58, 22]},
	"tab_off": {"size": Vector2(440, 110), "face": Rect2(43, 14, 354, 81), "nine": [56, 22, 56, 16]},
	"card": {"size": Vector2(600, 300), "face": Rect2(41, 28, 518, 252), "nine": [52, 52, 52, 52]},
	"btn_green": {"size": Vector2(440, 120), "face": Rect2(57, 5, 326, 100), "nine": [62, 26, 62, 16]},
	"btn_pink": {"size": Vector2(440, 120), "face": Rect2(51, 6, 338, 95), "nine": [62, 29, 62, 19]},
	"btn_cream": {"size": Vector2(440, 120), "face": Rect2(43, 12, 354, 92), "nine": [62, 29, 62, 20]},
	"footer": {"size": Vector2(1080, 260), "face": Rect2(137, 35, 806, 132)},
	"ribbon_green": {"size": Vector2(700, 130), "face": Rect2(112, 16, 476, 68)},
	"badge_best": {"size": Vector2(220, 190), "face": Rect2(69, 66, 82, 79)},
}
## Bonus ribbons: art box of the ribbon in the 200 px tag, and its text line.
const TAGS := {
	"red": {"center": Vector2(115, 83), "angle": 42.3, "room": Vector2(110, 46), "rim": Color("#BC2838")},
	"purple": {"center": Vector2(119, 80), "angle": 44.5, "room": Vector2(112, 55), "rim": Color("#7F1676")},
	"blue": {"center": Vector2(116, 84), "angle": 43.9, "room": Vector2(118, 47), "rim": Color("#1D418A")},
	"orange": {"center": Vector2(119, 81), "angle": 44.5, "room": Vector2(114, 53), "rim": Color("#BB3C08")},
}
const TAG_ORDER := ["red", "purple", "blue", "orange", "red"]
const INK := Color("#6B2A12")
const SOFT := Color("#7D4A33")
const BERRY := Color("#9A2E62")
const LETTERS := Color("#FEF1CA")
## Page geometry in the 1080-wide canvas, measured on A3/B3.
const PAGE_WIDTH := 1080.0
const CONTENT_X := 52.0
const CONTENT_WIDTH := 976.0
const HEADER_HEIGHT := 760.0
const FOOTER_HEIGHT := 250.0
const ROW_HEIGHT := 190.0
const ROW_GAP := 26.0
const RIBBON_HEIGHT := 122.0
const OFFER_HEIGHT := 513.0
const PACK_HEIGHT := 341.0
const PACK_GAP := 39.0
const BOOSTERS := [
	["undo", "撤回", "撤回上次未消除的拿取"],
	["move_out", "移出", "将最多三个甜点暂存"],
	["shuffle", "洗牌", "重新排列场上的甜点"],
	["extra_slot", "多一格", "本局托盘总格数增至八格"],
	["magnet", "磁铁", "吸取三个同类甜点消除"],
]
const GIFTS := ["starter", "limited", "no_ads"]
const GIFT_ICONS := {"starter": "icon_gift", "limited": "icon_coins_6", "no_ads": "icon_no_ads"}

var app
var tab := "boosters"
var shell: Control
var scroll: ScrollContainer
var body: Control
var _tabs: Control
var _wallet: Control
var _booster_rows := {}
var _product_offsets := {}
var _tab_scroll := {"boosters": 0, "coins": 0}
var _daily: Dictionary = {}
var daily_action_label: Label

func setup(owner, args: Dictionary) -> void:
	app = owner
	shell = Control.new()
	shell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shell)
	var screen := Kit.screen_rect()
	# Sky at the top of the screen; tall screens cover, short ones lose floor.
	_picture(shell, "ShopBackground", "bg", Rect2(screen.position, Vector2(PAGE_WIDTH, maxf(2340.0, screen.size.y))), true)
	var top := screen.position.y + maxf(0.0, maxf(Kit.inset_top, Kit.EDGE_TOP) - 24.0)
	var bottom := screen.end.y - maxf(16.0, Kit.inset_bottom + 10.0)
	if Kit.android_safe_area.has_area():
		top = maxf(top, Kit.android_safe_area.position.y - 24.0)
		bottom = minf(bottom, Kit.android_safe_area.end.y - 10.0)
	scroll = ScrollContainer.new()
	scroll.name = "ShopShelfScroll"
	scroll.position = Vector2(0, top + HEADER_HEIGHT - 12.0)
	scroll.size = Vector2(PAGE_WIDTH, maxf(300.0, bottom - FOOTER_HEIGHT + 30.0 - scroll.position.y))
	scroll.clip_contents = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	shell.add_child(scroll)
	body = Control.new()
	body.name = "ShopShelf"
	body.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll.add_child(body)
	_add_header(top)
	_add_footer(bottom - FOOTER_HEIGHT)
	tab = "coins" if args.get("tab", "boosters") == "coins" else "boosters"
	_tab_scroll[tab] = int(args.get("scroll", 0))
	_draw_tabs()
	_draw_shelf(String(args.get("product", "")))
	app.wallet_changed.connect(_refresh_wallet)
	app.daily_coins.changed.connect(_refresh_daily_coins)

# ---------------------------------------------------------------- fixed parts

func _add_header(y: float) -> void:
	var k := 0.85
	var size: Vector2 = SLICES.header.size * k
	var header := Rect2(Vector2((PAGE_WIDTH - size.x) / 2.0, y + 2.0), size)
	_picture(shell, "ShopHeader", "header", header)
	var face := _scaled(SLICES.header.face, header.position, k)
	Kit.caption(shell, "商店", face, 78, LETTERS, Color("#D12441"), 14).name = "ShopTitle"
	var back := Kit.back_button(shell, Rect2(28, y + 30, 112, 112), PAGE_WIDTH)
	back.name = "CloseShop"
	back.pressed.connect(func():
		app.sound.play("tap")
		app.shop_back())
	_add_wallet(Rect2(198, y + 335, 684, 139))
	_tabs = Control.new()
	_tabs.name = "ShopTabs"
	_tabs.position.y = y + 505.0
	_tabs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shell.add_child(_tabs)
	_picture(shell, "ShopTabsBow", "tab_bow", Rect2(40, y + 610, 1000, 140))

func _add_wallet(rect: Rect2) -> void:
	var wallet := _button(shell, "ShopWallet", "wallet", rect, open_tab.bind("coins"))
	_wallet = wallet.button
	_wallet.set_meta("face", wallet.face)

func _add_footer(y: float) -> void:
	var k := 0.96
	var size: Vector2 = SLICES.footer.size * k
	var footer := Rect2(Vector2((PAGE_WIDTH - size.x) / 2.0, y), size)
	_picture(shell, "ShopFooter", "footer", footer)
	var face := _scaled(SLICES.footer.face, footer.position, k)
	var gap := 22.0
	var w := (face.size.x - gap) / 2.0
	var h := minf(112.0, face.size.y - 6.0)
	var top := face.get_center().y - h / 2.0
	var checkin := _button(shell, "CheckinShortcut", "btn_cream",
		Kit.flow_rect(Rect2(face.position.x, top, w, h), PAGE_WIDTH), func(): app.popups.checkin())
	_say(checkin, "每日签到", 46)
	var play := _button(shell, "PlayShortcut", "btn_pink",
		Kit.flow_rect(Rect2(face.position.x + w + gap, top, w, h), PAGE_WIDTH), func(): app.goto("map"))
	_say(play, "闯关赚金币", 46)

func _draw_tabs() -> void:
	_clear(_tabs)
	# Two tabs side by side across the content width, with a clear gap so the
	# long English captions never look pressed together (producer, 2026-11-24).
	for key: String in ["boosters", "coins"]:
		var rect := Rect2(CONTENT_X, 0, 476, 124) if key == "boosters" else Rect2(CONTENT_X + 500, 0, 476, 124)
		var on := key == tab
		var b := _button(_tabs, "Tab_" + key, "tab_on" if on else "tab_off", Kit.flow_rect(rect, PAGE_WIDTH), open_tab.bind(key))
		_say(b, "全部道具" if key == "boosters" else "金币与礼包", 50, "pink" if on else "cream")
		b.button.disabled = on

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
	_daily = {}
	var height := _draw_boosters() if tab == "boosters" else _draw_coins()
	body.custom_minimum_size = Vector2(PAGE_WIDTH, height)
	_refresh_wallet()
	scroll.set_deferred("scroll_vertical", _tab_scroll[tab])
	_focus_product(product)

func _focus_product(product: String) -> void:
	if _product_offsets.has(product):
		scroll.set_deferred("scroll_vertical", maxi(0, int(_product_offsets[product] - 11.0)))

# ---------------------------------------------------------------- boosters

func _draw_boosters() -> float:
	var y := 14.0
	for item: Array in BOOSTERS:
		var kind: String = item[0]
		var row := _booster_row(kind, item[1], item[2], y)
		var owned := _line(row, "", Rect2(230, 114, 410, 48), 34, BERRY)
		_booster_rows[kind] = {"owned": owned, "price": int(app.economy.booster_price[kind])}
		_price_button(row, kind, _buy_booster.bind(kind))
		y += ROW_HEIGHT + ROW_GAP
	var each := int(app.economy.booster_bundle.each)
	var bundle := _booster_row("bundle", "道具组合包", tr("撤回、移出、洗牌 各 %d 个") % each, y)
	_booster_rows["bundle"] = {"price": int(app.economy.booster_bundle.price)}
	_price_button(bundle, "bundle", _buy_bundle).name = "BoosterBundle"
	return y + ROW_HEIGHT + 24.0

func _booster_row(kind: String, title: String, about: String, y: float) -> Control:
	var row := _card(body, "BoosterCard_" + kind, Rect2(CONTENT_X, y, CONTENT_WIDTH, ROW_HEIGHT))
	var disc := _at(row, Rect2(34, 13, 164, 164))
	_picture(row, "BoosterDisc", "icon_disc", disc)
	_picture(row, "BoosterIcon_" + kind, "icon_" + kind, disc.grow(-16))
	var name_box := Rect2(230, 22, 410, 56)
	var about_box := Rect2(230, 74, 410, 44)
	if kind == "bundle":
		name_box = Rect2(230, 26, 410, 56)
		about_box = Rect2(230, 84, 410, 84)
	_line(row, title, name_box, 50, INK)
	var text := _line(row, about, about_box, 33, SOFT, kind == "bundle")
	text.name = "BoosterDescription"
	return row

## Green price pill on a booster row: a coin and the price as one group.
func _price_button(row: Control, kind: String, callback: Callable) -> Button:
	var b := _button(row, "Booster_" + kind, "btn_green", _at(row, Rect2(664, 47, 256, 96)), callback)
	var price := int(_booster_rows[kind].price)
	var colors: Array = Kit.FACE_TEXT.green
	Kit.icon_caption(b.button, _tex("coin"), b.face.size.y * 0.92, str(price), b.face, 50, colors[0], colors[1], 10).set_meta("face_src", "shop:btn_green")
	return b.button

func _refresh_wallet() -> void:
	var coins := int(app.profile.data.coins)
	for child in _wallet.get_children():
		if child is Label or child is TextureRect:
			_wallet.remove_child(child)
			child.queue_free()
	var face: Rect2 = _wallet.get_meta("face")
	_wallet_line(face, coins)
	for kind: String in _booster_rows:
		var row: Dictionary = _booster_rows[kind]
		if row.has("owned"):
			_set_line(row.owned, tr("已拥有 %d 个") % app.profile.booster_count(kind))

## "My Coins  (coin) 1200" as one compact group on the wallet face.
func _wallet_line(face: Rect2, coins: int) -> void:
	var words := Kit.caption(_wallet, "我的金币", face, 44, INK)
	words.name = "WalletLabel"
	var amount := Kit.caption(_wallet, str(coins), face, 50, INK)
	amount.name = "SharedShopBalance"
	var font := words.get_theme_font("font")
	var w1 := font.get_string_size(tr("我的金币"), HORIZONTAL_ALIGNMENT_LEFT, -1, words.get_theme_font_size("font_size")).x
	var w2 := amount.get_theme_font("font").get_string_size(str(coins), HORIZONTAL_ALIGNMENT_LEFT, -1, amount.get_theme_font_size("font_size")).x
	var coin := face.size.y * 0.78
	var gap := coin * 0.22
	var total := w1 + gap + coin + gap + w2
	# Long languages (German, Portuguese): the words shrink so the group fits
	# the face; the balance keeps the size it has in every language.
	if total > face.size.x:
		var room := face.size.x - (gap + coin + gap + w2)
		var k := maxf(0.4, room / maxf(1.0, w1))
		words.add_theme_font_size_override("font_size", maxi(8, int(words.get_theme_font_size("font_size") * k)))
		Kit.place_caption(words, face)
		w1 = font.get_string_size(tr("我的金币"), HORIZONTAL_ALIGNMENT_LEFT, -1, words.get_theme_font_size("font_size")).x
		total = w1 + gap + coin + gap + w2
	var x := face.get_center().x - total / 2.0
	# The coin follows whichever part reads first: the balance in RTL (#18).
	var lead := w2 if Lang.is_rtl() else w1
	var pic := _picture(_wallet, "BalanceCoin", "coin", Rect2(x + lead + gap, face.get_center().y - coin / 2.0, coin, coin))
	var first := words if not Lang.is_rtl() else amount
	var last := amount if not Lang.is_rtl() else words
	first.size.x = w1 if first == words else w2
	first.position.x = x
	last.size.x = w2 if last == amount else w1
	last.position.x = pic.position.x + coin + gap
	# Centre the whole row on its letters' ink and the coin (advances differ
	# from ink, most in Arabic).
	var wi := Kit.ink_rect(words); var ai := Kit.ink_rect(amount)
	var row := Rect2(words.position + wi.position, wi.size).merge(Rect2(amount.position + ai.position, ai.size)).merge(Rect2(pic.position, pic.size))
	var dx := face.get_center().x - row.get_center().x
	for part: Control in [words, amount, pic]:
		part.position.x += dx
	# One group on the wallet face: the audit (tests/button_text_tests.gd)
	# centres words + coin + amount together.
	words.set_meta("face", face)
	words.set_meta("group", [pic, amount])
	words.set_meta("face_src", "shop:wallet")
	words.remove_meta("recentre")
	amount.remove_meta("face")
	amount.set_meta("in_group", true)

func _buy_booster(kind: String) -> void:
	if not app.profile.buy_booster(kind):
		app.toast("金币不足")
		open_tab("coins")
		return
	app.save()
	for item: Array in BOOSTERS:
		if item[0] == kind:
			app.toast(tr("已购买%s ×1") % tr(item[1]))
			break

func _buy_bundle() -> void:
	if not app.profile.buy_bundle():
		app.toast("金币不足")
		open_tab("coins")
		return
	app.sound.play("booster")
	app.save()
	app.toast("获得道具组合包")

# ---------------------------------------------------------------- coins & packs

func _draw_coins() -> float:
	var y := 14.0
	if app.daily_coins.visible_in_shop:
		_daily_card(y)
		y += 235.0 + 22.0
	var offers: Array = []
	for id: String in GIFTS:
		if app.profile.iap_available(id, app.now()):
			offers.append(id)
	if not offers.is_empty():
		y = _ribbon("礼包与权益", y)
		y = _offers(offers, y + 26.0)
	y = _ribbon("金币包", y + 18.0) + 20.0
	var items: Array = app.profile.shop_products().filter(func(item): return String(item.id).begins_with("coins_"))
	var w := (CONTENT_WIDTH - 17.0) / 2.0
	for index in items.size():
		var column := index % 2
		var row := floori(index / 2.0)
		var at := Vector2(CONTENT_X + column * (w + 17.0), y + row * (PACK_HEIGHT + PACK_GAP))
		if column == 0:
			_picture(body, "Shelf", "shelf", Rect2(30, at.y + PACK_HEIGHT - 26.0, PAGE_WIDTH - 60.0, 62))
		_coin_card(items[index], index, Rect2(at, Vector2(w, PACK_HEIGHT)))
	y += ceili(items.size() / 2.0) * (PACK_HEIGHT + PACK_GAP)
	# Anyone may try what each product does, free, on a throwaway save.
	var preview := _button(body, "PreviewPurchases", "btn_cream", Rect2((PAGE_WIDTH - 600.0) / 2.0, y, 600, 120), func(): app.popups.preview_purchases())
	_say(preview, "预览付费商品", 46)
	y += 140.0
	return y + 10.0

func _ribbon(title: String, y: float) -> float:
	var k := RIBBON_HEIGHT / SLICES.ribbon_green.size.y
	var size: Vector2 = SLICES.ribbon_green.size * k
	var rect := Rect2(Vector2((PAGE_WIDTH - size.x) / 2.0, y), size)
	_picture(body, "SectionRibbon", "ribbon_green", rect)
	# The mint band is pale: warm brown letters, as on the approved mockup.
	# Letters may run onto the band's soft edges above and below its flat middle.
	var face := _scaled(SLICES.ribbon_green.face, rect.position, k)
	Kit.caption(body, title, face, 54, INK).name = "SectionHeading"
	return y + RIBBON_HEIGHT

func _daily_card(y: float) -> void:
	var card := _card(body, "DailyCoinAd", Rect2(CONTENT_X, y, CONTENT_WIDTH, 235))
	_picture(card, "DailyCoinIcon", "icon_tv_ad", _at(card, Rect2(34, 26, 186, 184)))
	_line(card, "每日广告金币", Rect2(250, 22, 420, 60), 46, INK)
	var reward_face := _at(card, Rect2(250, 84, 420, 64))
	var reward_host := Control.new()
	reward_host.name = "DailyCoinReward"
	reward_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(reward_host)
	var count := _line(card, "", Rect2(250, 150, 420, 52), 32, SOFT)
	count.name = "DailyCoinCount"
	var action := _button(card, "DailyCoinAction", "btn_green", _at(card, Rect2(690, 70, 260, 96)), app.daily_coins.activate)
	_daily = {"reward_host": reward_host, "reward_face": reward_face, "count": count, "action": action}
	_refresh_daily_coins()

func _refresh_daily_coins() -> void:
	if tab != "coins" or _daily.is_empty() or not is_instance_valid(_daily.action.button):
		return
	var task: DailyCoinAds = app.daily_coins
	var host: Control = _daily.reward_host
	_clear(host)
	# "(coin) +100 Coins", left-aligned under the title.
	var face: Rect2 = _daily.reward_face
	var coin := 54.0
	var l := Kit.icon_caption(host, _tex("coin"), coin, tr("+%d 金币") % task.amount(), face, 42, INK, Color.TRANSPARENT, 0, null, true)
	l.set_meta("face_src", "layout:daily_reward_row")
	_set_line(_daily.count, tr("今日剩余 %d/%d") % [task.remaining(), task.limit()])
	var status := task.state()
	var titles := {
		DailyCoinAds.State.READY: "领取" if task.ads_removed() else "观看广告",
		DailyCoinAds.State.UNAVAILABLE: "广告暂不可用",
		DailyCoinAds.State.WATCHING: "广告播放中",
		DailyCoinAds.State.FULL: "今日次数已用完",
		DailyCoinAds.State.RETRY: "重试领取",
		DailyCoinAds.State.LOADING: "广告加载中",
	}
	var ready := status in [DailyCoinAds.State.READY, DailyCoinAds.State.RETRY]
	var action: Dictionary = _daily.action
	_repaint(action, "btn_green" if ready else "btn_cream")
	action.button.disabled = not ready
	_say(action, titles[status], 44, "green" if ready else "cream")
	daily_action_label = action.button.get_node("Caption")

## Special offers, two to a row as on B3: the pack (wide, with the badge)
## beside Remove Ads; a lone offer takes the whole row.
func _offers(ids: Array, y: float) -> float:
	var i := 0
	while i < ids.size():
		var pair := ids.slice(i, i + 2)
		if pair.size() == 2:
			var wide := 551.0 if pair[1] == "no_ads" else (CONTENT_WIDTH - 17.0) / 2.0
			_offer_card(pair[0], Rect2(CONTENT_X, y, wide, OFFER_HEIGHT))
			_offer_card(pair[1], Rect2(CONTENT_X + wide + 17.0, y, CONTENT_WIDTH - wide - 17.0, OFFER_HEIGHT))
		else:
			_offer_card(pair[0], Rect2(CONTENT_X, y, CONTENT_WIDTH, OFFER_HEIGHT))
		y += OFFER_HEIGHT + 24.0
		i += 2
	return y

func _offer_card(id: String, rect: Rect2) -> void:
	var item: Dictionary = app.profile.iap(id)
	var card := _product_card(id, rect)
	var w := card.size.x
	# Ad Skip keeps room under its name for its two-line terms.
	var icon_h := 190.0 if id == "no_ads" else 248.0
	_picture(card, "ProductIcon", GIFT_ICONS.get(id, "icon_gift"), Rect2((w - 268.0) / 2.0, 22, 268, icon_h))
	var action: Callable = app.popups.purchase.bind(id)
	var title: String = app.popups._product_name(id, item)
	if id in ["starter", "limited"]:
		var units := 0
		for amount in item.boosters.values():
			units += int(amount)
		_line(card, title, Rect2(24, 280, w - 48, 62), 52, INK, false, true)
		_line(card, tr("%d 金币 + %d 个道具") % [int(item.coins), units], Rect2(24, 338, w - 48, 44), 32, SOFT, false, true)
		action = app.popups.offer.bind(id)
		var details := Kit.hit_area(card, Rect2(0, 0, w, 390))
		details.name = "Details_" + id
		details.pressed.connect(func():
			app.sound.play("tap")
			action.call())
		if id == "starter":
			_badge(card)
	elif id == "no_ads":
		_line(card, title, Rect2(20, 214, w - 40, 64), 48, INK, false, true)
		_line(card, "免看视频领奖励\n每日上限不变", Rect2(20, 280, w - 40, 110), 34, SOFT, false, true)
	else:
		_line(card, title, Rect2(24, 290, w - 48, 80), 50, INK, false, true)
	var bw := minf(344.0, w - 96.0)
	_paid_button(card, item, Rect2((w - bw) / 2.0, 396, bw, 84), action)

## The strawberry "best value" badge, hanging over the card's top corner.
func _badge(card: Control) -> void:
	var k := 0.82
	var size: Vector2 = SLICES.badge_best.size * k
	var rect := Kit.flow_rect(Rect2(-10, -44, size.x, size.y), card.size.x)
	_picture(card, "BestValueBadge", "badge_best", rect)
	var face := _scaled(SLICES.badge_best.face, rect.position, k).grow(10)
	var l := Kit.caption(card, "超值", face, 30, LETTERS, Color("#BC2838"), 8)
	l.name = "BestValue"

func _coin_card(item: Dictionary, tier: int, rect: Rect2) -> void:
	var id := String(item.id)
	var card := _product_card(id, rect)
	var w := card.size.x
	# Clear of the bonus ribbon in the corner, still centred on the card.
	var side := 116.0 if item.has("bonus") else 24.0
	_line(card, app.popups._product_name(id, item), Rect2(side, 26, w - 2.0 * side, 62), 48, INK, false, true).name = "ProductName"
	_picture(card, "ProductIcon", "icon_coins_%d" % mini(tier + 1, 6), Rect2((w - 260.0) / 2.0, 88, 260, 146))
	if item.has("bonus"):
		_bonus_tag(card, String(item.bonus), TAG_ORDER[mini(maxi(tier - 1, 0), TAG_ORDER.size() - 1)])
	_paid_button(card, item, Rect2((w - 290.0) / 2.0, 240, 290, 78), app.popups.purchase.bind(id))

## Diagonal bonus ribbon over the card's top-right corner ("+10%").
func _bonus_tag(card: Control, text: String, color: String) -> void:
	var spec: Dictionary = TAGS[color]
	var k := 0.95
	# The ribbon's ends meet the card's top and right edges, as on B3.
	var at := Vector2(card.size.x - 172.0 * k - 6.0, -26.0 * k - 4.0)
	var tag := _picture(card, "BonusTag", "tag_" + color, Rect2(at, Vector2(200, 200) * k))
	var room: Vector2 = spec.room * k * 1.2
	var holder := Control.new()
	holder.name = "ProductBonus"
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.size = room
	holder.position = tag.position + spec.center * k - room / 2.0
	holder.pivot_offset = room / 2.0
	holder.rotation_degrees = spec.angle
	card.add_child(holder)
	Kit.caption(holder, text, Rect2(Vector2.ZERO, room), 46, LETTERS, spec.rim, 8)

func _paid_button(card: Control, item: Dictionary, rect: Rect2, action: Callable) -> void:
	var id := String(item.id)
	var available: bool = app.iap.can_buy(id)
	var caption := Kit.price_text(item) if available else tr("购买")
	var b := _button(card, "Paid_" + id, "btn_green" if available else "btn_cream", rect, action)
	_say(b, caption, 46, "green" if available else "cream")
	b.button.disabled = not available

func _product_card(id: String, rect: Rect2) -> Control:
	_product_offsets[id] = rect.position.y
	return _card(body, "Product_" + id, rect)

# ---------------------------------------------------------------- building blocks

func _tex(name: String) -> Texture2D:
	return load(ART % name)

static var _trimmed := {}

## Icons are painted with a wide transparent margin; show only the painted
## part so an icon fills the box it is given.
func _icon_tex(name: String) -> Texture2D:
	if _trimmed.has(name):
		return _trimmed[name]
	var t := _tex(name)
	var img := t.get_image()
	if img.is_compressed():
		img.decompress()
	var used := img.get_used_rect()
	if used.size.x > 0 and used.size != img.get_size():
		var frame := AtlasTexture.new()
		frame.atlas = t
		frame.region = Rect2(used)
		t = frame
	_trimmed[name] = t
	return t

func _scaled(face: Rect2, origin: Vector2, k: float) -> Rect2:
	return Rect2(origin + face.position * k, face.size * k)

func _at(card: Control, rect: Rect2) -> Rect2:
	return Kit.flow_rect(rect, card.size.x)

## Card frame (smooth rounded cream with a gold rim) stretched to `rect`.
func _card(parent: Control, node_name: String, rect: Rect2) -> Control:
	var card := Control.new()
	card.name = node_name
	card.position = Kit.flow_rect(rect, PAGE_WIDTH).position if parent == body else rect.position
	card.size = rect.size
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(card)
	_plate(card, "card", Rect2(Vector2.ZERO, rect.size), 0.8)
	return card

## Nine-slice art scaled by `k` and stretched to `rect`; returns its face.
func _plate(parent: Control, art: String, rect: Rect2, k: float) -> Rect2:
	var spec: Dictionary = SLICES[art]
	var m: Array = spec.nine
	var np := NinePatchRect.new()
	np.name = "Face"
	np.texture = _tex(art)
	np.patch_margin_left = int(m[0]); np.patch_margin_top = int(m[1])
	np.patch_margin_right = int(m[2]); np.patch_margin_bottom = int(m[3])
	np.position = rect.position
	np.size = rect.size / k
	np.scale = Vector2(k, k)
	np.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(np)
	var face: Rect2 = spec.face
	var inner: Vector2 = rect.size / k - spec.size + face.size
	return Rect2(rect.position + face.position * k, inner * k)

## A candy button from a slice; returns {button, face, art}.
func _button(parent: Control, node_name: String, art: String, rect: Rect2, action: Callable) -> Dictionary:
	var button := Button.new()
	button.name = node_name
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.position = rect.position
	button.size = rect.size
	button.pivot_offset = rect.size / 2.0
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		button.add_theme_stylebox_override(state, empty)
	parent.add_child(button)
	var info := {"button": button, "art": art}
	info.face = _plate(button, art, Rect2(Vector2.ZERO, rect.size), rect.size.y / SLICES[art].size.y)
	button.button_down.connect(func(): button.scale = Vector2(0.95, 0.95))
	button.button_up.connect(func(): button.scale = Vector2.ONE)
	button.pressed.connect(func():
		app.sound.play("tap")
		action.call())
	return info

func _repaint(info: Dictionary, art: String) -> void:
	if info.art == art:
		return
	var button: Button = info.button
	var old := button.get_node("Face")
	button.remove_child(old)
	old.queue_free()
	info.art = art
	info.face = _plate(button, art, Rect2(Vector2.ZERO, button.size), button.size.y / SLICES[art].size.y)
	button.move_child(button.get_node("Face"), 0)

## The button's caption, centred on its face in the face's own colours.
func _say(info: Dictionary, text: String, size: int, style := "") -> void:
	var button: Button = info.button
	if button.has_node("Caption"):
		var old := button.get_node("Caption")
		button.remove_child(old)
		old.queue_free()
	if style == "":
		style = String(info.art).trim_prefix("btn_")
	var colors: Array = Kit.FACE_TEXT[style]
	var stroke := 10 if colors[1].a > 0.0 else 0
	var l := Kit.caption(button, text, info.face, size, colors[0], colors[1], stroke)
	l.name = "Caption"
	l.set_meta("face_src", "shop:" + String(info.art))

## One line (or two, wrapped) of card text, leading-aligned unless centred,
## centred on its box by its letters.
func _line(card: Control, text: String, rect: Rect2, size: int, color: Color, wrap := false, centred := false) -> Label:
	var box := _at(card, rect)
	var align := HORIZONTAL_ALIGNMENT_CENTER if centred else Kit.leading_alignment()
	var l := Kit.caption(card, text, box, size, color, Color.TRANSPARENT, 0, align)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# Centre the wrapped lines' ink on the box again.
		Kit.place_caption(l, box)
	l.set_meta("box", box)
	l.set_meta("base", size)
	return l

func _set_line(l: Label, text: String) -> void:
	l.text = text
	l.add_theme_font_size_override("font_size", int(l.get_meta("base")))
	var box: Rect2 = l.get_meta("box")
	Kit.shrink_to_fit(l, box.size.x, box.size.y)
	Kit.place_caption(l, box)

func _picture(parent: Control, node_name: String, art: String, rect: Rect2, cover := false) -> TextureRect:
	var pic := TextureRect.new()
	pic.name = node_name
	pic.texture = _icon_tex(art) if art.begins_with("icon_") and art != "icon_disc" else _tex(art)
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED if cover else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.position = rect.position
	pic.size = rect.size
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(pic)
	return pic

func _clear(container: Control) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		app.shop_back()
