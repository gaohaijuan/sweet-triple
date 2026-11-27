extends SceneTree
## UI regression: an isolated --profile and optional --map-shots directory.
## Exercises actual ScrollContainer input and original map/popup callbacks.

var app
var checks := 0
var failures: Array = []
var results: Array = []
var report_path := ""
var shots := ""
var render_shots := false

func _initialize() -> void:
	var profile := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--profile="):
			profile = argument.trim_prefix("--profile=").replace("\\", "/")
		elif argument.begins_with("--map-report="):
			report_path = argument.trim_prefix("--map-report=")
		elif argument.begins_with("--map-shots="):
			shots = argument.trim_prefix("--map-shots=")
	if not profile.contains("/artifacts/map-scroll-fix/") or not profile.ends_with("-profile.json"):
		push_error("Map UI tests require an isolated map-scroll-fix profile")
		quit(1)
		return
	call_deferred("_run")

func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures.append(description)
		printerr("FAIL: " + description)

func _frames(count := 3) -> void:
	for index in count:
		await process_frame

func _node_button(page, index: int) -> BaseButton:
	for node in page.scroll.get_child(0).get_children():
		if node is BaseButton and int(node.get_meta("level_index", -1)) == index:
			return node
	return null

func _current_center(page, index: int) -> float:
	var button := _node_button(page, index)
	return button.get_global_rect().get_center().y

func _range_end(page) -> float:
	var bar: VScrollBar = page.scroll.get_v_scroll_bar()
	return maxf(0.0, bar.max_value - bar.page)

func _show(level: int, viewport_height: int):
	root.size = Vector2i(1080, viewport_height)
	await _frames()
	app.popups.close_all()
	app.profile.data = app.profile._fresh(app.now())
	app.profile.data.settings.lang = "zh"
	app.profile.data.settings.lang_chosen = true
	app.profile.data.settings.music = false
	app.profile.data.settings.sfx = false
	app.profile.data.privacy_accepted = true
	app.profile.data.unlocked = level
	for index in range(1, level):
		app.profile.data.stars[str(index)] = 3
	# The desktop preview switch must not change this map's progression limits.
	app.unlock_all = true
	app.goto("map")
	await _frames(5)
	return app.page

