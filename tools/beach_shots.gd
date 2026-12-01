extends SceneTree
## Candy Beach screenshots (needs a window):
## godot --path . --script res://tools/beach_shots.gd -- --profile=user://beach_shots.json --fresh --page=house out=<dir> [lang=en]
## Empty beach, the sand drawer, the beach full in each of the three sets, a picked piece.

var app
var out := "user://beach_shots"
var shot := 0

func _snap(name: String) -> void:
	await create_timer(float(OS.get_environment("SNAP_WAIT")) if OS.get_environment("SNAP_WAIT") != "" else 0.9).timeout
	root.get_texture().get_image().save_png("%s/%02d_%s.png" % [out, shot, name])
	shot += 1

func _init() -> void:
	var lang := "zh"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
		if a.begins_with("lang="): lang = a.substr(5)
	DirAccess.make_dir_recursive_absolute(out)
	app = load("res://scenes/app.tscn").instantiate()
	root.add_child(app)
	await create_timer(1.0).timeout
	var p = app.profile
	p.data.unlocked = 101
	p.data.tutorial_done = true
	p.data.coins = 100000
	p.data.house.seen = ["beach"]
	p.data.settings.lang = lang
	p.data.settings.lang_chosen = true
	app.Lang.use(lang)
	app.save()
	var beach: Dictionary = {}
	for r in app.house_data().rooms:
		if r.id == "beach": beach = r
	app.goto("house", {"room": "beach"})
	await _snap("empty")
	app.page._open_drawer("sand")
	await _snap("drawer_sand")
	app.page._close_panel()
	for set in 3:
		for s in beach.slots:
			p.house_place("beach", s.id, s.items[set])
		app.goto("house", {"room": "beach"})
		await _snap("full_set%d" % (set + 1))
	app.page._select("parasol")
	await _snap("picked_parasol")
	app.page._open_drawer("lighthouse")
	await _snap("drawer_lighthouse")
	quit(0)
