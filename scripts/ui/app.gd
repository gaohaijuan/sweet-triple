extends Control
## The whole game: owns the save, wallet, sound, ads and purchases, and swaps
## pages (splash, home, map, shop, game). Pages and popups only ask the app.

signal wallet_changed

const Profile = preload("res://scripts/meta/profile.gd")
const Sound = preload("res://scripts/game/sound.gd")
const AdService = preload("res://scripts/services/ad_service.gd")
const PurchaseService = preload("res://scripts/services/purchase_service.gd")
const Popups = preload("res://scripts/ui/popups.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Art = preload("res://scripts/game/art.gd")
const Lang = preload("res://scripts/core/lang.gd")
const PAGES := {
	"splash": preload("res://scripts/ui/pages/splash.gd"),
	"home": preload("res://scripts/ui/pages/home.gd"),
	"map": preload("res://scripts/ui/pages/map.gd"),
	"shop": preload("res://scripts/ui/pages/shop.gd"),
	"shop_coin": preload("res://scripts/ui/pages/shop_coin.gd"),
	"game": preload("res://scripts/ui/pages/game_page.gd"),
	"house": preload("res://scripts/ui/pages/house.gd"),
}

var economy: Dictionary
var levels: Array
var profile: Profile
var sound: Node
var ads: Node
var iap: Node
var popups: Popups
var page: Control
var page_name := ""
var _shop_source: Control
var _shop_source_name := ""
var _shop_source_mode: Node.ProcessMode
var _shop_source_language := ""
var _shop_source_popups: Array[Dictionary] = []
var _shop_prev_go_back := true
var popup_layer: Control
var clock_offset := 0          # debug: shift time to test lives and check-in
const DailyCoinAds = preload("res://scripts/services/daily_coin_ads.gd")

var daily_coins: DailyCoinAds
var debug_args := {}
var capture_dir := ""
var capture_clock := 0.0
var capture_index := 0
var last_lives := -1
var unlock_all := false
var _native_layout_clock := 0.0
var _native_window_signature := ""
var native_host_path := "/tmp/sweet-triple-wechat/host.json"

func _ready() -> void:
	size = Vector2(1080, 1920)
	_fit_screen()
	get_viewport().size_changed.connect(func():
		var before := Kit.extra
		_fit_screen()
		if before != Kit.extra and page_name != "" and page_name != "game":
			_refresh_page()
		elif Kit.android_safe_area.has_area() and page_name == "home" and is_instance_valid(page):
			page.call("fit_android_bands"))
	var app_theme := Theme.new()
	app_theme.default_font = Art.font
	app_theme.default_font_size = 40
	theme = app_theme
	for arg in OS.get_cmdline_user_args():
		var kv: PackedStringArray = arg.trim_prefix("--").split("=", true, 1)
		debug_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_fit_screen()
	capture_dir = debug_args.get("capture", "")
	if capture_dir != "":
		DirAccess.make_dir_recursive_absolute(capture_dir)
	economy = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	levels = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels.json")).levels
	var save_path: String = debug_args.get("profile", Profile.SAVE_PATH)
	var had_profile := FileAccess.file_exists(save_path)
	profile = Profile.new(economy, save_path)
	if debug_args.has("fresh") and FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	profile.load_or_create(now())
	if debug_args.has("coins"):
		profile.data.coins = int(debug_args.coins)
	if debug_args.has("lang"):
		profile.data.settings.lang = debug_args.lang
	elif build_on("zh_only"):
		profile.data.settings.lang = "zh"
	_use_language(String(profile.data.settings.lang))
	# Test builds may open every level on the map without touching progress.
	unlock_all = build_on("unlock_all")
	profile.ads_off = not build_on("ads", true)
	profile.iap_off = not build_on("iap", true)
	sound = Sound.new()
	add_child(sound)
	apply_settings()
	ads = AdService.new()
	add_child(ads)
	ads.setup(not profile.ads_off and not build_on("daily_coin_ads"))
	iap = PurchaseService.new()
	add_child(iap)
	iap.on_delivered = _purchase_delivered
	iap.prices_changed.connect(func():
		if page_name == "shop" and uses_unified_shop():
			page.call("refresh_prices")
		elif page_name in ["shop", "home"] and not popups.is_open():
			goto(page_name))
	popups = Popups.new(self)
	popup_layer = Control.new()
	popup_layer.size = size
	popup_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(popup_layer)
	ads.overlay_parent = self
	ads.ad_free = profile.ad_free
	daily_coins = DailyCoinAds.new()
	add_child(daily_coins)
	var worldwide := not OS.has_feature("wechat") and not OS.has_feature("cn") and not debug_args.has("wechat-preview") and not build_on("zh_only")
	var host := OS.get_name()
	var simulation := Callable()
	if worldwide and host == "Windows" and OS.has_feature("windows_preview"):
		simulation = popups.daily_coin_ad_preview
	daily_coins.setup(profile, worldwide and host in ["Windows", "Android"], worldwide and host == "Android" and build_on("daily_coin_ads"), simulation)
	daily_coins.feedback.connect(func(message: String): toast(message, true))
	daily_coins.credited.connect(func():
		wallet_changed.emit()
		toast(tr("+%d 金币") % daily_coins.amount()))
	iap.setup(profile)
	if debug_args.has("level"):
		goto("game", {"level": int(debug_args.level) - 1})
	elif debug_args.has("page"):
		goto(debug_args.page)
	else:
		# The desktop WeChat preview follows the release entry flow without
		# resetting existing desktop progress or accepting privacy on its behalf.
		var emulate_wechat := debug_args.has("wechat-preview")
		var first_entry: bool = preload("res://scripts/services/wechat_first_run.gd").start_if_needed(self, OS.has_feature("wechat") or (emulate_wechat and not had_profile))
		if not first_entry:
			goto("splash")
	if debug_args.has("open"):
		get_tree().create_timer(1.2).timeout.connect(func(): popups.debug_open(debug_args.open))

## Centres the 1080x1920 design on screens taller than 9:16 (e.g. folding
## phones' cover screens, 21:9 phones); pages then move their top and bottom
## menus out to the screen edges (Kit.band_shift). Wider screens get side bars
## from the stretch mode; the clear colour keeps them soft.
func _fit_screen() -> void:
	var h: float = get_viewport().get_visible_rect().size.y
	Kit.extra = maxf(0.0, (h - 1920.0) / 2.0)
	position.y = Kit.extra
	Kit.android_safe_area = _android_safe_area()
	Kit.inset_top = 0.0
	Kit.inset_bottom = 0.0
	if OS.has_feature("mobile"):
		var screen := DisplayServer.screen_get_size()
		var safe := DisplayServer.get_display_safe_area()
		if screen.x > 0:
			var k := 1080.0 / screen.x
			Kit.inset_top = safe.position.y * k
			Kit.inset_bottom = (screen.y - safe.end.y) * k
	Kit.native_header_active = OS.has_feature("wechat") or debug_args.has("wechat-preview")
	Kit.native_header_y = 168.0 - Kit.extra
	Kit.native_capsule_left = 1080.0
	var window := _wechat_window()
	_native_window_signature = JSON.stringify(window)
	if not Kit.native_header_active or window.is_empty():
		return
	var width := float(window.get("width", 0))
	var height := float(window.get("height", 0))
	if not is_finite(width) or not is_finite(height) or width <= 0 or height <= 0:
		return
	var factor := 1080.0 / width
	var safe: Variant = window.get("safe")
	var top := 0.0
	if safe is Dictionary:
		top = clampf(float(safe.get("top", 0)), 0.0, height)
	Kit.native_header_y = (top + 24.0) * factor - Kit.extra
	var capsule: Variant = window.get("capsule")
	if capsule is Dictionary:
		var rect := Rect2(float(capsule.get("left", 0)), float(capsule.get("top", 0)), float(capsule.get("width", 0)), float(capsule.get("height", 0)))
		if rect.size.x > 0 and rect.size.y > 0 and rect.position.x >= 0 and rect.position.y >= 0 and rect.end.x <= width and rect.end.y <= height:
			Kit.native_header_y = rect.get_center().y * factor - Kit.extra
			Kit.native_capsule_left = rect.position.x * factor

func _android_safe_area() -> Rect2:
	if OS.get_name() != "Android" or OS.has_feature("wechat"):
		return Rect2()
	var viewport := get_viewport()
	var visible := viewport.get_visible_rect()
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var transform := viewport.get_screen_transform()
	if safe.has_area() and not is_zero_approx(transform.determinant()):
		var clipped := visible.intersection(transform.affine_inverse() * safe)
		if clipped.has_area():
			visible = clipped
	return Rect2(visible.position - position, visible.size)

func _wechat_window() -> Dictionary:
	if not Kit.native_header_active:
		return {}
	var file := FileAccess.open(native_host_path, FileAccess.READ)
	if file == null or file.get_length() > 16384:
		return {}
	var host: Variant = JSON.parse_string(file.get_as_text())
	if host is Dictionary and host.get("schema") == 1 and host.get("window") is Dictionary:
		return host.window
	return {}

## Build switches: --name=value on the command line, else data/build.json
## (set with tools/build_flags.py), else the edition's value, else `fallback`.
##   edition          "global" (Google Play: in-app purchases, languages) or
##                    "cn" (中文版: no purchases, Chinese, coin shop); it
##                    presets the switches below, which can still be set one by one;
##                    an exported build takes it from its preset's feature tag
##                    ("Android 中文版" carries cn, "Android" carries global)
##   unlock_all       every level open on the map (test builds)
##   ads              false: no ads anywhere, every ad offer is free
##   iap              false: no purchases and no pack offers or pop-ups
##   zh_only          Chinese only, no language choice
##   simple_settings  settings hold the three switches, the language and the version
##   shop             "classic" (coin packs, starter pack, bundle, remove-ads,
##                    free coins by ad) or "coin" (boosters for coins only)
##   capsule          top bars keep the top right free for the WeChat mini-game
##                    menu capsule (x >= 690, centre ~y 120 of the top band)
const EDITIONS := {
	"global": {},
	"cn": {"iap": false, "zh_only": true, "simple_settings": true, "shop": "coin", "capsule": true},
}

func build_value(name: String, fallback: Variant) -> Variant:
	if debug_args.has(name):
		return debug_args[name]
	var d = {}
	if FileAccess.file_exists("res://data/build.json"):
		d = JSON.parse_string(FileAccess.get_file_as_string("res://data/build.json"))
	if d is Dictionary and d.has(name):
		return d[name]
	var edition: String = String(d.get("edition", "global") if d is Dictionary else "global")
	for tag in EDITIONS:
		if OS.has_feature(tag):
			edition = tag
	if OS.has_feature("wechat") or debug_args.has("wechat-preview"):
		edition = "cn"
	elif OS.get_name() == "Android":
		edition = "global"
	edition = String(debug_args.get("edition", edition))
	return EDITIONS.get(edition, {}).get(name, fallback)

func build_on(name: String, fallback := false) -> bool:
	return str(build_value(name, fallback)).to_lower() not in ["false", "0", "off", "no"]

func uses_unified_shop() -> bool:
	return not OS.has_feature("wechat") and not OS.has_feature("cn") and not debug_args.has("wechat-preview") and shop_version() != "coin"

func shop_version() -> String:
	return String(build_value("shop", "classic"))

func now() -> int:
	return int(Time.get_unix_time_from_system()) + clock_offset

func apply_settings() -> void:
	var st: Dictionary = profile.data.settings
	sound.set_music(bool(st.music))
	sound.set_effects(bool(st.sfx))
	sound.vibrate_on = bool(st.vibrate)
	sound.start_music()

## Billing has already durably updated the wallet before this notification.
func _purchase_delivered(id: String, restored: bool) -> void:
	wallet_changed.emit()
	if page_name == "home" and not popups.is_open():
		goto("home")
	elif page_name == "shop" and uses_unified_shop():
		page.call("refresh_prices")
	if not restored:
		popups.purchase_done(id, profile.iap(id))

func save() -> void:
	# Level-gated offers (the ¥0.1 limited pack) start their clock on reaching their level.
	profile.start_offers(now())
	profile.save()
	wallet_changed.emit()

## Switches the game language. Plain labels follow on their own; menu pages
## are rebuilt for the composed ones (a level in play is left running).
func set_language(lang: String) -> void:
	profile.data.settings.lang = lang
	profile.data.settings.lang_chosen = not lang.is_empty()
	_use_language(lang)
	save()
	if page_name == "game":
		page.get("view").refresh_language()
	elif not page_name.is_empty():
		_refresh_page()

func _use_language(lang: String) -> void:
	Lang.use(lang)
	theme.default_font = Art.font

func goto(name: String, args := {}) -> void:
	if uses_unified_shop() and name in ["shop", "shop_coin"]:
		open_shop(String(args.get("tab", "boosters")), String(args.get("product", "")))
		return
	popups.close_all()
	if page_name == "shop" and uses_unified_shop():
		get_tree().quit_on_go_back = _shop_prev_go_back
		_discard_shop_source()
	if page:
		page.queue_free()
	_create_page(name, args)

func _create_page(name: String, args: Dictionary) -> void:
	page_name = name
	page = Control.new()
	page.set_script(PAGES["shop_coin" if name == "shop" and shop_version() == "coin" else name])
	page.size = size
	add_child(page)
	move_child(page, popup_layer.get_index())
	page.call("setup", self, args)

func open_shop(tab := "boosters", product := "") -> void:
	if not uses_unified_shop():
		goto("shop")
		return
	if page_name == "shop":
		page.call("open_tab", tab, product)
		return
	_shop_prev_go_back = get_tree().quit_on_go_back
	get_tree().quit_on_go_back = false
	_shop_source = page
	_shop_source_name = page_name
	_shop_source_language = Lang.code
	if is_instance_valid(page):
		_shop_source_mode = page.process_mode
		page.hide()
		page.process_mode = Node.PROCESS_MODE_DISABLED
	for overlay: Control in popups.open:
		_shop_source_popups.append({"node": overlay, "mode": overlay.process_mode})
		overlay.hide()
		overlay.process_mode = Node.PROCESS_MODE_DISABLED
	popups.open.clear()
	_create_page("shop", {"tab": tab, "product": product})

func close_shop() -> void:
	if page_name != "shop":
		return
	if not uses_unified_shop() or not is_instance_valid(_shop_source):
		goto("home")
		return
	popups.close_all()
	page.hide()
	page.queue_free()
	page = _shop_source
	page_name = _shop_source_name
	_shop_source = null
	get_tree().quit_on_go_back = _shop_prev_go_back
	page.process_mode = _shop_source_mode
	page.show()
	for saved in _shop_source_popups:
		var overlay: Control = saved.node
		if is_instance_valid(overlay) and not overlay.is_queued_for_deletion():
			overlay.process_mode = saved.mode
			overlay.show()
			popups.open.append(overlay)
	_shop_source_popups.clear()
	if _shop_source_language != Lang.code:
		if page_name == "game":
			page.get("view").refresh_language()
		elif not popups.is_open():
			_refresh_page()

func _discard_shop_source() -> void:
	if is_instance_valid(_shop_source):
		_shop_source.queue_free()
	_shop_source = null
	for saved in _shop_source_popups:
		if is_instance_valid(saved.node):
			saved.node.queue_free()
	_shop_source_popups.clear()

func _refresh_page() -> void:
	if page_name == "shop" and uses_unified_shop():
		var remembered: Dictionary = page.call("position_in_shop")
		popups.close_all()
		page.hide()
		page.queue_free()
		_create_page("shop", remembered)
	else:
		goto(page_name)

func shop_back() -> void:
	if popups.is_open():
		popups.close({"root": popups.open.back()})
	else:
		close_shop()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and page_name == "shop" and uses_unified_shop():
		shop_back()

func level_def(index: int) -> Dictionary:
	return levels[clampi(index, 0, levels.size() - 1)]

func current_level_index() -> int:
	return clampi(int(profile.data.unlocked) - 1, 0, levels.size() - 1)

## "normal", "hard" or "super" from the authored difficulty.
func difficulty(index: int) -> String:
	var r: float = float(level_def(index).get("target_rating", 5.0))
	# Re-tiered 2026-11-09 with the harder curve: ordinary levels sit at 6-7.
	return "super" if r >= 8.25 else ("hard" if r >= 7.25 else "normal")

## Short message that floats up and fades.
func toast(text: String, fit := false) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 48)
	l.add_theme_color_override("font_color", Color.WHITE)
	l.add_theme_color_override("font_outline_color", Color("#9C3219"))
	l.add_theme_constant_override("outline_size", 12)
	l.size = Vector2(1080, 100)
	l.position = Vector2(0, 1500)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	if fit:
		l.clip_text = true
		l.position.x = 40
		l.size = Vector2(1000, 100)
		Kit.shrink_to_fit(l, l.size.x, l.size.y)
	var tw := l.create_tween()
	tw.tween_property(l, "position:y", 1380.0, 0.9).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.6).set_delay(0.6)
	tw.tween_callback(l.queue_free)

