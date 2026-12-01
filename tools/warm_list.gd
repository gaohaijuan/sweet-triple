extends SceneTree
## Writes data/warm.json: the pictures the splash loads ahead of the first
## page (home for a returning player, level 1 for a new one). Each page is
## built once from a fresh save and every picture it drew is listed.
##   godot --headless --path . --script res://tools/warm_list.gd -- [--check]
## --check only compares with the file (exit 1 when a page draws a picture
## the list lacks); tests/splash_tests.gd runs the same comparison.
const Art = preload("res://scripts/game/art.gd")

func _init() -> void:
	_run.call_deferred()

static func probe(tree: SceneTree, page: String, lang := "en") -> Array:
	Art._cache.clear()
	var dir := OS.get_user_data_dir().path_join("warm_probe")
	DirAccess.make_dir_recursive_absolute(dir)
	var save := dir.path_join("%s_%s.json" % [page, lang])
	if FileAccess.file_exists(save):
		DirAccess.remove_absolute(save)
	var app = load("res://scenes/app.tscn").instantiate()
	var args := {"profile": save, "lang": lang, "page": page}
	if page == "game":
		args = {"profile": save, "lang": lang, "level": "1"}
	app.debug_args = args
	tree.root.add_child(app)
	for i in 20:
		await tree.process_frame
	await tree.create_timer(0.8).timeout
	var out := []
	for k in Art._cache.keys():
		if Art._cache[k] != null:
			out.append(k)
	out.sort()
	app.queue_free()
	for i in 3:
		await tree.process_frame
	return out

func _run() -> void:
	var check := OS.get_cmdline_user_args().has("--check")
	var lists := {"home": await probe(self, "home"), "game": await probe(self, "game")}
	if check:
		var have = JSON.parse_string(FileAccess.get_file_as_string("res://data/warm.json"))
		var missing := []
		for page in lists:
			for p in lists[page]:
				if not (have is Dictionary and p in have.get(page, [])):
					missing.append("%s: %s" % [page, p])
		print("warm list missing: ", missing)
		quit(1 if missing.size() > 0 else 0)
		return
	var f := FileAccess.open("res://data/warm.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(lists, "  ") + "\n")
	f.close()
	print("warm.json: home %d, game %d" % [lists.home.size(), lists.game.size()])
	quit()
