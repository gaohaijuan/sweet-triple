extends SceneTree
## "Preview purchases" (Play review access): the game goes on with a copy of
## the player's save (progress yes, orders and Ad Skip no): the nine products,
## the seven ad rewards, a level played to the end and the house decorated,
## across pages under a banner. From the save written on entry until Exit,
## the player's own save, on disk and in memory, stays as it was; no checkout,
## restore, store query, ad or report runs. Exit (banner or panel) or a
## restart brings back the player's own pages and popups exactly; everything
## the preview opened is gone with its buttons cut off. Play results and
## videos that land meanwhile settle on the player's save once, after it.
## Actual App, Popups, AdService and PurchaseService (a fake Play client counts
## every billing call) in a dedicated --qa-root.

const Profile = preload("res://scripts/meta/profile.gd")
const Lang = preload("res://scripts/core/lang.gd")
const Store = preload("res://scripts/services/purchase_service.gd")

class FakeClient extends Node:
	var calls: Array[String] = []
	var response := 1
	func is_ready() -> bool: return true
	func get_connection_state() -> int: return 2
	func start_connection() -> void: calls.append("connect")
	func query_product_details(_ids: PackedStringArray, _type: int) -> void: calls.append("details")
	func query_purchases(_type: int) -> void: calls.append("purchases")
	func purchase(id: String, _option: String, _offer: String) -> Dictionary:
		calls.append("buy " + id)
		return {"response_code": response}
	func consume_purchase(receipt: String) -> void: calls.append("consume " + receipt)
	func acknowledge_purchase(receipt: String) -> void: calls.append("ack " + receipt)
	func end_connection() -> void: pass

## Stands in for the AdMob backend: counts the videos it is asked to play and
## reports a consent form the player may change (privacy options).
class StubBackend extends Node:
	var paused := false
	var shows := 0
	var hold := false              # keep the video "playing" until finish()
	var pending := Callable()
	func has_rewarded() -> bool: return true
	func show_rewarded(done: Callable) -> void:
		shows += 1
		if hold:
			pending = done
		else:
			done.call(true)
	func finish(earned: bool) -> void:
		var done := pending
		pending = Callable()
		done.call(earned)
	func privacy_options_required() -> bool: return true
	func show_privacy_options() -> void: pass

## The seven ad rewards: the panel button, then the free (Ad Skip) pill in the
## popup it opens ("" when the button pays at once).
const OFFERS := [
	["体力不足", "免费 +1 体力"], ["道具不足", "免费获得"], ["过关!", "免费 双倍金币"], ["看广告复活", "免费复活"],
	["每日签到", "免费 双倍领取"], ["三星宝箱", "免费 双倍领取"], ["每日广告金币", ""],
]

var checks := 0
var failures: Array[String] = []
var qa_root := ""
var ad_events := 0

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--qa-root="):
			qa_root = argument.trim_prefix("--qa-root=")
	if qa_root == "":
		push_error("Dedicated --qa-root directory required")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(qa_root)
	call_deferred("_run")

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok: failures.append(what)

func _frames(n := 2) -> void:
	for i in n:
		await process_frame

func _button(node: Node, word: String) -> BaseButton:
	if node.is_queued_for_deletion(): return null
	if node is BaseButton:
		for child in node.get_children():
			if child is Label and child.text == word: return node
	for child in node.get_children():
		var result := _button(child, word)
		if result != null: return result
	return null

func _buttons(node: Node, word: String, out: Array) -> Array:
	if node.is_queued_for_deletion(): return out
	if node is BaseButton:
		for child in node.get_children():
			if child is Label and child.text == word: out.append(node)
	for child in node.get_children():
		_buttons(child, word, out)
	return out

## The flat hit button of a settings row, found through the row's caption.
func _row_hit(node: Node, word: String) -> BaseButton:
	if node.is_queued_for_deletion(): return null
	if node is Label and node.text == word:
		for sibling in node.get_parent().get_children():
			if sibling is Button and sibling.flat: return sibling
	for child in node.get_children():
		var result := _row_hit(child, word)
		if result != null: return result
	return null

func _all_buttons(node: Node, out: Array) -> Array:
	if node is BaseButton: out.append(node)
	for child in node.get_children():
		_all_buttons(child, out)
	return out

