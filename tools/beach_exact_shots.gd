extends SceneTree
## Candy Beach frames for the art check against the producer's final picture
## (乙, art/beach_exact_v1). Needs a window at the phone size wanted:
## DISPLAY=:1 godot --path . --resolution 1080x1920 --script res://tools/beach_exact_shots.gd -- \
##   --profile=user://beach_exact.json --fresh out=<dir> build=<commit>
## The real game: home -> house -> Candy Beach (the house page's own route),
## pieces bought through the beach drawer (preview + buy). Each state saves
## the frame with its menus (with_hud/) and, from the same viewport a frame
## later with the menus hidden, the clean frame; session.json and a log.

const STATES := [
	["01_empty", {}],
	["02_set1", {"all": 0}],
	["03_set2", {"all": 1}],
	["04_set3", {"all": 2}],
	["05_mixed", {"mix": [0, 1, 2, 0, 1, 2, 0, 1, 2, 0]}],
	["06_set1_again", {"all": 0}],
]

var app
var out := "user://beach_exact_frames"
var build := "unknown"
var frames: Array = []
var log_lines: Array = []
var failures := 0

func note(s: String) -> void:
	print(s)
	log_lines.append(s)

func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
	note(("ok   " if ok else "FAIL ") + what)

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("build="):
			build = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out + "/with_hud")
	app = load("res://scenes/app.tscn").instantiate()
	root.add_child(app)
	await create_timer(1.2).timeout
	var p = app.profile
	p.data.unlocked = 101
	p.data.tutorial_done = true
	p.data.coins = 100000
	p.data.house.seen = ["beach"]
	p.data.settings.lang = "zh"
	p.data.settings.lang_chosen = true
	app.Lang.use("zh")
	app.save()
	app.popups.close_all()
	var size := root.get_texture().get_image().get_size()
	note("viewport %s renderer %s" % [size, RenderingServer.get_current_rendering_method()])
	app.goto("house", {"room": "beach"})
	await create_timer(1.0).timeout
	app.popups.close_all()
	check(String(app.page.room.id) == "beach", "house page shows Candy Beach")
	var beach: Dictionary = app.page.room
	for st in STATES:
		var want: Dictionary = st[1]
		for i in beach.slots.size():
			var s: Dictionary = beach.slots[i]
			var pick := -1
			if want.has("all"):
				pick = int(want.all)
			elif want.has("mix"):
				pick = int(want.mix[i])
			if pick < 0:
				continue
			var it: Dictionary = s.items[pick]
			if String(app.profile.house_slot("beach", s.id).get("item", "")) == String(it.id):
				continue
			var coins: int = app.profile.data.coins
			var owned: bool = app.profile.house_owns(it.id)
			app.page._open_drawer(s.id)
			app.page._show_preview(s.id, it.id, -1)
			app.page._buy(s.id)
			var paid: int = coins - int(app.profile.data.coins)
			check(String(app.profile.house_slot("beach", s.id).get("item", "")) == String(it.id), "%s -> %s (owned before=%s, paid %d)" % [s.id, it.id, owned, paid])
		# The room-finished moment and its reward come once: let them end.
		await create_timer(3.4).timeout
		app.popups.close_all()
		app.goto("house", {"room": "beach"})
		await create_timer(1.2).timeout
		app.popups.close_all()
		await create_timer(0.3).timeout
		await _capture(String(st[0]))
	# Taps on every first-style piece land on it (solid-body masks), the
	# counter inside the kiosk included (design point 154,562).
	var ex: Dictionary = app.page.layout.exact
	var k := float(ex.scale)
	var o := Vector2(ex.origin[0], ex.origin[1])
	var points := {"kiosk": Vector2(154, 562)}
	for id in ex.items:
		var slot := String(id).trim_prefix("beach_").rsplit("_", true, 1)[0]
		var m: Image = load("res://assets/house/beach/%s.png" % ex.items[id].pick).get_image()
		if m.is_compressed():
			m.decompress()
		var best := Vector2i(-1, -1)
		var c := m.get_size() / 2
		for r in range(0, maxi(c.x, c.y)):
			for dx in range(-r, r + 1, maxi(1, r)):
				for dy in range(-r, r + 1, maxi(1, r)):
					var q := c + Vector2i(dx, dy)
					if best.x < 0 and q.x >= 0 and q.y >= 0 and q.x < m.get_width() and q.y < m.get_height() and m.get_pixelv(q).a > 0.9:
						best = q
			if best.x >= 0:
				break
		points[slot + "#centre"] = Vector2(ex.items[id].xy[0], ex.items[id].xy[1]) + Vector2(best)
	for name in points:
		var slot := String(name).split("#")[0]
		var at: Vector2 = o + points[name] * k
		check(app.page._slot_at(at) == slot, "tap %s at design %s -> %s" % [name, points[name], app.page._slot_at(at)])
	# A few menus over the picture, for the HUD review.
	app.page._open_drawer("pier")
	await create_timer(0.6).timeout
	root.get_texture().get_image().save_png(out + "/ui_drawer_pier.png")
	app.page._close_panel()
	app.page._open_drawer("lighthouse")
	await create_timer(0.6).timeout
	root.get_texture().get_image().save_png(out + "/ui_drawer_lighthouse.png")
	app.page._close_panel()
	app.page._select("parasol")
	await create_timer(0.6).timeout
	root.get_texture().get_image().save_png(out + "/ui_picked_parasol.png")
	app.page._select("")
	app.page.list_pill.pressed.emit()
	await create_timer(0.6).timeout
	root.get_texture().get_image().save_png(out + "/ui_list_open.png")
	var session := {"source": "game-runtime", "build": build, "viewport": [size.x, size.y],
		"engine": "Godot %s / %s" % [Engine.get_version_info().string, RenderingServer.get_current_rendering_method()],
		"entry": "scenes/app.tscn -> house (Candy Beach); pieces bought in the beach drawer", "frames": frames}
	var f := FileAccess.open(out + "/session.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(session, "  "))
	f.close()
	var lf := FileAccess.open(out + "/run_log.txt", FileAccess.WRITE)
	lf.store_string("\n".join(log_lines) + "\n")
	lf.close()
	note("beach_exact_shots done, failures=%d" % failures)
	quit(1 if failures else 0)

func _capture(name: String) -> void:
	var page = app.page
	await RenderingServer.frame_post_draw
	var a := Engine.get_frames_drawn()
	root.get_texture().get_image().save_png("%s/with_hud/%s.png" % [out, name])
	var hidden: Array = []
	for n in page.get_children():
		if n is CanvasItem and n != page.scene and not page.edge_nodes.has(n) and (n as CanvasItem).visible and not n is ColorRect:
			(n as CanvasItem).visible = false
			hidden.append(n)
	page.markers.visible = false
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var b := Engine.get_frames_drawn()
	root.get_texture().get_image().save_png("%s/%s.png" % [out, name])
	for n in hidden:
		n.visible = true
	page.markers.visible = true
	frames.append({"case": name, "scene_instances": [page.get_instance_id(), page.get_instance_id()],
		"viewport_instances": [root.get_instance_id(), root.get_instance_id()], "frame_numbers": [a, b]})
	note("captured %s (%d/%d)" % [name, a, b])
