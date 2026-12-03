extends SceneTree
## The real garden page: the taller house (1.2.1-73) pokes its roof above the
## garden's top edge, where the scene gets no input. A strip over that part
## forwards taps on painted roof pixels into the house; transparent pixels
## there do nothing. The page's menus stay above the strip.
## godot --headless --path . --script res://tests/yard_page_tests.gd -- --qa-root=<dir>

const Profile = preload("res://scripts/meta/profile.gd")

var checks := 0
var failures: Array = []
var qa_root := "user://yard_page_tests"

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures.append(what)
		printerr("FAIL: ", what)

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-root="):
			qa_root = a.substr(10)
	DirAccess.make_dir_recursive_absolute(qa_root)
	_run.call_deferred()

func _tap(target: Control, at: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = false
	ev.position = at
	target.gui_input.emit(ev)

func _open_yard():
	var app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": qa_root.path_join("bootstrap.json"), "page": "home"}
	root.add_child(app)
	await process_frame
	app.popups.close_all()
	app.profile = Profile.new(app.economy, qa_root.path_join("yard-page.json"))
	app.profile.data = app.profile._fresh(app.now())
	app.profile.data.settings.music = false
	app.profile.data.settings.sfx = false
	app.apply_settings()
	app.goto("yard")
	await process_frame
	return app

func _run() -> void:
	var yard: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/yard.json"))
	var at := Vector2(yard.house.at[0], yard.house.at[1])
	var app = await _open_yard()
	var page = app.page
	var roof: Control = page.scene.get_node_or_null("RoofHit")
	if at.y >= 0.0:
		# The approved house (art v11) stays inside the garden: no strip needed.
		check(roof == null, "no roof strip when the house stays inside the garden")
		await process_frame
		app.queue_free()
		await process_frame
		print(JSON.stringify({"checks": checks, "failures": failures.size(), "errors": failures}))
		quit(0 if failures.is_empty() else 1)
		return
	check(roof != null and roof.position == at and roof.size == Vector2(yard.house.size[0], -at.y) and roof.mouse_filter == Control.MOUSE_FILTER_STOP, "a tap strip covers the house above y = 0")
	if roof != null:
		var img: Image = page.house_node.texture.get_image()
		var solid := Vector2(-1, -1)
		var clear := Vector2(-1, -1)
		for y in int(-at.y):
			for x in img.get_width():
				var a := img.get_pixel(x, y).a
				if solid.x < 0 and a > 0.9 and y > 20:
					solid = Vector2(x, y)
				if clear.x < 0 and a < 0.05:
					clear = Vector2(x, y)
		check(solid.x >= 0 and clear.x >= 0, "the roof strip has painted and clear pixels")
		_tap(roof, clear)
		check(app.page_name == "yard", "a tap on a clear pixel above the garden stays in the garden")
		_tap(roof, solid)
		check(app.page_name == "house", "a tap on the roof above the garden goes into the house")
	await process_frame
	app.queue_free()
	await process_frame
	print(JSON.stringify({"checks": checks, "failures": failures.size(), "errors": failures}))
	quit(0 if failures.is_empty() else 1)