## A Play order signed with `key`, as the billing client hands it over.
func _order(key: CryptoKey, id: String, token: String, state := 1) -> Dictionary:
	var raw := JSON.stringify({"packageName": "org.example.preview", "productId": id, "purchaseToken": token})
	var signature := Crypto.new().sign(HashingContext.HASH_SHA1, raw.sha1_buffer(), key)
	return {"product_ids": [id], "purchase_token": token, "purchase_state": state, "is_acknowledged": false,
		"quantity": 1, "package_name": "org.example.preview", "original_json": raw, "signature": Marshalls.raw_to_base64(signature)}

func _units(p: Profile) -> int:
	var n := 0
	for k in p.data.boosters:
		n += int(p.data.boosters[k])
	return n

## Wall-clock time unless `clock` is set (a clock that stands still).
## The save without its full-lives time: on the wall clock the player's pages
## may move it on by a second once frames run (seen once in 0.9.0's suite).
func _steady(d: Dictionary) -> String:
	var copy := d.duplicate(true)
	copy.erase("lives_at")
	return JSON.stringify(copy)

## Which top-level fields differ, for the failure message.
func _changed(before: String, now: Dictionary) -> String:
	var old = JSON.parse_string(before)
	var keys := []
	for k in now:
		if not old is Dictionary or k == "lives_at" or JSON.stringify(old.get(k)) != JSON.stringify(now[k]):
			if k != "lives_at": keys.append(k)
	return "" if keys.is_empty() else " (changed: %s)" % ", ".join(keys)

func _fixture(name: String, clock := 0):
	var app = load("res://scenes/app.tscn").instantiate()
	# The "real" save of these tests lives in the QA root, never the player's.
	app.debug_args = {"profile": qa_root.path_join(name + "-profile.json"), "page": "home"}
	root.add_child(app)
	await process_frame
	app.fixed_now = clock
	app.popups.close_all()
	var st: Dictionary = app.profile.data.settings
	st.lang = "zh"
	st.lang_chosen = true
	st.music = false
	st.sfx = false
	app.profile.data.privacy_accepted = true
	app.profile.data.coins = 1234
	app.profile.ads_off = false
	Lang.use("zh")
	app.apply_settings()
	app.save()
	var fake := FakeClient.new()
	app.iap.add_child(fake)
	app.iap._client = fake
	for p in app.economy.iap:
		Store.offers[String(p.id)] = {"formatted_price": "$0.99", "purchase_option_id": "o"}
	app.ads.ad_finished.connect(func(_placement: String, _earned: bool): ad_events += 1)
	var stub := StubBackend.new()
	app.ads.add_child(stub)
	app.ads.backend = stub
	return app

func _bar(app) -> Control:
	var bar = app.get_node_or_null("PreviewBar")
	return bar if bar != null and not bar.is_queued_for_deletion() else null

## The banner is up and the page and popups sit in the frame under it.
func _in_frame(app) -> bool:
	var bar := _bar(app)
	return app.preview_active and bar != null and bar.visible and is_instance_valid(app.page) \
		and app.page.scale.x < 1.0 and app.popup_layer.scale.x < 1.0

## Plays the level's known solution on the board, no boosters.
func _solve(state) -> void:
	var guard := 0
	while not state.is_finished() and not state.solution.is_empty() and guard < 2000:
		guard += 1
		var id: int = state.solution[0]
		if state.tiles[id].place != "board":
			state.solution.remove_at(0)
			continue
		if not state.can_pick(id):
			return
		state.pick(id)

func _exit_button(app) -> BaseButton:
	var bar := _bar(app)
	return bar.find_child("PreviewExit", true, false) if bar else null

