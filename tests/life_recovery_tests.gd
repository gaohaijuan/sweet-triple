extends SceneTree
## Actual App, GameView, Popups and Profile; only the native ad callback is injected.

const Profile = preload("res://scripts/meta/profile.gd")

class ControlledAds extends Node:
	var busy := false
	var calls := 0
	var callback := Callable()
	func show_rewarded(_kind: String, done: Callable) -> void:
		calls += 1
		busy = true
		callback = func(ok: bool):
			busy = false
			done.call(ok)
	func can_offer_rewarded(_placement := "") -> bool: return true
	func show_interstitial(done: Callable) -> void: done.call()
	func privacy_options_required() -> bool: return false
	func show_privacy_options() -> void: pass

var checks := 0
var failures: Array[String] = []
var qa_root := ""
var report_path := ""
var fixture_index := 0

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--life-qa-root="):
			qa_root = argument.trim_prefix("--life-qa-root=")
		elif argument.begins_with("--report="):
			report_path = argument.trim_prefix("--report=")
	if qa_root == "":
		push_error("Dedicated --life-qa-root directory required")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(qa_root)
	call_deferred("_run")

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok: failures.append(what)

func _button(node: Node, word: String) -> BaseButton:
	if node.is_queued_for_deletion(): return null
	if node is BaseButton:
		for child in node.get_children():
			if child is Label and child.text.contains(word): return node
	for child in node.get_children():
		var result := _button(child, word)
		if result != null: return result
	return null

func _circle(node: Node) -> BaseButton:
	if node.is_queued_for_deletion(): return null
	if node is BaseButton and node.size.is_equal_approx(Vector2(120, 120)): return node
	for child in node.get_children():
		var result := _circle(child)
		if result != null: return result
	return null

func _home_life_hit(node: Node) -> BaseButton:
	if node.get_script() != null and node.get_script().resource_path.ends_with("/currency_bar.gd"):
		for child in node.get_children():
			if child is BaseButton and child.size.is_equal_approx(Vector2(364, 117)): return child
	for child in node.get_children():
		var result := _home_life_hit(child)
		if result != null: return result
	return null

func _lost_from_legal_picks(state) -> bool:
	for step in 200:
		if state.is_finished(): return state.is_lost()
		var counts := {}
		for id in state.tray:
			var kind: int = state.tiles[id].type
			counts[kind] = int(counts.get(kind, 0)) + 1
		var choices: Array = state.board_tiles().filter(func(tile): return state.can_pick(tile.id))
		choices.sort_custom(func(a, b):
			var ac := int(counts.get(int(a.type), 0))
			var bc := int(counts.get(int(b.type), 0))
			return int(a.id) < int(b.id) if ac == bc else ac < bc)
		if choices.is_empty(): return state.is_lost()
		state.pick(int(choices[0].id))
	return false

func _fixture(lives: int, lost := true, coins := 400):
	fixture_index += 1
	var app = load("res://scenes/app.tscn").instantiate()
	# Even a test invocation without --profile must never load the player save.
	app.debug_args = {"profile": qa_root.path_join("bootstrap-profile.json"), "page": "home"}
	root.add_child(app)
	await process_frame
	app.popups.close_all()
	# These cases test paying for and recovering lives on authored level 6;
	# keep the grace period at its old five levels so level 6 still costs one.
	app.economy.lives.free_until_level = 5
	app.profile = Profile.new(app.economy, qa_root.path_join("case-%d-profile.json" % fixture_index))
	app.profile.data = app.profile._fresh(app.now())
	app.profile.data.unlocked = 6
	app.profile.data.coins = coins
	app.profile.data.lives = lives
	app.profile.data.lives_at = app.now()
	app.profile.data.settings.lang = "zh"
	app.profile.data.settings.lang_chosen = true
	app.profile.data.settings.music = false
	app.profile.data.settings.sfx = false
	app.profile.ads_off = false
	load("res://scripts/core/lang.gd").use("zh")
	app.apply_settings()
	app.ads.queue_free()
	app.ads = ControlledAds.new()
	app.add_child(app.ads)
	if lost:
		app.goto("game", {"level": 5})
		await process_frame
		check(_lost_from_legal_picks(app.page.view.state), "authored level 6 reaches a real loss by legal picks")
		app.page.view._show_lose()
		await create_timer(0.4).timeout
	else:
		app.goto("home")
		await process_frame
	return app

