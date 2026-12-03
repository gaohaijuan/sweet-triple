extends SceneTree
## Button words and icons sit in the visual middle (producer 2026-11-29:
## "almost every game has icons and words off-centre on buttons"). On the
## home page, the map, the shop, the candy house, a level and the common
## popups, in all 17 languages, every caption on a button or a framed face:
## - is drawn by the shared helpers (Kit.caption / Kit.icon_caption / Kit.pill),
##   which record the face it belongs to (meta "face"), not laid over the art
##   by hand;
## - has its letters' ink (measured glyph by glyph, not the line box) centred
##   on that face within 2 px (1080 design units), alone or together with its
##   icon;
## - does not spill out of the face.
## Run with -- --qa-root=<dir> [--report=<path>] (the report lists every miss).

const Kit = preload("res://scripts/ui/kit.gd")
const LANGS := ["zh", "zh_TW", "en", "de", "fr", "es_419", "it", "pt_BR", "ru", "tr", "id", "vi", "ja", "ko", "th", "hi", "ar"]
const TOL := 2.0

var checks := 0
var failures: Array[String] = []
var qa_root := ""
var report_path := ""
var app
var misses := {}   # kind -> count

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--qa-root="):
			qa_root = argument.trim_prefix("--qa-root=")
		elif argument.begins_with("--report="):
			report_path = argument.trim_prefix("--report=")
	if qa_root == "":
		push_error("Dedicated --qa-root directory required")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(qa_root)
	call_deferred("_run")

func check(ok: bool, kind: String, what: String) -> void:
	checks += 1
	if not ok:
		failures.append(what)
		misses[kind] = int(misses.get(kind, 0)) + 1

func _frames(n := 2) -> void:
	for i in n:
		await process_frame

## The letters' ink of a one- or multi-line label, in its own coordinates,
## measured from the shaped glyphs (fallback fonts included).
static func ink_rect(l: Label) -> Rect2:
	# The same glyph-by-glyph measure the helpers centre with (wrapped lines
	# and fallback fonts included).
	return Kit.ink_rect(l)

func _global(c: Control, r: Rect2) -> Rect2:
	return c.get_global_transform() * r

func _button_of(n: Node) -> BaseButton:
	var p := n.get_parent()
	while p != null and not p is Window:
		if p is BaseButton:
			return p
		p = p.get_parent()
	return null

func _visible_labels(top: Node) -> Array:
	var out := []
	var stack: Array[Node] = [top]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		if n is Label and not n.is_queued_for_deletion() and (n as Label).is_visible_in_tree():
			var l := n as Label
			if String(TranslationServer.translate(l.text)).strip_edges() != "" and l.modulate.a > 0.05:
				out.append(l)
	return out

func _visible_buttons(top: Node) -> Array:
	var out := []
	var stack: Array[Node] = [top]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		stack.append_array(n.get_children())
		# Only buttons with a painted face: an invisible tap area over a whole
		# settings row is not art the words could sit on.
		if n is BaseButton and (n as Control).is_visible_in_tree() and (n as Control).size.x > 40 \
				and not (n is Button and (n as Button).flat and n.get_child_count() == 0):
			out.append(n)
	return out

