extends SceneTree
## Numbers look the same in every language (producer 2026-11-26: the Arabic
## coin balance was thinner, smaller and set lower than the others). Every
## number-only text (balances, lives, counts, rewards, timers) on the home
## page, a level, the map, the shop, the candy house and the check-in,
## reward, win and lives popups is drawn in the game font, at the same size
## and in the same place as in Chinese, in all 17 languages; letters of the
## Arabic, Thai, Devanagari and Hangul scripts come from their own fonts
## behind it.

const Kit = preload("res://scripts/ui/kit.gd")
const Lang = preload("res://scripts/core/lang.gd")
const LANGS := ["zh", "zh_TW", "en", "de", "fr", "es_419", "it", "pt_BR", "ru", "tr", "id", "vi", "ja", "ko", "th", "hi", "ar"]

## Only digits and number signs (2580, +50, ×3, 1/5, 05:12).
var NUMBER := RegEx.create_from_string("^[\\s\\x{2066}-\\x{2069}+\\-−×x/:.,%]*[0-9][\\s\\x{2066}-\\x{2069}0-9+\\-−×x/:.,%]*$")
var checks := 0
var failures: Array[String] = []
var qa_root := ""
var app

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

## A node's place under `top` by child indices (auto names differ per run).
func _key(top: Node, n: Node) -> String:
	var parts: Array[String] = []
	while n != null and n != top:
		parts.push_front(str(n.get_index()))
		n = n.get_parent()
	return "/".join(parts)

func _numbers(screen: String, top: Node, into: Dictionary) -> void:
	var stack: Array[Node] = [top]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if not n is Label or n.is_queued_for_deletion() or not (n as Label).is_visible_in_tree():
			continue
		var l := n as Label
		var shown := TranslationServer.translate(l.text)
		if not NUMBER.search(shown):
			continue
		# Its box inside its own frame: the frame itself may move with longer
		# words beside it in other languages.
		var f := l.get_theme_font("font")
		into["%s %s" % [screen, _key(top, l)]] = {"text": shown, "font": f.get_font_name(), "line": f.get_height(100),
			"size": l.get_theme_font_size("font_size"), "rect": Rect2(l.position.round(), l.size.round())}

func _collect() -> Dictionary:
	var out := {}
	for page in ["home", "map", "shop", "house"]:
		app.popups.close_all()
		app.goto(page)
		await create_timer(0.4).timeout
		_numbers(page, app.page, out)
	app.goto("game", {"level": 11})
	await create_timer(0.4).timeout
	app.popups.close_all()
	_numbers("game", app.page, out)
	app.goto("home")
	await _frames(3)
	var pops := {
		"checkin": func(): app.popups.checkin(),
		"reward": func(): app.popups.reward({"coins": 120, "boosters": {"shuffle": 2}}),
		"win": func(): app.popups.win(11, 3, 230, func(): pass),
		"lives": func(): app.popups.lives(),
	}
	for name in pops:
		app.popups.close_all()
		pops[name].call()
		# Past the pop-in animation.
		await create_timer(0.5).timeout
		if not app.popups.open.is_empty():
			_numbers(name, app.popups.open.back(), out)
	app.popups.close_all()
	return out

func _run() -> void:
	var path := qa_root.path_join("numbers_profile.json")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": path, "lang": "zh", "page": "home", "fresh": "1"}
	root.add_child(app)
	await _frames(3)
	app.set_process(false)
	app.profile.data.privacy_accepted = true
	app.profile.data.tutorial_done = true
	app.profile.data.coins = 2580
	app.profile.data.lives = 3
	app.profile.data.lives_at = app.now()
	app.profile.data.unlocked = 30
	var game_font: String = Lang.font_for("zh").get_font_name()
	var game_line: float = Lang.font_for("zh").get_height(100)
	var base := {}
	for lang in LANGS:
		app.set_language(lang)
		var got: Dictionary = await _collect()
		if lang == "zh":
			base = got
			check(got.size() >= 12, "zh: number texts found on the screens (%d)" % got.size())
		var compared := 0
		for k in got:
			var g: Dictionary = got[k]
			# The name alone is not enough: Thai, Hindi, Arabic and Korean put the
			# game font first too, with their own taller fonts behind it.
			check(g.font == game_font and absf(g.line - game_line) < 0.5, "%s %s \"%s\": drawn in the game font (%s, line %.1f / %.1f)" % [lang, k, g.text, g.font, g.line, game_line])
			if not base.has(k) or base[k].text != g.text:
				continue
			compared += 1
			var b: Dictionary = base[k]
			check(g.size == b.size, "%s %s \"%s\": size %d as in Chinese (%d)" % [lang, k, g.text, g.size, b.size])
			# Height and width of its box, and how high it sits in its frame; across
			# the frame it may sit apart, beside longer or shorter words.
			check(absf(g.rect.position.y - b.rect.position.y) <= 2.0 and (g.rect.size - b.rect.size).abs().x <= 2.0 and (g.rect.size - b.rect.size).abs().y <= 2.0,
				"%s %s \"%s\": same box and height in its frame as in Chinese (%s / %s)" % [lang, k, g.text, g.rect, b.rect])
		if lang != "zh":
			check(compared >= 10, "%s: compared with Chinese on %d number texts" % [lang, compared])
	# The scripts' own letters still come from their own fonts.
	for pair in [["ar", "المرحلة"], ["th", "ด่าน"], ["hi", "स्तर"], ["ko", "레벨"]]:
		var f: Font = Lang.font_for(pair[0])
		check(f.get_font_name() == game_font, "%s: the game font first" % pair[0])
		var own_found := false
		for fb in f.fallbacks:
			if fb.has_char(String(pair[1]).unicode_at(0)):
				own_found = true
				break
		check(own_found, "%s: its letters from its own font behind it" % pair[0])
	app.set_language("zh")
	app.queue_free()
	await _frames(3)
	print("number_text_tests: %d checks, %d failures" % [checks, failures.size()])
	var by := {}
	for f in failures:
		var k: String = f.get_slice(" ", 0) + " " + ("font" if f.contains("game font") else ("size" if f.contains(": size") else ("box" if f.contains("same box") else "other")))
		by[k] = int(by.get(k, 0)) + 1
	print("FAIL SUMMARY ", by)
	for f in failures.slice(0, 40):
		print("FAIL ", f)
	quit(0 if failures.is_empty() else 1)