## Picks takeable desserts of kinds not yet in the tray until one slot is
## left (so no pair can be finished). False when the board runs out first.
func _fill_distinct(view) -> bool:
	for step in 40:
		var st = view.state
		if st.capacity() - st.tray.size() == 1:
			await create_timer(0.05).timeout
			return true
		var kinds := {}
		for id in st.tray:
			kinds[int(st.tiles[id].type)] = true
		var pick := -1
		for id in st.tiles:
			var t: Dictionary = st.tiles[id]
			if t.place == "board" and int(t.get("twin", -1)) < 0 and not kinds.has(int(t.type)) and st.can_pick(id):
				pick = id
				break
		if pick < 0:
			return false
		view._pick(pick)
		await create_timer(0.02).timeout
	return false

func _restart(app) -> BaseButton:
	var restart := _button(app.popup_layer, "重新开始")
	check(restart != null, "actual failure/pause restart button exists")
	if restart != null: restart.pressed.emit()
	return restart

func _press_start(app) -> bool:
	var start := _button(app.popup_layer, "开始")
	if start == null: return false
	start.pressed.emit()
	var page_id: int = app.page.get_instance_id()
	start.pressed.emit()
	check(app.page.get_instance_id() == page_id, "same start button cannot create two new attempts")
	return true

func _saved_lives(app) -> int:
	var saved := Profile.new(app.economy, app.profile.path)
	saved.load_or_create(app.now())
	return saved.lives(app.now())

func _dispose(app) -> void:
	app.ads.callback = Callable()
	app.popups.close_all()
	app.queue_free()
	await process_frame
	await process_frame

