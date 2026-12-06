extends SceneTree
## Game page top bar: the level title stands on the background with no ribbon
## art behind it, the wallet pill is larger (balance included) and its plus
## still opens the coin shop, and title, wallet, pause button and progress bar
## never overlap one another, the board or the screen's safe area, on a plain
## 9:16 window, the Redmi Note 13 5G (1080x2400, 94 px camera cutout) and
## other tall phones, in every language, for level 1 and level 100.

const Kit = preload("res://scripts/ui/kit.gd")
const Art = preload("res://scripts/game/art.gd")

var checks := 0
var failures: Array[String] = []
var qa_root := ""

## name: [Kit.extra, top inset, Android safe area in design units (empty: none)]
const SCREENS := {
	"9x16": [0.0, 0.0, Rect2()],
	"redmi_note13": [240.0, 94.0, Rect2(0, -146, 1080, 2306)],
	"tall_cutout": [300.0, 140.0, Rect2(0, -160, 1080, 2380)],
	"tall_no_safe": [240.0, 0.0, Rect2()],
}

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

func _box(c: Control) -> Rect2:
	return c.get_global_transform() * Rect2(Vector2.ZERO, c.size)

## The title's ink (outline included), centred in its label as drawn.
func _ink(l: Label) -> Rect2:
	var fs := l.get_theme_font_size("font_size")
	var font := l.get_theme_font("font")
	var outline := float(l.get_theme_constant("outline_size"))
	var lines: PackedStringArray = tr(l.text).split("\n")
	var w := 0.0
	for line in lines:
		w = maxf(w, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	w += outline
	var h := font.get_height(fs) * lines.size() + outline
	var local := Rect2((l.size.x - w) / 2.0, (l.size.y - h) / 2.0, w, h)
	return l.get_global_transform() * local

func _find(n: Node, pred: Callable) -> Array:
	var out := []
	if pred.call(n):
		out.append(n)
	for c in n.get_children():
		out.append_array(_find(c, pred))
	return out

func _run() -> void:
	var path := qa_root.path_join("hud_profile.json")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	var app = load("res://scenes/app.tscn").instantiate()
	app.debug_args = {"profile": path, "lang": "zh", "page": "home", "fresh": "1"}
	root.add_child(app)
	await _frames(3)
	app.set_process(false)
	app.profile.data.privacy_accepted = true
	app.profile.data.tutorial_done = true
	app.profile.data.coins = 23456
	var ribbon: Texture2D = Art.ui("ribbon_level")
	var langs: Array = ["zh", "zh_TW", "en", "de", "fr", "es_419", "it", "pt_BR", "ru", "tr", "id", "vi", "ja", "ko", "th", "hi", "ar"]
	for screen: String in SCREENS:
		var spec: Array = SCREENS[screen]
		Kit.extra = spec[0]
		Kit.inset_top = spec[1]
		Kit.inset_bottom = 0.0
		Kit.android_safe_area = spec[2]
		var safe: Rect2 = spec[2] if spec[2].has_area() else Rect2(0, -Kit.extra, 1080, 1920 + 2 * Kit.extra)
		for lang: String in langs:
			app.set_language(lang)
			for level in [0, 99]:
				app.goto("game", {"level": level})
				await _frames(4)
				var view = app.page.view
				var tag := "%s %s L%d" % [screen, lang, level + 1]
				var hud: Dictionary = view.hud
				var title: Label = hud.level
				check(title is Label and title.text == tr("第 %d 关") % int(view.levels[level].id), "%s: title reads the level (%s)" % [tag, title.text])
				check(_find(view, func(n): return n is TextureRect and ribbon != null and n.texture == ribbon).is_empty(), "%s: no ribbon art behind the title" % tag)
				check(not (title.get_parent() is TextureRect), "%s: title sits on the background" % tag)
				var coins: TextureRect = hud.coins
				check(coins.size.x >= 360.0 and coins.size.y >= 100.0, "%s: wallet pill enlarged (%s)" % [tag, coins.size])
				var balance: Label = coins.get_child(0)
				check(balance.text == "23456", "%s: balance shown (%s)" % [tag, balance.text])
				check(balance.get_theme_font_size("font_size") >= 50, "%s: balance enlarged (%d)" % [tag, balance.get_theme_font_size("font_size")])
				var fs := balance.get_theme_font_size("font_size")
				var bw := balance.get_theme_font("font").get_string_size(balance.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				check(bw <= balance.size.x + 0.5, "%s: balance fits the pill" % tag)
				var pill := _box(coins)
				var pause := _box(hud.pause)
				var ink := _ink(title)
				var band: Control = view._android_header if view._android_header != null else view
				var bar: Rect2 = band.get_global_transform() * view._rect("progress_bar")
				var board: Rect2 = view.get_global_transform() * view._rect("board")
				for star: Control in hud.stars:
					bar = bar.merge(_box(star))
				var parts := {"title": ink, "wallet": pill, "pause": pause, "progress": bar}
				var names := parts.keys()
				for i in names.size():
					var a: Rect2 = parts[names[i]]
					check(a.position.y >= safe.position.y - 0.5 and a.end.y <= safe.end.y + 0.5 and a.position.x >= safe.position.x - 0.5 and a.end.x <= safe.end.x + 0.5,
						"%s: %s inside the safe area (%s, safe %s)" % [tag, names[i], a, safe])
					check(a.end.y <= board.position.y + 0.5, "%s: %s above the board" % [tag, names[i]])
					for j in range(i + 1, names.size()):
						var b: Rect2 = parts[names[j]]
						check(not a.intersects(b), "%s: %s and %s do not overlap (%s / %s)" % [tag, names[i], names[j], a, b])
				check(absf(ink.get_center().x - (band.get_global_transform() * Vector2(540, 0)).x) < 1.0, "%s: title centred" % tag)
				# Booster names stay apart with four keys and with the magnet's five (#19).
				for with_magnet in [false, true]:
					view.state.boosters["magnet"] = 1 if with_magnet else 0
					view._place_boosters()
					var inks := []
					for key in ["undo", "move_out", "shuffle", "extra_slot", "magnet"]:
						var nl: Label = view.booster_buttons[key].label
						if nl.visible:
							inks.append(_ink(nl))
					check(inks.size() == (5 if with_magnet else 4), "%s: %d booster names" % [tag, inks.size()])
					for i in inks.size():
						var r: Rect2 = inks[i]
						check(r.position.x >= safe.position.x - 0.5 and r.end.x <= safe.end.x + 0.5, "%s magnet=%s: booster name %d on screen (%s)" % [tag, with_magnet, i, r])
						if i > 0:
							check(r.position.x >= inks[i - 1].end.x, "%s magnet=%s: booster names %d and %d apart (%s / %s)" % [tag, with_magnet, i - 1, i, inks[i - 1], r])
				view.state.boosters["magnet"] = 0
				view._place_boosters()
				# The plus at the pill's right end (art x 462..553 of 594) opens the coin shop.
				var wallet: Button = coins.get_node_or_null("GameShopCoins")
				check(wallet != null, "%s: wallet is a button" % tag)
				if wallet != null:
					var plus := pill.position + Vector2(507.0 / 594.0 * pill.size.x, pill.size.y / 2.0)
					check(_box(wallet).has_point(plus), "%s: plus inside the wallet button" % tag)
					check(_box(wallet).size.y >= _box(hud.pause).size.y - 1.0, "%s: wallet button as tall as pause" % tag)
					if level == 99 and lang in ["zh", "en"]:
						wallet.pressed.emit()
						await _frames(3)
						check(app.page_name == "shop", "%s: plus opens the shop (%s)" % [tag, app.page_name])
						if app.page_name == "shop":
							check(String(app.page.get("tab")) == "coins" if app.page.get("tab") != null else true, "%s: coin tab" % tag)
							app.goto("home")
							await _frames(3)
	app.queue_free()
	await _frames(3)
	print("game_hud_tests: %d checks, %d failures" % [checks, failures.size()])
	for f in failures.slice(0, 25):
		print("FAIL ", f)
	quit(0 if failures.is_empty() else 1)
