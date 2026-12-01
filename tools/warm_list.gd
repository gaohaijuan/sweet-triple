extends SceneTree
## Writes data/warm.json: what the splash prepares ahead of the first page
## (home for a returning player, level 1 for a new one): the pictures it
## draws ("home", "game"), and per language the texts it writes with their
## font size and outline ("glyphs": {lang: {page: [[size, outline, text]]}}),
## so their glyphs are rendered on a worker thread during the loading bar
## instead of all at once while the page is built (1.1.9: ~0.9 s for the
## Chinese home page on the Redmi). Each page is built once from a fresh save.
##   godot --headless --path . --script res://tools/warm_list.gd -- [--check]
## --check only compares with the file (exit 1 when a page draws a picture
## the list lacks); tests/splash_tests.gd runs the same comparison.
const Art = preload("res://scripts/game/art.gd")
const Lang = preload("res://scripts/core/lang.gd")
const Kit = preload("res://scripts/ui/kit.gd")

func _init() -> void:
	_run.call_deferred()

static var last_texts: Array = []

## [size, outline, text] for every label under `node` written in the game
## font (number-only labels use the shared game font and Latin digits, which
## render quickly); duplicates dropped, sorted.
static func texts_of(node: Node) -> Array:
	var seen := {}
	var stack: Array = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		var text := ""
		if n is Label: text = (n as Label).text
		elif n is Button: text = (n as Button).text
		if not n is Control:
			continue
		var c := n as Control
		# Labels keep the Chinese source and translate when drawn.
		text = c.atr(text).strip_edges()
		if text == "" or Kit.is_number_text(text):
			continue
		var size := c.get_theme_font_size("font_size")
		var outline := c.get_theme_constant("outline_size") if c.get_theme_color("font_outline_color").a > 0.0 else 0
		seen[[size, outline, text]] = true
	var out := seen.keys()
	out.sort()
	return out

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
	last_texts = texts_of(app.page)
	app.queue_free()
	for i in 3:
		await tree.process_frame
	return out

func _run() -> void:
	var check := OS.get_cmdline_user_args().has("--check")
	var lists := {"home": await probe(self, "home"), "game": await probe(self, "game")}
	var glyphs := {}
	for pair in Lang.LANGS:
		var code: String = pair[0]
		glyphs[code] = {}
		for page in ["home", "game"]:
			await probe(self, page, code)
			glyphs[code][page] = last_texts
	lists["glyphs"] = glyphs
	if check:
		var have = JSON.parse_string(FileAccess.get_file_as_string("res://data/warm.json"))
		var missing := []
		for page in ["home", "game"]:
			for p in lists[page]:
				if not (have is Dictionary and p in have.get(page, [])):
					missing.append("%s: %s" % [page, p])
		print("warm list missing: ", missing)
		quit(1 if missing.size() > 0 else 0)
		return
	var f := FileAccess.open("res://data/warm.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(lists, "  ") + "\n")
	f.close()
	print("warm.json: home %d, game %d, texts for %d languages" % [lists.home.size(), lists.game.size(), glyphs.size()])
	quit()
