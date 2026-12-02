extends SceneTree
## The garden drawer of every area, for the layout review:
## DISPLAY=:1 godot --path . --resolution 1080x1920 --script res://tools/yard_drawer_shots.gd -- out=<dir> [lang=zh]
var out := "user://yard_drawer"
var lang := "zh"

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
		elif a.begins_with("lang="): lang = a.substr(5)
	DirAccess.make_dir_recursive_absolute(out)
	var app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": out + "/profile.json", "page": "home"}
	root.add_child(app)
	await create_timer(1.2).timeout
	var p = app.profile
	p.data.unlocked = 60
	p.data.tutorial_done = true
	p.data.coins = 89556
	p.data.settings.lang = lang
	p.data.settings.lang_chosen = true
	app.Lang.use(lang)
	app.save()
	app.popups.close_all()
	app.goto("yard")
	await create_timer(1.0).timeout
	app.popups.close_all()
	p.yard_buy("garden", "B", 820)
	p.yard_set("garden", "B")
	app.goto("yard")
	await create_timer(0.8).timeout
	for z in ["tea", "garden", "falls", "play"]:
		app.page.open_zone(z)
		await create_timer(0.7).timeout
		root.get_texture().get_image().save_png("%s/drawer_%s_%s.png" % [out, lang, z])
		app.page._close_panel()
	print("yard_drawer_shots done")
	quit(0)
