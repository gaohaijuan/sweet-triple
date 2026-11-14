extends SceneTree
## Saves the living room fully furnished, for checking the layout (needs a window):
## godot --path . --resolution 1080x1920 --script res://tools/house_layout_shot.gd -- --profile=<json> --fresh --page=house out=<png> pick=cabinet:cabinet_glass,chair:chair_donut
## Every slot gets its first item unless `pick` names another.

func _init() -> void:
	var out := "user://house_layout.png"
	var pick := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		elif a.begins_with("pick="):
			for p in a.substr(5).split(",", false):
				pick[p.get_slice(":", 0)] = p.get_slice(":", 1)
	var app = load("res://scenes/app.tscn").instantiate()
	root.add_child(app)
	await create_timer(1.0).timeout
	app.profile.data.coins = 50000
	app.profile.data.house.rewarded.append("living")
	var page = app.page
	for s in page.room.slots:
		page._open_drawer(s.id)
		page._show_preview(s.id, pick.get(s.id, s.items[0].id), -1)
		page._buy(s.id)
		# Gifts on a piece follow it, so let each piece land first.
		await create_timer(0.6).timeout
	page._close_panel()
	page._select("")
	await create_timer(3.5).timeout
	root.get_texture().get_image().save_png(out)
	quit()