## Every caption on `top` in this language.
func _audit(lang: String, screen: String, top: Node) -> void:
	var buttons := _visible_buttons(top)
	for l in _visible_labels(top):
		var text := String(TranslationServer.translate(l.text)).replace("\n", " ")
		var where := "%s %s \"%s\"" % [lang, screen, text.left(24)]
		var host := _button_of(l)
		if l.has_meta("in_group"):
			continue
		if not l.has_meta("face"):
			if host != null:
				check(false, "no_face", "%s: words on a button not drawn by the shared caption helper (no face)" % where)
				continue
			# Free text laid over a button by coordinates.
			var c := _global(l, ink_rect(l)).get_center()
			var over := false
			for b in buttons:
				if b != l and not b.is_ancestor_of(l) and _global(b, Rect2(Vector2.ZERO, b.size)).has_point(c) and _is_above(l, b):
					over = true
					break
			check(not over, "laid_over", "%s: words laid over a button by coordinates, not its child" % where)
			continue
		# Words on a painted button must name the measured face they sit on
		# (layout.json faces / pill faces / shop slices / art boxes), not a
		# box guessed or nudged by hand.
		if host != null and String(l.get_meta("face_src", "")) == "":
			check(false, "unmeasured", "%s: words on a button sit on a face with no measured source" % where)
		var face: Rect2 = l.get_meta("face")
		var parent := l.get_parent() as Control
		var gface := _global(parent, face) if parent else face
		var ink := _global(l, ink_rect(l))
		if ink.size == Vector2.ZERO:
			continue
		var group := ink
		if l.has_meta("icon"):
			var icon: Control = l.get_meta("icon")
			if is_instance_valid(icon) and icon.is_visible_in_tree():
				group = group.merge(_global(icon, Rect2(Vector2.ZERO, icon.size)))
		for part in l.get_meta("group", []):
			if is_instance_valid(part) and (part as Control).is_visible_in_tree():
				group = group.merge(_global(part, ink_rect(part) if part is Label else Rect2(Vector2.ZERO, part.size)))
		var d := group.get_center() - gface.get_center()
		# Leading or trailing words (a card's title beside its picture) are
		# centred only up and down.
		var across: bool = (l.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER or l.has_meta("icon") or l.has_meta("group")) and not l.has_meta("icon_at_start")
		if not across:
			d.x = 0.0
		check(absf(d.x) <= TOL and absf(d.y) <= TOL, "off_centre", "%s: ink centre off the face by (%.1f, %.1f)" % [where, d.x, d.y])
		check(gface.grow(TOL).encloses(ink), "spill", "%s: letters spill out of the face (%s in %s)" % [where, ink, gface])

## Whether `a` is drawn after (above) `b`.
func _is_above(a: Node, b: Node) -> bool:
	if a.get_parent() == null or b.get_parent() == null:
		return true
	var common := a
	while common != null and not common.is_ancestor_of(b):
		common = common.get_parent()
	if common == null:
		return true
	var ia := a
	while ia.get_parent() != common:
		ia = ia.get_parent()
	var ib := b
	while ib.get_parent() != common:
		ib = ib.get_parent()
	return ia.get_index() > ib.get_index()

func _tour(lang: String) -> void:
	for page in ["home", "map", "shop", "house"]:
		app.popups.close_all()
		app.goto(page)
		await create_timer(0.4).timeout
		_audit(lang, page, app.page)
		if page == "shop" and app.page.has_method("open_tab"):
			for t in ["coins", "boosters"]:
				app.page.open_tab(t)
				await create_timer(0.4).timeout
				_audit(lang, "shop_" + t, app.page)
	app.goto("game", {"level": 11})
	await create_timer(0.4).timeout
	app.popups.close_all()
	_audit(lang, "game", app.page)
	app.goto("home")
	await _frames(3)
	var pops := {
		"settings": func(): app.popups.settings(),
		"level_start": func(): app.popups.level_start(4),
		"lives": func(): app.popups.lives(),
		"checkin": func(): app.popups.checkin(),
		"reward": func(): app.popups.reward({"coins": 120, "boosters": {"shuffle": 2}}),
		"win": func(): app.popups.win(11, 3, 230, func(): pass),
		"lose": func(): app.popups.lose(11, "托盘满了", "再想想顺序吧", true, func(): pass, func(): pass),
		"lose_free": func(): app.popups.lose(2, "托盘满了", "再想想顺序吧", true, func(): pass, func(): pass, true),
		"pause": func(): app.popups.pause(true, func(): pass, func(): pass, func(): pass),
		"shortage": func(): app.popups.booster_shortage("shuffle", func(): pass),
		"age": func(): app.popups.age_question(func(_b = null): pass),
	}
	for name in pops:
		app.popups.close_all()
		pops[name].call()
		await create_timer(0.5).timeout
		if not app.popups.open.is_empty():
			_audit(lang, name, app.popups.open.back())
	app.popups.close_all()

func _run() -> void:
	var path := qa_root.path_join("button_text_profile.json")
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
	for lang in LANGS:
		app.set_language(lang)
		await _tour(lang)
	var summary := []
	for k in misses:
		summary.append("%s=%d" % [k, misses[k]])
	if report_path != "":
		var f := FileAccess.open(report_path, FileAccess.WRITE)
		if f:
			f.store_string("\n".join(failures))
	print("button_text_tests: %d checks, %d failures (%s)" % [checks, failures.size(), ", ".join(summary)])
	for i in mini(40, failures.size()):
		printerr("FAIL: ", failures[i])
	app.queue_free()
	await _frames(3)
	quit(0 if failures.is_empty() else 1)