func _mouse_motion(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	root.push_input(event)

func _wheel(page, direction: MouseButton, count: int) -> void:
	var point: Vector2 = page.scroll.get_global_rect().get_center() + Vector2(400, 0)
	_mouse_motion(point)
	for index in count:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = direction
		event.factor = 4.0
		event.pressed = true
		root.push_input(event)
	await _frames()

func _drag(page, relative_y: float) -> void:
	var point: Vector2 = page.scroll.get_global_rect().get_center() + Vector2(400, 0)
	_mouse_motion(point)
	# Godot's ScrollContainer consumes the mouse stream generated for touch.
	# Enable its supported desktop touchscreen emulation, then send that same
	# stream through this test viewport without moving the system cursor.
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.button_mask = MOUSE_BUTTON_MASK_LEFT
	press.position = point
	press.global_position = point
	press.pressed = true
	root.push_input(press)
	await _frames()
	for index in 6:
		var drag := InputEventMouseMotion.new()
		drag.button_mask = MOUSE_BUTTON_MASK_LEFT
		drag.position = point + Vector2(0, relative_y * (index + 1))
		drag.global_position = drag.position
		drag.relative = Vector2(0, relative_y)
		drag.velocity = Vector2(0, relative_y * 50.0)
		root.push_input(drag)
		OS.delay_msec(20)
		await _frames(1)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = point + Vector2(0, relative_y * 6.0)
	release.global_position = release.position
	release.pressed = false
	root.push_input(release)
	# Include the inertia after release, not only the final drag event.
	await _frames(70)

func _click(point: Vector2) -> void:
	_mouse_motion(point)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = point
		event.global_position = point
		event.pressed = pressed
		root.push_input(event)
		await _frames(1)

func _shot(filename: String) -> void:
	if not render_shots:
		return
	await RenderingServer.frame_post_draw
	var picture := root.get_texture().get_image()
	check(picture.save_png(shots.path_join(filename)) == OK, "Save actual UI screenshot " + filename)

func _case(level: int, viewport_height: int) -> void:
	var page = await _show(level, viewport_height)
	var prefix := "L%d/%dpx " % [level, viewport_height]
	var centre: float = page.scroll.get_global_rect().get_center().y
	var expected_y: float = centre
	if level == 1:
		expected_y = viewport_height - page.BOTTOM_PAD - page.FIRST
		check(page.map_origin == page.height - viewport_height, prefix + "first level uses the original natural map bottom")
	elif level == app.levels.size():
		expected_y = page._original_node_y(level - 1)
		check(page.map_origin == 0.0, prefix + "last level uses the original natural map top")
	else:
		var old_y: float = page._original_node_y(level - 1)
		if old_y < viewport_height / 2.0:
			expected_y = old_y
		elif old_y > page.height - viewport_height / 2.0:
			expected_y = viewport_height - (page.height - old_y)
	check(absf(_current_center(page, level - 1) - expected_y) <= 1.0, prefix + "current view centres only where original map boundaries permit")
	check(absf(page.scroll.get_child(0).custom_minimum_size.y + page.map_origin - page.height) <= 1.0, prefix + "no padding or blank map height is added for centring")
	check(page.scroll.scroll_vertical == 0, prefix + "current screen is the native forward boundary")
	check(absf(_range_end(page) - page.history_height) <= 1.0, prefix + "scroll extent contains only past levels")
	var current := _node_button(page, level - 1)
	check(current.get_meta("level_state") == "current", prefix + "real profile current node is marked current")
	if level < app.levels.size():
		var locked := _node_button(page, level)
		check(locked.get_meta("level_state") == "locked", prefix + "unlock-all cannot open the next level")
		await _click(locked.get_global_rect().get_center())
		check(not app.popups.is_open(), prefix + "clicking a visible locked level opens no level popup")
		locked.pressed.emit()
		check(not app.popups.is_open(), prefix + "locked node has no start callback")
	if level == 12 and viewport_height == 1920:
		await _shot("01-level-12-current-centred.png")
	if level == 50 and viewport_height > 1920:
		await _shot("03-level-50-tall-current-centred.png")
	if level == 1 and viewport_height == 1920:
		await _shot("05-level-1-natural-map-bottom.png")
	if level == 100 and viewport_height == 1920:
		await _shot("06-level-100-natural-map-top.png")
	await _wheel(page, MOUSE_BUTTON_WHEEL_UP, 20)
	check(page.scroll.scroll_vertical == 0, prefix + "wheel cannot move past the current screen")
	await _wheel(page, MOUSE_BUTTON_WHEEL_DOWN, 300)
	check(absf(page.scroll.scroll_vertical - _range_end(page)) <= 1.0, prefix + "wheel can reach the oldest passed level and stops there")
	check(absf(_current_center(page, 0) - (viewport_height - page.BOTTOM_PAD - page.FIRST)) <= 1.0, prefix + "looking back at level one keeps its original natural bottom position")
	if level == 12 and viewport_height == 1920:
		await _shot("02-level-12-looking-back-at-level-1.png")
	if level > 1:
		_node_button(page, 0).pressed.emit()
		check(app.popups.is_open(), prefix + "passed first level can still be replayed")
		app.popups.close_all()
		await _frames()
	await _wheel(page, MOUSE_BUTTON_WHEEL_UP, 300)
	check(page.scroll.scroll_vertical == 0, prefix + "wheel returns from history exactly to the current screen")
	page.scroll.scroll_vertical = int(_range_end(page) / 2.0)
	await _drag(page, 1000.0)
	check(page.scroll.scroll_vertical >= 0 and page.scroll.scroll_vertical <= _range_end(page), prefix + "touch drag plus inertia stays in native bounds toward future")
	check(page.scroll.scroll_vertical == 0, prefix + "touch drag reaches but cannot pass the current screen")
	page.scroll.scroll_vertical = maxi(0, int(_range_end(page) - 400.0))
	await _drag(page, -1000.0)
	check(page.scroll.scroll_vertical >= 0 and page.scroll.scroll_vertical <= _range_end(page), prefix + "touch drag plus inertia stays in native bounds toward history")
	check(absf(page.scroll.scroll_vertical - _range_end(page)) <= 1.0, prefix + "touch drag plus inertia stops at the original map bottom")
	if _range_end(page) > 0:
		check(page.scroll.scroll_vertical > 0, prefix + "touch drag can actually browse passed history")
	else:
		check(page.scroll.scroll_vertical == 0, prefix + "history already in the natural first screen requires no extra blank scroll")
	page.scroll.scroll_vertical = 0
	await _frames()
	check(absf(_current_center(page, level - 1) - expected_y) <= 1.0, prefix + "returning to current keeps its correct middle or natural endpoint position")
	current.pressed.emit()
	check(app.popups.is_open(), prefix + "current level still opens its original start popup")
	app.popups.close_all()
	results.append({"unlocked": level, "viewportHeight": viewport_height, "currentScreenY": _current_center(page, level - 1), "viewportCentreY": centre, "nativeScrollEnd": _range_end(page), "historyHeight": page.history_height})

func _resize_and_chests() -> void:
	var page = await _show(12, 1920)
	page.scroll.scroll_vertical = int(_range_end(page))
	root.size = Vector2i(1080, 2520)
	await _frames(6)
	page = app.page
	check(page.get_script().resource_path.ends_with("map.gd"), "Window resize keeps the map page")
	check(page.scroll.scroll_vertical == 0, "Resized map returns to its current-screen forward boundary")
	check(absf(_current_center(page, 11) - root.size.y / 2.0) <= 1.0, "Window resize recentres actual current level on the tall screen")
	page.scroll.scroll_vertical = int(_range_end(page))
	await _frames()
	await _shot("04-tall-resize-looking-back-at-level-1.png")
	_node_button(page, 9).pressed.emit()
	check(app.popups.is_open(), "Passed chapter-chest level 10 still opens for replay")
	app.popups.close_all()
	await _frames()
	var p: Vector2 = page._node_pos(0)
	var perfect_chest: BaseButton
	for node in page.scroll.get_child(0).get_children():
		if node is BaseButton and not node.has_meta("level_index") and node.position.distance_to(p + Vector2(84, 18)) < 1.0:
			perfect_chest = node
			break
	check(is_instance_valid(perfect_chest), "Passed three-star chest keeps its original UI callback")
	if perfect_chest:
		var before: int = int(app.profile.data.coins)
		perfect_chest.pressed.emit()
		check(app.profile.data.perfect_chests.has(1), "Passed three-star chest can still be claimed once")
		check(int(app.profile.data.coins) > before, "Passed three-star chest still credits its actual reward")
		app.popups.close_all()

func _run() -> void:
	render_shots = shots != "" and DisplayServer.get_name() != "headless"
	Input.set_emulate_touch_from_mouse(true)
	check(DisplayServer.is_touchscreen_available(), "Desktop test uses Godot's supported touchscreen emulation")
	root.size = Vector2i(1080, 1920)
	app = load("res://scenes/app.tscn").instantiate()
	root.add_child(app)
	current_scene = app
	await _frames()
	for viewport_height in [1920, 2340]:
		for unlocked in [1, 2, 3, 12, 50, 98, 99, 100]:
			await _case(unlocked, viewport_height)
	await _resize_and_chests()
	var report := {"checks": checks, "failures": failures, "passed": failures.is_empty(), "cases": results, "renderingDriver": DisplayServer.get_name(), "actualScreenshots": render_shots, "profile": app.profile.path}
	if report_path != "":
		var file := FileAccess.open(report_path, FileAccess.WRITE)
		file.store_string(JSON.stringify(report, "  "))
		file.close()
	print(JSON.stringify(report))
	app.queue_free()
	current_scene = null
	await _frames()
	quit(0 if failures.is_empty() else 1)