func _run() -> void:
	var app = await _fixture(1)
	var old_view = app.page.view
	_restart(app)
	check(app.profile.lives(app.now()) == 0, "last life is charged once when abandoning the lost attempt")
	var ad := _button(app.popup_layer, "+1 体力")
	check(ad != null, "restart with no lives opens actual recovery popup")
	ad.pressed.emit()
	var failed: Callable = app.ads.callback
	failed.call(false)
	check(app.profile.lives(app.now()) == 0 and not ad.disabled and _button(app.popup_layer, "开始") == null, "failed/closed video grants nothing and allows retry without starting")
	ad.pressed.emit()
	failed.call(true)
	check(app.profile.lives(app.now()) == 0, "late callback from failed video cannot recover a life")
	app.ads.callback.call(true)
	app.ads.callback.call(true)
	check(app.profile.lives(app.now()) == 1 and _saved_lives(app) == 1, "completed recovery grants one life and persists before continuing")
	check(_button(app.popup_layer, "开始") != null, "recovery resumes the same-level start prompt")
	old_view._give_up("restart")
	check(app.profile.lives(app.now()) == 1, "old failed board cannot deduct the newly recovered life")
	if _press_start(app):
		await process_frame
		check(app.page_name == "game" and app.page.view.level_index == 5 and not app.page.view.state.started() and app.profile.lives(app.now()) == 1, "new same-level attempt starts without paying the old failure again")
		check(app.page.view.gifts.size() == 1 and app.profile.gift_count(6) == 0, "genuine failure still grants one consumed retry gift")
		check(_lost_from_legal_picks(app.page.view.state), "new attempt can reach another real loss")
		app.page.view._show_lose()
		await create_timer(0.4).timeout
		_restart(app)
		check(app.profile.lives(app.now()) == 0, "a later genuine failed attempt still costs its own life")
	await _dispose(app)

	app = await _fixture(2)
	var stale := _restart(app)
	stale.pressed.emit()
	check(app.profile.lives(app.now()) == 1 and app.popups.open.size() == 1, "duplicate old failure restart settles once and opens one start prompt")
	await _dispose(app)

	app = await _fixture(1)
	old_view = app.page.view
	_restart(app)
	var cancel := _circle(app.popups.open.back())
	check(cancel != null, "recovery close control exists")
	cancel.pressed.emit()
	await process_frame
	check(app.profile.lives(app.now()) == 0 and app.page.view == old_view and not app.popups.is_open(), "cancelling recovery never automatically starts a level")
	old_view._on_pause()
	_restart(app)
	check(app.profile.lives(app.now()) == 0 and _button(app.popup_layer, "+1 体力") != null, "retry after cancelling recovery does not repay the old failure")
	await _dispose(app)

	app = await _fixture(0, false)
	var home_hit := _home_life_hit(app.page)
	check(home_hit != null, "actual home life pill hit target exists")
	home_hit.pressed.emit()
	ad = _button(app.popup_layer, "+1 体力")
	ad.pressed.emit()
	app.ads.callback.call(true)
	check(app.profile.lives(app.now()) == 1 and _saved_lives(app) == 1 and app.page_name == "home" and _button(app.popup_layer, "开始") == null, "home life recovery remains valid without starting a level")
	await _dispose(app)

	app = await _fixture(1, true, 200)
	for index in 5: app.profile.note_ad("life", app.now())
	_restart(app)
	ad = _button(app.popup_layer, "+1 体力")
	ad.pressed.emit()
	check(ad.disabled and app.ads.calls == 0 and app.profile.lives(app.now()) == 0, "daily exhausted life offer does not call ads or grant a life")
	_button(app.popup_layer, "补满体力").pressed.emit()
	check(app.profile.lives(app.now()) == 5 and app.profile.data.coins == 0 and _saved_lives(app) == 5 and _button(app.popup_layer, "开始") != null, "coin refill persists full lives and resumes same-level start")
	if _press_start(app):
		await process_frame
		check(app.page.view.level_index == 5 and app.profile.lives(app.now()) == 5, "coin-refilled retry does not charge old failure twice")
	await _dispose(app)

	app = await _fixture(1, true, 199)
	_restart(app)
	_button(app.popup_layer, "补满体力").pressed.emit()
	check(app.profile.lives(app.now()) == 0 and app.profile.data.coins == 199 and _button(app.popup_layer, "开始") == null, "insufficient refill coins do not resume or mutate the wallet")
	await _dispose(app)

	app = await _fixture(1, false)
	app.popups.level_start(5)
	app.profile.data.lives = 0
	var start := _button(app.popup_layer, "开始")
	start.pressed.emit()
	check(app.page_name == "home" and app.profile.lives(app.now()) == 0 and _button(app.popup_layer, "+1 体力") != null, "start confirmation rechecks lives instead of bypassing admission")
	await _dispose(app)
	# Baseline 61: hidden easing after losing the same level again and again.
	const GS = preload("res://scripts/core/game_state.gd")
	for case in [[1, false, GS.TRAY_SIZE, 1], [2, false, GS.TRAY_SIZE + 1, 1], [4, false, GS.TRAY_SIZE + 1, 2], [2, true, GS.TRAY_SIZE + 1, 2]]:
		app = await _fixture(5, false)
		app.profile.data.failures = {"level": 6, "count": case[0], "gift_pending": false, "reason": "tray"}
		app.goto("game", {"level": 5, "start_boosters": {"extra_slot": case[1]}})
		await process_frame
		var v = app.page.view
		check(v.state.tray_size == case[2] and v.revives_left == case[3], "%d losses (extra slot bought: %s) ease to %d slots, %d revives" % case)
		await _dispose(app)
	# Baseline 61, our own way: the one-time rescue lesson on move-out.
	app = await _fixture(5, false)
	app.goto("game", {"level": 1})
	await process_frame
	check(await _fill_distinct(app.page.view) and app.page.view.rescue_layer == null, "level 2 never shows the rescue lesson")
	await _dispose(app)
	app = await _fixture(5, false)
	app.goto("game", {"level": 2})
	await process_frame
	var rv = app.page.view
	var stock: int = app.profile.booster_count("move_out")
	check(await _fill_distinct(rv), "level 3 reaches one free slot with no pair to finish")
	await create_timer(0.9).timeout
	check(rv.rescue_layer != null and int(rv.gifts.get("move_out", 0)) == 1 and not bool(app.profile.data.get("rescue_taught", false)), "about to be stuck: the screen dims around a free move-out (not yet counted as taught)")
	# #3: leaving before the move-out keeps the lesson for next time.
	rv.start_level(2)
	await process_frame
	check(rv.rescue_layer == null and int(rv.gifts.get("move_out", 0)) == 0, "restarting drops the unused lesson and its free use")
	check(await _fill_distinct(rv), "level 3 again reaches one free slot")
	await create_timer(0.9).timeout
	check(rv.rescue_layer != null and int(rv.gifts.get("move_out", 0)) == 1, "an unfinished lesson is taught again, with its free use")
	if rv.rescue_layer != null:
		var tap := InputEventMouseButton.new()
		tap.button_index = MOUSE_BUTTON_LEFT
		tap.pressed = false
		tap.position = Vector2(540, 700) - rv.rescue_layer.global_position
		rv.rescue_layer.gui_input.emit(tap)
		check(rv.rescue_layer != null and rv.state.hold.is_empty(), "taps elsewhere do nothing during the lesson")
		var tray_before: int = rv.state.tray.size()
		tap.position = rv.booster_buttons.move_out.button.get_global_rect().get_center() - rv.rescue_layer.global_position
		var layer: Control = rv.rescue_layer
		layer.gui_input.emit(tap)
		var touch := InputEventScreenTouch.new()
		touch.pressed = false
		touch.position = tap.position
		layer.gui_input.emit(touch)
		check(rv.rescue_layer == null and rv.state.hold.size() == mini(3, tray_before) and int(rv.gifts.get("move_out", 0)) == 0 and app.profile.booster_count("move_out") == stock, "the move-out key works, free, without touching the inventory")
		check(not app.popups.is_open(), "a tap's second (emulated) event opens no shortage prompt")
	check(bool(app.profile.data.get("rescue_taught", false)) and not rv._rescue_due(), "a finished lesson is taught once per player")
	await _dispose(app)
	# #2: level 1's hand stays until a triple really clears.
	app = await _fixture(5, false)
	app.profile.data.tutorial_done = false
	app.goto("game", {"level": 0})
	await process_frame
	var tv = app.page.view
	var wrong := 0
	for step in 3:
		var kinds := {}
		for id in tv.state.tray:
			kinds[int(tv.state.tiles[id].type)] = true
		for id in tv.state.tiles:
			var t: Dictionary = tv.state.tiles[id]
			if t.place == "board" and not kinds.has(int(t.type)) and tv.state.can_pick(id):
				tv._pick(id)
				wrong += 1
				break
		await create_timer(0.8).timeout
	check(wrong == 3 and tv.hand != null and not tv.tutorial_matched, "three unmatched picks on level 1 keep the hand showing the next step")
	await _dispose(app)
	# #5: a quick first triple must not bring the hand back from an old timer.
	app = await _fixture(5, false)
	app.profile.data.tutorial_done = false
	app.goto("game", {"level": 0})
	await process_frame
	tv = app.page.view
	var by_type := {}
	for id in tv.state.tiles:
		var t: Dictionary = tv.state.tiles[id]
		if t.place == "board" and tv.state.can_pick(id):
			by_type[int(t.type)] = by_type.get(int(t.type), []) + [id]
	var triple: Array = []
	for k in by_type:
		if by_type[k].size() >= 3:
			triple = by_type[k].slice(0, 3)
			break
	for id in triple:
		tv._pick(id)
		await create_timer(0.1).timeout
	await create_timer(1.2).timeout
	check(triple.size() == 3 and tv.tutorial_matched and tv.hand == null, "after a quick first triple the hand stays gone")
	await _dispose(app)
	# #8: the in-game "+1 slot" key. Level 4, first near-stuck: hand + one free use.
	const GS2 = preload("res://scripts/core/game_state.gd")
	app = await _fixture(5, false)
	app.profile.data.rescue_taught = true
	app.goto("game", {"level": 3})
	await process_frame
	var sv = app.page.view
	var slot_stock: int = app.profile.booster_count("extra_slot")
	check(sv.booster_buttons.has("extra_slot") and sv.booster_buttons.extra_slot.button.visible, "the booster row has a +1 slot key")
	check(await _fill_distinct(sv), "level 4 reaches one free slot with no pair to finish")
	await create_timer(0.9).timeout
	check(sv.slot_hand != null and int(sv.gifts.get("extra_slot", 0)) == 1, "near-stuck on level 4: the hand points at +1 slot, one use free")
	sv._on_booster("extra_slot")
	check(sv.state.tray_size == GS2.TRAY_SIZE + 1 and sv.slot_hand == null and int(sv.gifts.get("extra_slot", 0)) == 0 and app.profile.booster_count("extra_slot") == slot_stock and bool(app.profile.data.get("slot_gift_given", false)), "the free +1 slot adds the eighth slot without touching the inventory")
	sv._on_booster("extra_slot")
	check(sv.state.tray_size == GS2.TRAY_SIZE + 1 and not app.popups.is_open(), "one +1 slot per round")
	# #17: once used, the key greys out without the restock "+", even at zero stock.
	app.profile.data.boosters.extra_slot = 0
	sv._refresh_hud()
	var slot_entry: Dictionary = sv.booster_buttons.extra_slot
	check(slot_entry.button.disabled and not slot_entry.badge.visible and slot_entry.button.modulate.a < 0.9, "used +1 slot is greyed with no + badge")
	await _dispose(app)
	# No stock and no gift: the shortage prompt opens.
	app = await _fixture(5, false)
	app.profile.data.boosters.extra_slot = 0
	app.goto("game", {"level": 7})
	await process_frame
	app.page.view._on_booster("extra_slot")
	check(app.popups.is_open() and app.page.view.state.tray_size == GS2.TRAY_SIZE, "+1 slot with no stock opens the shortage prompt")
	await _dispose(app)
	var report := {"checks": checks, "failures": failures.size(), "errors": failures, "environment": "Actual App, authored level-6 GameState, GameView, Popups and saved Profile; injected ad callbacks; isolated QA profiles only"}
	if report_path != "":
		var file := FileAccess.open(report_path, FileAccess.WRITE)
		file.store_string(JSON.stringify(report, "  "))
	print(JSON.stringify(report))
	quit(0 if failures.is_empty() else 1)
