extends SceneTree
## Vibration (1.0.2): matches buzz lightly and firmer with each combo step,
## boosters, refused taps, a win and a loss each have their own buzz, and the
## Settings switch silences every one of them (a pattern under way included);
## switching it back on answers with one short buzz. The phone's vibrator is
## replaced by a recorder; the game-page part runs the actual App from the
## splash on a save in a dedicated --qa-root.

const Sound = preload("res://scripts/game/sound.gd")

var checks := 0
var failures: Array[String] = []
var qa_root := ""
var buzz: Array = []   # [ms, amplitude, ticks_msec]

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

func _wait(s: float) -> void:
	await create_timer(s).timeout

func _record(ms: int, amplitude: float) -> void:
	buzz.append([ms, amplitude, Time.get_ticks_msec()])

func _ms() -> Array:
	return buzz.map(func(b): return int(b[0]))

func _button(node: Node, word: String) -> BaseButton:
	if node.is_queued_for_deletion(): return null
	if node is BaseButton:
		for child in node.get_children():
			if child is Label and child.text == word: return node
	for child in node.get_children():
		var result := _button(child, word)
		if result != null: return result
	return null

func _toggles(node: Node, out: Array) -> Array:
	if node is Button and node.toggle_mode:
		out.append(node)
	for child in node.get_children():
		_toggles(child, out)
	return out

func _run() -> void:
	await _unit()
	await _in_game()
	for f in failures:
		printerr("FAIL: ", f)
	print("haptics_tests: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)

# ------------------------------------------------------------ Sound alone

func _unit() -> void:
	var s = Sound.new()
	root.add_child(s)
	await _frames()
	s.vibrator = _record

	# The 60 ms gap is checked against the engine clock; instead of waiting
	# (a timer made late in a slow frame can fire early), age the last buzz.
	buzz.clear()
	s.haptic_match(1)
	check(_ms() == [15] and is_equal_approx(float(buzz[0][1]), 0.35), "a match: one light 15 ms buzz")
	s.haptic_match(2)
	check(buzz.size() == 1, "a second match within 60 ms is skipped")
	s._last_match_ms -= 100
	s.haptic_match(3)
	check(_ms() == [15, 25], "combo 3 buzzes 25 ms %s" % str(buzz))
	s._last_match_ms -= 100
	s.haptic_match(6)
	s._last_match_ms -= 100
	s.haptic_match(12)
	check(_ms() == [15, 25, 40, 40], "combo 6 and above stay at 40 ms %s" % str(buzz))
	check(buzz.size() == 4 and float(buzz[3][1]) <= 0.85 and float(buzz[3][1]) > float(buzz[0][1]), "firmer with combos, never full strength")

	buzz.clear()
	s.haptic("booster")
	check(_ms() == [30], "a booster: one 30 ms buzz")

	buzz.clear()
	s.haptic("nope")
	check(_ms() == [25], "a refused tap starts at once")
	await _wait(0.2)
	check(_ms() == [25, 25], "and buzzes twice")
	if buzz.size() == 2:
		var gap := int(buzz[1][2]) - int(buzz[0][2])
		check(gap >= 40 and gap <= 200, "with a short pause between (%d ms; timers may fire a frame early)" % gap)

	buzz.clear()
	s.haptic("win")
	await _wait(0.5)
	check(_ms() == [40, 40, 90], "a win: two taps and a longer buzz")
	check(float(buzz.back()[1]) > float(buzz[0][1]), "the last one strongest")

	buzz.clear()
	s.haptic("lose")
	check(_ms() == [120], "a loss: one heavier 120 ms buzz")

	buzz.clear()
	s.haptic("nonsense")
	check(buzz.is_empty(), "an unknown kind does nothing")

	# The switch off: nothing at all.
	s.vibrate_on = false
	buzz.clear()
	s._last_match_ms -= 100
	s.haptic_match(1)
	for k in ["booster", "nope", "win", "lose"]:
		s.haptic(k)
	s.vibrate(30, 0.6)
	await _wait(0.5)
	check(buzz.is_empty(), "with vibration off, nothing buzzes")

	# Off while a win pattern is under way: the rest is dropped.
	s.vibrate_on = true
	buzz.clear()
	s.haptic("win")
	s.vibrate_on = false
	await _wait(0.5)
	check(_ms() == [40], "turning it off stops a pattern under way")

	# A newer pattern replaces the older one.
	s.vibrate_on = true
	buzz.clear()
	s.haptic("win")
	s.haptic("lose")
	await _wait(0.5)
	check(_ms() == [40, 120], "a newer pattern replaces the older")
	s.queue_free()
	await _frames()

# ------------------------------------------------------------ in the game

func _in_game() -> void:
	var path := qa_root.path_join("haptics-profile.json")
	var app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": path, "lang": "zh"}
	root.add_child(app)
	await _frames()
	await _wait(1.8)
	await _frames()
	var agree := _button(app.popups.open.back(), "同意并继续") if not app.popups.open.is_empty() else null
	check(agree != null, "the terms come first")
	if agree == null:
		app.queue_free()
		return
	agree.pressed.emit()
	await _frames(3)
	check(app.page_name == "game", "level 1 opens")
	var view = app.page.view
	check(app.sound.vibrate_on, "vibration is on for a new player")
	app.sound.vibrator = _record

	# Play level 1 by its own moves until the first three-of-a-kind clears.
	buzz.clear()
	var state = view.state
	var guard := 0
	var cleared_before: int = state.board_tiles().size()
	while buzz.is_empty() and not state.is_finished() and guard < 30:
		guard += 1
		var id := -1
		for sid in state.solution:
			if state.tiles[sid].place == "board" and state.can_pick(sid):
				id = sid
				break
		if id < 0:
			break
		view._pick(id)
		await _wait(0.9)
	check(not buzz.is_empty() and int(buzz[0][0]) >= 15 and int(buzz[0][0]) <= 40, "clearing three in the game buzzes (%s)" % str(_ms()))
	check(state.board_tiles().size() < cleared_before, "tiles really left the board")

	# A refused tap.
	buzz.clear()
	var any_id: int = state.board_tiles()[0].id
	view._nudge(any_id)
	await _wait(0.25)
	check(_ms() == [25, 25], "a refused tap buzzes twice")

	# A booster.
	app.profile.data.boosters["shuffle"] = 3
	buzz.clear()
	var used: int = state.boosters_used
	view._on_booster("shuffle")
	await _frames()
	check(state.boosters_used == used + 1, "the shuffle was used")
	check(_ms() == [30], "using a booster buzzes once")
	await _wait(0.5)

	# The Settings switch.
	app.popups.settings()
	await _frames(3)
	var toggles := _toggles(app.popups.open.back(), [])
	check(toggles.size() >= 3, "Settings shows three switches")
	if toggles.size() >= 3:
		var vib: Button = toggles[2]
		vib.button_pressed = false
		await _frames()
		check(not app.sound.vibrate_on and not bool(app.profile.data.settings.vibrate), "switching vibration off is applied and saved")
		buzz.clear()
		view._nudge(any_id)
		view._show_win()
		await _wait(0.6)
		check(buzz.is_empty(), "then a refused tap and a win stay silent")
		vib.button_pressed = true
		await _frames()
		check(app.sound.vibrate_on and bool(app.profile.data.settings.vibrate), "switching it back on is applied and saved")
		check(_ms() == [30], "and answers with one short buzz")
		var disk = JSON.parse_string(FileAccess.get_file_as_string(path))
		check(disk != null and bool(disk.settings.vibrate), "the saved file says on")
	app.queue_free()
	await _frames()
	await _wait(1.0)