var reported := {}

## Capture runs in a non-Chinese language print each visible text still
## showing Chinese once ("UNTRANSLATED ..."), so screenshots double as a check.
func _report_untranslated(n: Node) -> void:
	if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
		return
	if n is Label or n is Button:
		var shown: String = tr(n.text)
		if shown not in reported and Lang.looks_untranslated(shown):
			reported[shown] = true
			print("UNTRANSLATED %s | %s" % [n.get_path(), shown.replace("\n", " / ")])
	for c in n.get_children():
		_report_untranslated(c)

func _process(delta: float) -> void:
	_native_layout_clock += delta
	if Kit.native_header_active and _native_layout_clock >= 0.25:
		_native_layout_clock = 0.0
		if JSON.stringify(_wechat_window()) != _native_window_signature:
			_fit_screen()
			if page_name != "" and page_name != "game" and is_instance_valid(page) and not popups.is_open():
				goto(page_name)
	elif Kit.android_safe_area.has_area() and _native_layout_clock >= 0.25:
		_native_layout_clock = 0.0
		var safe := _android_safe_area()
		if safe != Kit.android_safe_area:
			Kit.android_safe_area = safe
			if page_name == "home" and is_instance_valid(page):
				page.call("fit_android_bands")
	var lives := profile.lives(now())
	if lives != last_lives:
		last_lives = lives
		wallet_changed.emit()
	if capture_dir != "":
		capture_clock += delta
		if capture_clock >= float(debug_args.get("capture_every", "0.1")):
			capture_clock = 0.0
			get_viewport().get_texture().get_image().save_png("%s/frame_%04d.png" % [capture_dir, capture_index])
			capture_index += 1
			if not Lang.is_zh():
				_report_untranslated(get_tree().root)