func _run() -> void:
	# The player's game: progress, an order with its receipt, a sofa. The
	# clock stands still here (the shop part below runs on the wall clock).
	var app = await _fixture("main", 1_800_000_000)
	var fake: FakeClient = app.iap._client
	var stub: StubBackend = app.ads.backend
	var real: Profile = app.profile
	var real_path := real.path
	var house: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/house.json"))
	var room: Dictionary = house.rooms[0]
	real.data.unlocked = 7
	real.data.stars = {"1": 3, "2": 2, "6": 1}
	real.data.boosters.undo = 3
	real.data.purchases = {"starter": 1_799_000_000}
	real.data.purchase_receipts = {"r-starter": "starter"}
	real.house_place(room.id, "sofa", room.slots[3].items[0])
	app.save()
	var preview_dir: String = app.preview_dir
	check(preview_dir == qa_root.path_join("preview"), "a test save keeps its preview beside it")
	check(app.iap.can_buy("coins_600"), "outside the preview the store sells")
	var home_page = app.page

	# Settings -> Preview purchases, a moment after the player's last save.
	# The save written on entry is the boundary: from it to Exit nothing
	# touches the player's save.
	app.popups.settings()
	var settings_root: Control = app.popups.open.back()
	var row := _row_hit(app.popup_layer, "预览付费商品")
	check(row != null, "settings lists Preview purchases")
	fake.calls.clear()
	ad_events = 0
	await create_timer(1.2).timeout
	if row: row.pressed.emit()
	var boundary := FileAccess.get_sha256(real_path)
	var real_json := JSON.stringify(real.data)
	check(FileAccess.get_file_as_string(real_path) == real_json, "on entry the player's game is saved exactly as it is")
	await _frames()
	check(app.preview_active and app.profile != real and app.profile.path == preview_dir.path_join("profile.json"), "the preview runs on its own save in the preview folder")
	var trial: Profile = app.profile
	check(int(trial.data.unlocked) == 7 and trial.data.stars == real.data.stars and trial.data.coins == real.data.coins and trial.data.boosters == real.data.boosters and trial.data.house == real.data.house, "it starts as a copy of the player's progress")
	check(trial.data.purchases.is_empty() and trial.data.purchase_receipts.is_empty() and not trial.data.no_ads, "without the player's orders, receipts or Ad Skip")
	check(app.ads.paused and app.iap.paused and stub.paused and app._real_daily.paused and app.analytics.muted, "ads (down to the AdMob backend), billing, the daily coin task and reports pause")
	check(_in_frame(app) and app.page_name == "home" and app.page != home_page, "the preview's own home page, in a frame under a banner")
	check(is_instance_valid(home_page) and not home_page.visible and not settings_root.visible, "the player's home and settings wait hidden")
	check(not app.popups.preview_info.is_empty(), "the panel is open")

	# No checkout, restore or store query while it runs.
	var before_popups: int = app.popups.open.size()
	check(not app.iap.can_buy("coins_600"), "nothing can be bought in the preview")
	app.popups.purchase("coins_600")
	app.popups.restore_purchases()
	check(app.popups.open.size() == before_popups, "a buy or restore button opens nothing in the preview")
	var restored := []
	app.iap.restore(func(list, ok): restored.append(ok))
	check(restored == [false], "restore is off in the preview")
	app.iap._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	app.iap._query_store()
	check(fake.calls.is_empty(), "the preview makes no billing call (buy, restore, resume, reconnect)")

	# Each product, granted to the preview save exactly as bought.
	var claims := _buttons(app.popups.preview_info.root, "预览领取", [])
	var on_sale: Array = app.profile.shop_products()
	check(claims.size() == on_sale.size() and on_sale.size() == 7, "the panel shows the seven products on sale (%d)" % claims.size())
	for i in mini(claims.size(), on_sale.size()):
		var product: Dictionary = on_sale[i]
		var p: Profile = app.profile
		var coins: int = p.data.coins
		var units := _units(p)
		var shown: int = app.popups.open.size()
		claims[i].pressed.emit()
		await _frames(1)
		var want_units := 0
		for k in product.get("boosters", {}):
			want_units += int(product.boosters[k])
		check(p.data.coins == coins + int(product.get("coins", 0)) and _units(p) == units + want_units, "%s: preview gets exactly its coins and items" % product.id)
		check(app.popups.open.size() == shown + 1, "%s: the purchase thanks are shown" % product.id)
		app.popups.close({"root": app.popups.open.back()})
		await _frames(1)
	check(app.profile.data.no_ads, "Permanent Ad Skip is on in the preview")
	var again: int = app.profile.data.coins
	var starter_at := on_sale.map(func(q): return q.id).find("starter")
	claims[starter_at].pressed.emit()
	await _frames(1)
	check(app.profile.data.coins == again + int(app.profile.iap("starter").coins), "a one-time pack can be tried again")
	app.popups.close({"root": app.popups.open.back()})
	await _frames(1)

	# The seven ad rewards pay at once with Ad Skip, into the preview save.
	for offer in OFFERS:
		var p: Profile = app.profile
		var value: int = p.data.coins + p.lives(app.now()) + _units(p)
		var entry := _button(app.popups.preview_info.root, offer[0])
		check(entry != null, "%s: the panel has its button" % offer[0])
		if entry: entry.pressed.emit()
		await _frames(1)
		if offer[1] != "":
			var pill := _button(app.popups.open.back(), offer[1])
			check(pill != null, "%s: its popup offers the free reward" % offer[0])
			value = p.data.coins + p.lives(app.now()) + _units(p)
			if pill: pill.pressed.emit()
			await _frames(1)
		var paid: bool = p.data.coins + p.lives(app.now()) + _units(p) > value or (offer[0] == "看广告复活" and app.popups.open.back() == app.popups.preview_info.root)
		check(paid, "%s: Ad Skip pays in the preview" % offer[0])
		while app.popups.open.size() > 1 and app.popups.open.back() != app.popups.preview_info.root:
			app.popups.close({"root": app.popups.open.back()})
		await _frames(1)
	check(ad_events == 0 and fake.calls.is_empty(), "no ad event or billing call from the preview")
	check(JSON.stringify(real.data) == real_json and FileAccess.get_sha256(real_path) == boundary, "products and rewards stay in the preview")

	# Closing the panel keeps the preview; its settings entry reopens the panel.
	var panel_close: BaseButton = app.popups.preview_info.get("close")
	if panel_close: panel_close.pressed.emit()
	await _frames()
	check(app.preview_active and app.popups.preview_info.is_empty() and _in_frame(app), "closing the panel keeps the preview going")
	app.popups.settings()
	var inner := _row_hit(app.popup_layer, "预览付费商品")
	if inner: inner.pressed.emit()
	await _frames()
	check(app.preview_active and app._real_profile == real and app.profile == trial and not app.popups.preview_info.is_empty(), "inside the preview its settings entry reopens the panel, no second preview")
	var products_button: BaseButton = _bar(app).find_child("PreviewProducts", true, false) if _bar(app) else null
	app.popups.close_all()
	await _frames()
	if products_button: products_button.pressed.emit()
	await _frames()
	check(not app.popups.preview_info.is_empty() and app.profile == trial, "the banner reopens the panel too")
	app.popups.close_all()
	await _frames()

	# The preview's current level, played to the end on the preview save.
	var current := int(trial.data.unlocked)
	app.goto("game", {"level": current - 1})
	await _frames(3)
	check(app.page_name == "game" and _in_frame(app), "a level opens in the preview, under the banner")
	var view = app.page.view
	_solve(view.state)
	check(view.state.is_won(), "level %d is won by its own moves" % current)
	var coins_before: int = trial.data.coins
	view._show_win()
	await _frames()
	check(int(trial.data.unlocked) == current + 1 and int(trial.data.stars.get(str(current), 0)) > 0 and trial.data.coins > coins_before, "the win counts in the preview save")
	var trial_disk = JSON.parse_string(FileAccess.get_file_as_string(trial.path))
	check(int(trial_disk.unlocked) == current + 1, "and is saved there")

	# The house, decorated with preview coins.
	app.goto("house")
	await _frames(3)
	var hp = app.page
	var rug: Dictionary = room.slots[7].items[0]
	var coins_house: int = trial.data.coins
	hp._show_preview("rug", String(rug.id), -1)
	hp._buy("rug")
	hp._stow("sofa")
	await _frames()
	check(_in_frame(app) and trial.house_slot(room.id, "rug").get("item", "") == rug.id and trial.data.coins == coins_house - int(rug.price) and trial.house_stowed(room.id, "sofa"), "the house is decorated in the preview")
	# #12: too few coins, then the drawer closed at once: no late jump to the
	# coin shop. Left open, the shop still follows the note.
	if app.uses_unified_shop():
		var coins_kept: int = trial.data.coins
		trial.data.coins = 0
		var dear: Dictionary = room.slots[7].items[1]
		hp._show_preview("rug", String(dear.id), -1)
		hp._buy("rug")
		await create_timer(0.08).timeout
		hp._close_panel()
		await create_timer(1.0).timeout
		check(app.page_name == "house", "closing the drawer calls off the coin-shop jump (%s)" % app.page_name)
		hp._show_preview("rug", String(dear.id), -1)
		hp._buy("rug")
		await create_timer(1.0).timeout
		check(app.page_name == "shop", "with the drawer left open the coin shop still follows (%s)" % app.page_name)
		trial.data.coins = coins_kept
		app.goto("house")
		await _frames(3)
		hp = app.page

	# The map and the shop stay in the preview too; the shop sells nothing.
	app.goto("map")
	await _frames(2)
	check(app.page_name == "map" and _in_frame(app), "the map, under the banner")
	app.open_shop("coins")
	await _frames(2)
	check(app.page_name == "shop" and _in_frame(app) and not app.iap.can_buy("coins_600"), "the shop, under the banner, sells nothing")
	app.set_language("en")
	await _frames()
	check(Lang.code == "en" and String(real.data.settings.lang) == "zh" and _in_frame(app), "a language picked in the preview is the preview's")
	check(JSON.stringify(real.data) == real_json and FileAccess.get_sha256(real_path) == boundary, "after a level, decorating and four pages the player's save is untouched")

	# Exit from the banner: the player's own home and settings, as they were.
	var left_over := []
	_all_buttons(app.page, left_over)
	if is_instance_valid(app._shop_source): _all_buttons(app._shop_source, left_over)
	for r in app.popups.open: _all_buttons(r, left_over)
	if _bar(app): _all_buttons(_bar(app), left_over)
	var leave := _exit_button(app)
	check(leave != null and left_over.size() > 10, "the banner has Exit")
	if leave: leave.pressed.emit()
	check(not app.preview_active and app.profile == real and app.page == home_page and app.page_name == "home" and home_page.visible, "Exit brings back the player's own home page")
	check(settings_root.visible and app.popups.open == [settings_root], "and their settings popup, as it was")
	check(_bar(app) == null and app.page.scale == Vector2.ONE and app.popup_layer.scale == Vector2.ONE, "the banner and frame are gone")
	check(Lang.code == "zh", "the player's language is back")
	var gone := true
	for b in left_over:
		gone = gone and (not is_instance_valid(b) or (not b.is_visible_in_tree() and b.disabled and b.pressed.get_connections().is_empty()))
	check(gone, "every page, popup and banner button of the preview is off screen and cut off")
	for b in left_over:
		if is_instance_valid(b): b.pressed.emit()
	check(not app.preview_active and app.popups.open == [settings_root] and app.page == home_page, "left-over taps do nothing")
	check(JSON.stringify(real.data) == real_json and FileAccess.get_sha256(real_path) == boundary, "the player's save is exactly the one written on entry")
	await _frames()
	check(not app.ads.paused and not app.iap.paused and not stub.paused and not app.daily_coins.paused and not app.analytics.muted, "ads, billing, the daily coin task and reports resume")
	check(fake.calls == ["details", "purchases"], "the store query asked for meanwhile runs once after the preview")
	check(not DirAccess.dir_exists_absolute(preview_dir), "Exit deletes the preview save")
	var after := []
	app.ads.show_rewarded("life", func(ok): after.append(ok))
	check(after == [true] and stub.shows == 1 and ad_events == 1, "a rewarded video plays and is reported again after the preview")
	check(app.ads.privacy_options_required(), "the ad consent choice is still offered after the preview")
	ad_events = 0
	stub.shows = 0
	real_json = JSON.stringify(real.data)
	app.popups._preview_claim("coins_600")
	app.popups._preview_offer("life")
	check(JSON.stringify(real.data) == real_json and app.popups.open == [settings_root], "a stale panel action cannot reach the player's save")
	app.popups.close_all()

	# A video the player started before the preview pays them, after it.
	real.data.lives = 0
	real.data.lives_at = app.now()
	app.save()
	app.popups.lives()
	stub.hold = true
	var video := _button(app.popups.open.back(), "看广告 +1 体力")
	check(video != null, "out of lives, the lives popup offers a video")
	if video: video.pressed.emit()
	check(stub.shows == 1 and stub.pending.is_valid(), "the video is playing")
	app.popups.preview_purchases()
	await _frames()
	real_json = JSON.stringify(real.data)
	boundary = FileAccess.get_sha256(real_path)
	var trial2: Profile = app.profile
	var trial_json := JSON.stringify(trial2.data)
	stub.finish(true)
	await _frames()
	check(app.preview_active and JSON.stringify(real.data) == real_json and FileAccess.get_sha256(real_path) == boundary and JSON.stringify(trial2.data) == trial_json and ad_events == 0, "its reward waits: neither save changes during the preview")
	leave = _exit_button(app)
	if leave: leave.pressed.emit()
	await _frames()
	var disk = JSON.parse_string(FileAccess.get_file_as_string(real_path))
	check(int(real.data.lives) == 1 and int(disk.lives) == 1 and ad_events == 1, "after Exit it pays the player's save, once")
	stub.hold = false
	app.popups.close_all()

	# The daily coin task's video, likewise.
	var task = app.daily_coins
	task._request += 1
	task._watching = true
	var request: int = task._request
	app.popups.preview_purchases()
	await _frames()
	real_json = JSON.stringify(real.data)
	boundary = FileAccess.get_sha256(real_path)
	var coins_now: int = real.data.coins
	task._completed("earned", request)
	await _frames()
	check(JSON.stringify(real.data) == real_json and FileAccess.get_sha256(real_path) == boundary, "a daily coin video landing in the preview waits")
	var exit_panel := _button(app.popups.preview_info.root, "退出预览")
	check(exit_panel != null, "the panel has Exit too")
	if exit_panel: exit_panel.pressed.emit()
	await _frames()
	check(not app.preview_active and real.data.coins == coins_now + task.amount(), "then pays the player, once")
	app.popups.close_all()

	# Without Ad Skip a reward shows no ad and pays nothing.
	app.popups.preview_purchases()
	await _frames(1)
	var life := _button(app.popups.preview_info.root, "体力不足")
	if life: life.pressed.emit()
	await _frames(1)
	var ad_pill := _button(app.popups.open.back(), "看广告 +1 体力")
	check(ad_pill != null and ad_pill.visible, "the reward button is shown in the preview")
	stub.shows = 0
	ad_events = 0
	if ad_pill: ad_pill.pressed.emit()
	await _frames(1)
	check(app.profile.lives(app.now()) == 0 and ad_events == 0 and stub.shows == 0, "without Ad Skip nothing is paid and no ad plays")
	var daily := _button(app.popups.preview_info.root, "每日广告金币")
	var preview_coins_now: int = app.profile.data.coins
	if daily: daily.pressed.emit()
	await _frames(1)
	check(app.profile.data.coins == preview_coins_now, "daily ad coins pay nothing without Ad Skip")
	leave = _exit_button(app)
	if leave: leave.pressed.emit()
	await _frames()

	# A level in play is never swapped out: no entry in its settings.
	app.goto("game", {"level": 0})
	await _frames(3)
	app.popups.settings()
	check(_row_hit(app.popup_layer, "预览付费商品") == null, "a level's settings have no preview entry")
	app.enter_preview()
	check(not app.preview_active and app.profile == real, "and a level in play is never swapped out")
	app.popups.close_all()
	app.goto("home")
	await _frames()
	app.queue_free()
	await _frames()

	# A preview cut short by closing the game is gone at the next start.
	DirAccess.make_dir_recursive_absolute(preview_dir)
	var left := FileAccess.open(preview_dir.path_join("profile.json"), FileAccess.WRITE)
	left.store_string(JSON.stringify({"coins": 999999, "no_ads": true}))
	left.close()
	var again_app = await _fixture("main")
	check(not DirAccess.dir_exists_absolute(preview_dir), "a leftover preview is deleted at start")
	check(not again_app.preview_active and int(again_app.profile.data.unlocked) == 7 and not again_app.profile.data.no_ads and again_app.profile.data.purchases.has("starter"), "the game starts on the player's own save")
	again_app.queue_free()
	await _frames()

	# A level in play, the shop opened over it, the preview opened from that
	# shop. Too few preview coins for a revive opens the preview's own coin
	# tab; Exit brings back the player's shop with their level behind it.
	var shop_app = await _fixture("shop")
	var player: Profile = shop_app.profile
	var bill: FakeClient = shop_app.iap._client
	shop_app.goto("game", {"level": 1})
	await _frames(3)
	var level_page = shop_app.page
	var level_state = level_page.view.state
	shop_app.open_shop("coins")
	await _frames()
	var real_shop = shop_app.page
	var shop_entry: Button = real_shop.find_child("PreviewPurchases", true, false)
	if shop_entry: shop_entry.pressed.emit()
	await _frames()
	var player_data := JSON.stringify(player.data)
	var player_hash := FileAccess.get_sha256(player.path)
	check(shop_app.preview_active and shop_app.page_name == "shop" and shop_app.page != real_shop and _in_frame(shop_app), "from the shop the preview opens on its own coin shop")
	check(not real_shop.visible and not level_page.visible and is_instance_valid(level_page), "the player's shop and the level behind it wait hidden")
	var price := int(shop_app.economy.revive_price)
	shop_app.profile.data.coins = 0
	for word in ["道具不足", "体力不足", "看广告复活"]:
		var demo := _button(shop_app.popups.preview_info.root, word)
		if demo: demo.pressed.emit()
		await _frames(1)
	check(shop_app.popups.open.size() == 4, "three demo popups are open over the panel")
	var coin_revive := _button(shop_app.popups.open.back(), Lang.t("%d 金币复活") % price)
	check(coin_revive != null, "the revive demo offers a coin revive")
	if coin_revive: coin_revive.pressed.emit()
	await _frames()
	check(shop_app.preview_active and shop_app.page_name == "shop" and shop_app.profile != player and _in_frame(shop_app), "too few preview coins opens the preview's coin tab, still in the preview")
	var stale := []
	_all_buttons(shop_app.page, stale)
	for r in shop_app.popups.open: _all_buttons(r, stale)
	if _bar(shop_app): _all_buttons(_bar(shop_app), stale)
	leave = _exit_button(shop_app)
	if leave: leave.pressed.emit()
	# Wall clock here: the player's pages may refresh the full-lives time once
	# frames run, so the save is compared at once and the file after.
	player_data = JSON.stringify(player.data)
	check(not shop_app.preview_active and shop_app.profile == player and shop_app.page == real_shop and real_shop.visible and shop_app._shop_source == level_page and not level_page.visible, "Exit brings back the player's shop, their level still behind it")
	gone = true
	for b in stale:
		gone = gone and (not is_instance_valid(b) or (not b.is_visible_in_tree() and b.disabled and b.pressed.get_connections().is_empty()))
	check(stale.size() > 20 and gone, "every page, popup and banner button of the preview is off screen and cut off")
	var open_now: int = shop_app.popups.open.size()
	for b in stale:
		if is_instance_valid(b): b.pressed.emit()
	check(shop_app.popups.open.size() == open_now and not shop_app.preview_active and shop_app.page == real_shop, "left-over taps open nothing")
	check(JSON.stringify(player.data) == player_data, "left-over taps take nothing from the player's save")
	await _frames()
	check(FileAccess.get_sha256(player.path) == player_hash, "and the save file is the one written on entry")
	var wallet := [player.data.coins, int(player.data.lives), player.data.boosters.duplicate()]
	shop_app.shop_back()
	await _frames()
	check(shop_app.page == level_page and level_page.visible and level_page.view.state == level_state and not level_state.is_finished(), "Back returns to the level in play, untouched")
	check([player.data.coins, int(player.data.lives), player.data.boosters] == wallet and FileAccess.get_sha256(player.path) == player_hash, "lives and wallet as they were")
	shop_app.goto("home")
	await _frames()
	var player_coins: int = player.data.coins

	# Play results that land while the preview runs (the answer to a store
	# query sent before it, an order update) wait for it to end.
	var key := Crypto.new().generate_rsa(2048)
	shop_app.iap._verification_key = key
	shop_app.iap._package_name = "org.example.preview"
	bill.calls.clear()
	shop_app.iap._query_store()
	check(bill.calls == ["details", "purchases"], "a store query is on its way")
	bill.calls.clear()
	shop_app.popups.preview_purchases()
	await _frames(1)
	player_data = JSON.stringify(player.data)
	player_hash = FileAccess.get_sha256(player.path)
	var shown_now: int = shop_app.popups.open.size()
	var preview_coins: int = shop_app.profile.data.coins
	var coins600 := _order(key, "coins_600", "order-a")
	var ad_skip := _order(key, "no_ads", "order-b")
	shop_app.iap._on_purchases_query({"response_code": 0, "purchases": [coins600]})
	shop_app.iap._on_purchase_updated({"response_code": 0, "purchases": [ad_skip]})
	await _frames(1)
	check(JSON.stringify(player.data) == player_data and FileAccess.get_sha256(player.path) == player_hash, "Play results landing in the preview leave the player's save as it was")
	check(bill.calls.is_empty(), "nothing is consumed or acknowledged during the preview")
	check(shop_app.popups.open.size() == shown_now and shop_app.profile.data.coins == preview_coins and not shop_app.profile.data.no_ads, "no thanks popup, and nothing reaches the preview save either")
	var exit_shop := _button(shop_app.popups.preview_info.root, "退出预览")
	if exit_shop: exit_shop.pressed.emit()
	await _frames()
	var want := player_coins + int(shop_app.profile.iap("coins_600").get("coins", 0))
	check(not shop_app.preview_active and player.data.coins == want and player.data.no_ads, "after Exit both orders reach the player's save")
	check(bill.calls == ["consume order-a", "ack order-b"], "each is consumed or acknowledged exactly once")
	check(shop_app.popups.open.size() > 0 and shop_app.popups.open.back().is_inside_tree(), "and their thanks show once the preview has ended")
	shop_app.iap._on_purchases_query({"response_code": 0, "purchases": [coins600, ad_skip]})
	shop_app.iap._on_purchase_updated({"response_code": 0, "purchases": [coins600]})
	check(player.data.coins == want and bill.calls.size() == 2, "a repeat neither pays nor settles twice")
	shop_app.popups.close_all()

	# The player's orders and Ad Skip stay theirs: a new preview starts without them.
	shop_app.popups.preview_purchases()
	await _frames(1)
	check(shop_app.preview_active and not shop_app.profile.data.no_ads and shop_app.profile.data.purchase_receipts.is_empty() and shop_app.profile.data.purchases.is_empty(), "a new preview has none of the player's orders")
	var skip_at: int = shop_app.profile.shop_products().map(func(q): return q.id).find("no_ads")
	var claim_buttons := _buttons(shop_app.popups.preview_info.root, "预览领取", [])
	check(skip_at >= 0 and skip_at < claim_buttons.size(), "the panel has an Ad Skip claim button")
	if skip_at >= 0 and skip_at < claim_buttons.size(): claim_buttons[skip_at].pressed.emit()
	await _frames(1)
	check(shop_app.profile.data.no_ads, "the preview claims Ad Skip on its own save")
	player_data = _steady(player.data)
	leave = _exit_button(shop_app)
	if leave: leave.pressed.emit()
	await _frames()
	check(player.data.no_ads and _steady(player.data) == player_data, "the player's own receipts and Ad Skip are as before" + _changed(player_data, player.data))
	shop_app.popups.close_all()

	# A pending order and Restore behave as before once the preview is over.
	bill.response = 0
	var results := []
	shop_app.iap.buy("coins_3300", func(r): results.append(r))
	shop_app.popups.preview_purchases()
	await _frames(1)
	shop_app.iap._on_purchase_updated({"response_code": 0, "purchases": [_order(key, "coins_3300", "order-c", 2)]})
	check(results.is_empty(), "a pending order's answer waits for the preview to end")
	exit_shop = _button(shop_app.popups.preview_info.root, "退出预览")
	if exit_shop: exit_shop.pressed.emit()
	await _frames()
	check(results == [Store.Result.PENDING] and player.data.coins == want, "then it is reported as pending, nothing paid")
	var restored_now := []
	bill.calls.clear()
	shop_app.iap.restore(func(list, ok): restored_now.append([list, ok]))
	# Play lists Ad Skip as acknowledged by now.
	ad_skip.is_acknowledged = true
	shop_app.iap._on_purchases_query({"response_code": 0, "purchases": [ad_skip]})
	check(bill.calls == ["purchases"] and restored_now.size() == 1 and restored_now[0][1] and Array(restored_now[0][0]).has("no_ads"), "Restore works after the preview")
	shop_app.queue_free()
	await _frames()

	var report := {"checks": checks, "failures": failures.size(), "errors": failures}
	print(JSON.stringify(report))
	quit(0 if failures.is_empty() else 1)
