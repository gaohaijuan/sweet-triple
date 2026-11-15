extends SceneTree
## One furnished living room per palette colour, every recolourable piece in it (needs a window):
## godot --path . --resolution 1080x1920 --script res://tools/house_colors_shot.gd -- --profile=<json> --fresh --page=house <out dir>
## Saves c0.png (own colours) and c1..c8 (palette order).
func _init() -> void:
	var out: String = OS.get_cmdline_user_args()[-1]
	var app = load("res://scenes/app.tscn").instantiate()
	root.add_child(app)
	await create_timer(1.0).timeout
	app.profile.data.coins = 500000
	app.profile.data.house.rewarded.append("living")
	var page = app.page
	var picks := {"sofa": "sofa_berry", "table": "table_macaron", "chair": "chair_jelly", "lamp": "lamp_cupcake", "rug": "rug_berry", "cabinet": "cabinet_cupcake", "curtain": "curtain_bow", "wallpaper": "wall_stripe", "floor": "floor_check", "wall_deco": "deco_painting"}
	for s in page.room.slots:
		page._open_drawer(s.id)
		page._show_preview(s.id, picks.get(s.id, s.items[0].id), -1)
		page._buy(s.id)
		await create_timer(0.3).timeout
	for c in range(-1, page.house.colors.size()):
		for s in page.room.slots:
			app.profile.house_set_color(page.room.id, s.id, c)
			page._draw_slot(s.id)
		await create_timer(0.8).timeout
		page._close_panel()
		page._select("")
		await create_timer(1.2).timeout
		root.get_texture().get_image().save_png("%s/c%d.png" % [out, c + 1])
	quit()
