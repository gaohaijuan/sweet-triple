extends Control
## The whole game: owns the save, wallet, sound, ads and purchases, and swaps
## pages (splash, home, map, shop, game). Pages and popups only ask the app.

signal wallet_changed

const Profile = preload("res://scripts/meta/profile.gd")
const Sound = preload("res://scripts/game/sound.gd")
const AdService = preload("res://scripts/services/ad_service.gd")
const PurchaseService = preload("res://scripts/services/purchase_service.gd")
const Analytics = preload("res://scripts/services/analytics.gd")
const Eligibility = preload("res://scripts/services/eligibility.gd")
const NativeBridge = preload("res://scripts/services/native_bridge.gd")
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
	"yard": preload("res://scripts/ui/pages/yard.gd"),
}

var economy: Dictionary
var levels: Array
var profile: Profile
var sound: Node
var ads: Node
var iap: Node
var analytics: Analytics
var popups: Popups
var page: Control
var page_name := ""
var _shop_source: Control
var _shop_source_name := ""
var _shop_source_mode: Node.ProcessMode
var _shop_source_language := ""
var _shop_source_popups: Array[Dictionary] = []
var _shop_prev_go_back := true
var _thanks_due: Array[String] = []    # purchases waiting for the home page to thank
var popup_layer: Control
var clock_offset := 0          # debug: shift time to test lives and check-in
const DailyCoinAds = preload("res://scripts/services/daily_coin_ads.gd")

var daily_coins: DailyCoinAds
var preview_dir := "user://preview"
var preview_active := false    # "Preview purchases" running: a throwaway save in use
var preview_coins: DailyCoinAds
var _real_profile: Profile
var _real_daily: DailyCoinAds
var _real_world := {}          # the player's own pages and popups, hidden meanwhile
var _preview_bar: Control
var _preview_back: ColorRect
const PREVIEW_BAR := 84.0
var fixed_now := 0             # tests: a clock that stands still
var debug_args := {}
var _prefetching: Array[String] = []
var capture_dir := ""
var capture_clock := 0.0
var capture_index := 0
var last_lives := -1
var unlock_all := false
var teen_rules := {}           # data/teen_rules.json
## The GameAnalytics install ID left on this device (tests stand in one).
var stored_stats_id: Callable = func(): return NativeBridge.ga_stored_id()
var _layout_clock := 0.0
var _house := {}              # data/house.json, read once

func _ready() -> void:
	size = Vector2(1080, 1920)
	_fit_screen()
	get_viewport().size_changed.connect(func():
		var before := Kit.extra
		_fit_screen()
		if preview_active:
			_frame_preview()
		if before != Kit.extra and page_name != "" and page_name != "game":
			_refresh_page()
		elif Kit.android_safe_area.has_area() and page_name == "home" and is_instance_valid(page):
			page.call("fit_android_bands"))
	var app_theme := Theme.new()
	app_theme.default_font = Art.font
	app_theme.default_font_size = 40
	theme = app_theme
	# A store build takes no test arguments from the command line.
	if not store_build():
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
	# A test save keeps its preview beside it; a preview cut short by closing
	# the game never outlives it.
	if debug_args.has("profile"):
		preview_dir = save_path.get_base_dir().path_join("preview")
	drop_preview_save()
	profile = Profile.new(economy, save_path)
	if debug_args.has("fresh"):
		# A clean start: the save, its backups and its order record.
		for file in [save_path, save_path + ".bak", save_path + ".tmp", save_path + ".orders", save_path + ".orders.bak"]:
			if FileAccess.file_exists(file):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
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
	if store_build():
		print("store build: unlock_all=%s ads=%s iap=%s" % [unlock_all, build_on("ads", true), build_on("iap", true)])
	profile.ads_off = not build_on("ads", true)
	profile.iap_off = not build_on("iap", true)
	sound = Sound.new()
	add_child(sound)
	apply_settings()
	if OS.has_feature("qa"):
		_qa_age_reset()
		_qa_prep()
	ads = AdService.new()
	add_child(ads)
	teen_rules = Eligibility.load_rules()
	ads.teen_still_ok = func(): return ads_mode() == "teen"
	ads.setup(not profile.ads_off and not build_on("daily_coin_ads"), ads_mode(true))
	ads.consent_form_closed.connect(_privacy_tip)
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
	ads.ads_removed = func(): return bool(profile.data.no_ads)
	daily_coins = DailyCoinAds.new()
	add_child(daily_coins)
	var worldwide := not mainland_edition()
	var host := OS.get_name()
	var simulation := Callable()
	if worldwide and host == "Windows" and OS.has_feature("windows_preview"):
		simulation = popups.daily_coin_ad_preview
	if host == "Windows" and OS.has_feature("windows_preview"):
		ads.preview = popups.rewarded_ad_preview
	daily_coins.setup(profile, worldwide and host in ["Windows", "Android"],
		worldwide and host == "Android" and (build_on("daily_coin_ads") or store_build()), simulation,
		ads.backend if store_build() else null)
	daily_coins.feedback.connect(func(message: String): toast(message, true))
	daily_coins.credited.connect(func():
		wallet_changed.emit()
		toast(tr("+%d 金币") % daily_coins.amount()))
	analytics = Analytics.new()
	add_child(analytics)
	# A player who sent statistics through GameAnalytics before (up to 1.1.4)
	# keeps that install ID for a deletion request; read from that SDK's own
	# store on the device (the SDK itself is no longer in the game), never made up.
	if String(profile.data.stats_id).is_empty():
		var stored := String(stored_stats_id.call())
		if not stored.is_empty():
			profile.data.stats_id = stored
			save()
	_qa_line("ANALYTICS stored_id present=%s sha=%s" % [not String(profile.data.stats_id).is_empty(), _sha(profile.data.stats_id)])
	analytics.started.connect(func(id: String):
		_qa_line("ANALYTICS firebase_id present=%s sha=%s same_as_stored=%s" % [not id.is_empty(), _sha(id), String(profile.data.firebase_id).is_empty() or id == profile.data.firebase_id])
		if not id.is_empty() and id != profile.data.firebase_id:
			profile.data.firebase_id = id
			save())
	analytics.setup(String(ProjectSettings.get_setting("application/config/version", "")), profile.analytics_ok())
	iap.setup(profile)
	ads.ad_finished.connect(func(placement: String, earned: bool):
		analytics.rewarded(placement, earned, bool(profile.data.no_ads)))
	daily_coins.credited.connect(func():
		analytics.rewarded("daily_coins", true, bool(profile.data.no_ads))
		analytics.reward_granted("daily_coins", bool(profile.data.no_ads)))
	if debug_args.has("level"):
		goto("game", {"level": int(debug_args.level) - 1})
	elif debug_args.has("page"):
		goto(debug_args.page)
	else:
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

func _android_safe_area() -> Rect2:
	if OS.get_name() != "Android":
		# Desktop check of a notched screen: --safe_top=<design px> (splash shots).
		if debug_args.has("safe_top"):
			var top := float(debug_args.safe_top)
			var seen := get_viewport().get_visible_rect()
			return Rect2(Vector2(0, top) - position, Vector2(seen.size.x, seen.size.y - top))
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

## Build switches: --name=value on the command line, else data/build.json
## (set with tools/build_flags.py), else the edition's value, else `fallback`.
##   edition          "global" (Google Play: in-app purchases, languages) or
##                    "cn" (中文版: no purchases, Chinese, coin shop); it
##                    presets the switches below, which can still be set one by one;
##                    an exported build takes it from its preset's feature tag
##                    ("Android 中文版" carries cn, "Android" carries global)
##   unlock_all       every level open on the map (test builds; always off
##                    in a store build)
##   ads              false: no ads anywhere, every ad offer is free
##   iap              false: no purchases and no pack offers or pop-ups
##   zh_only          Chinese only, no language choice
##   simple_settings  settings hold the three switches, the language and the version
##   shop             "classic" (coin packs, starter pack, bundle, remove-ads,
##                    free coins by ad) or "coin" (boosters for coins only)
const EDITIONS := {
	"global": {},
	"cn": {"iap": false, "zh_only": true, "simple_settings": true, "shop": "coin"},
}

## A store build (feature tag "store", on the "Google Play" preset) ignores
## data/build.json, which only switches test builds: these values, then the
## global edition's defaults.
const STORE := {"unlock_all": false, "ads": true, "iap": true, "daily_coin_ads": false}

func store_build() -> bool:
	return OS.has_feature("store")

func build_value(name: String, fallback: Variant) -> Variant:
	if store_build():
		return STORE.get(name, EDITIONS.global.get(name, fallback))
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
	if OS.get_name() == "Android":
		edition = "global"
	edition = String(debug_args.get("edition", edition))
	return EDITIONS.get(edition, {}).get(name, fallback)

func build_on(name: String, fallback := false) -> bool:
	return str(build_value(name, fallback)).to_lower() not in ["false", "0", "off", "no"]

## The mainland China edition (中文版, also the source of the WeChat mini-game
## look): Chinese only, no purchases. Google Play and every overseas build are
## not, whatever the device language.
func mainland_edition() -> bool:
	return OS.has_feature("cn") or build_on("zh_only")

func uses_unified_shop() -> bool:
	return not OS.has_feature("cn") and shop_version() != "coin"

func shop_version() -> String:
	return String(build_value("shop", "classic"))

func now() -> int:
	if fixed_now > 0:
		return fixed_now
	return int(Time.get_unix_time_from_system()) + clock_offset

func apply_settings() -> void:
	var st: Dictionary = profile.data.settings
	sound.set_music(bool(st.music))
	sound.set_effects(bool(st.sfx))
	sound.vibrate_on = bool(st.vibrate)
	sound.start_music()

## After the first consent form where the law asks for one, the player learns
## once where to change their ad choice (Settings > Privacy options).
## The neutral age question (13+ worldwide release), asked once before any
## part of the ads SDK or Google's consent SDK runs: at the first home visit,
## or when the first level's win popup is left (the game's first rewarded
## offers come after it), so a new player still goes straight into level 1.
## Only where real ads could run (or a test run with --age_gate).
func age_question_due() -> bool:
	var applies: bool = debug_args.has("age_gate") or (ads.has_method("age_gate_applies") and ads.age_gate_applies())
	return applies and str(profile.data.age_band) == "" \
		and bool(profile.data.tutorial_done) and not preview_active

## Asks the age question when it is due, then runs `then`. 18 or older starts
## the consent request and ads; any other answer, "prefer not to say" too,
## keeps them off for good.
func ask_age(then := Callable()) -> void:
	if not age_question_due():
		if then.is_valid():
			then.call()
		return
	popups.age_question(func(band: String):
		profile.data.age_band = band
		save()
		var mode := ads_mode(true)
		if mode == "adult":
			ads.start_for_adult()
			daily_coins.attach(ads.backend)
		elif mode == "teen":
			ads.start_for_teen()
			daily_coins.attach(ads.backend)
		elif ads.has_method("note_answer"):
			ads.note_answer(band)
		analytics.allow(profile.analytics_ok())
		if then.is_valid():
			then.call())

## Region signals for the teen-ad rules: the SIM and network countries
## (CandyBridge). QA builds only may stand in a simulated region with
## "region" in user://qa_ump.json ("gb", "unknown", "conflict", "multi_sim").
func region_signals() -> Dictionary:
	if OS.has_feature("qa"):
		var region := String(_qa_settings().get("region", ""))
		if region != "":
			return {"unknown": {}, "conflict": {"sim": "gb", "network": "fr", "sims": 1},
				"multi_sim": {"sim": "gb", "network": "gb", "sims": 2}}.get(region, {"sim": region, "network": region, "sims": 1})
	return NativeBridge.region_signals()

## How ads may run for this player now: "adult", "teen" or "none"
## (Eligibility). QA builds only may open the teen rows for the simulated
## region ("teen_rules_open": true), logged as QA_SIMULATED.
func ads_mode(noted := false) -> String:
	var region := Eligibility.region(region_signals())
	var rules := teen_rules
	var simulated := OS.has_feature("qa") and bool(_qa_settings().get("teen_rules_open", false)) and String(region.country) != ""
	var simulated_region := OS.has_feature("qa") and String(_qa_settings().get("region", "")) != ""
	if simulated:
		rules = {"rows": [{"countries": [region.country], "13_15": true, "16_17": true}]}
	var mode := Eligibility.ads_mode(String(profile.data.age_band), String(region.country), rules)
	if mode == "teen" and ads:
		ads.teen_config = Eligibility.teen_config(String(profile.data.age_band), String(region.country), rules)
	if log:
		_qa_line("AGE eligibility band=%s country=%s why=%s mode=%s%s%s" % [profile.data.age_band if profile.data.age_band != "" else "none", region.country if region.country != "" else "-", region.why, mode,
			" QA_SIMULATED_REGION" if simulated_region else "", " QA_SIMULATED_RULES" if simulated else ""])
	return mode

func _qa_settings() -> Dictionary:
	var path := "user://qa_ump.json"
	if not OS.has_feature("qa") or not FileAccess.file_exists(path):
		return {}
	var settings = JSON.parse_string(FileAccess.get_file_as_string(path))
	return settings if settings is Dictionary else {}

func _qa_line(text: String) -> void:
	if OS.has_feature("qa"):
		print(text)

## A short hash for QA logs: equal IDs can be matched without showing them.
static func _sha(text: String) -> String:
	return text.sha256_text().left(8) if not text.is_empty() else "-"

## QA builds: {"prep": {...}} in user://qa_ump.json sets up the save once at
## this start, so a device run reaches every reward button quickly. Keys:
## coins, lives, unlocked, boosters {kind: n}, stars {level: n},
## checkin_reset, ads_reset (today's ad counts), age_band, tutorial_done.
func _qa_prep() -> void:
	var settings := _qa_settings()
	var prep = settings.get("prep")
	if not prep is Dictionary:
		return
	settings.erase("prep")
	var f := FileAccess.open("user://qa_ump.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings))
		f.close()
	for key in ["coins", "lives", "unlocked"]:
		if prep.has(key):
			profile.data[key] = int(prep[key])
	if prep.has("lives"):
		profile.data.lives_at = now()
	if prep.get("boosters") is Dictionary:
		for kind in prep.boosters:
			profile.data.boosters[kind] = int(prep.boosters[kind])
	if prep.get("stars") is Dictionary:
		for level in prep.stars:
			profile.data.stars[str(level)] = int(prep.stars[level])
	if bool(prep.get("checkin_reset", false)):
		profile.data.checkin.last = ""
	if bool(prep.get("ads_reset", false)):
		profile.data.ads_today = {"date": "", "counts": {}}
		profile.data.daily_coin_ad = {"date": "", "count": 0}
	if String(prep.get("age_band", "")) in Profile.AGE_BANDS:
		profile.data.age_band = String(prep.age_band)
	if prep.has("tutorial_done"):
		profile.data.tutorial_done = bool(prep.tutorial_done)
	profile.save()
	print("QA prep %s" % [prep.keys()])

## QA builds: {"age_reset": true} in user://qa_ump.json clears the age answer
## at this start (once), so a device script can replay the question.
func _qa_age_reset() -> void:
	var path := "user://qa_ump.json"
	if not FileAccess.file_exists(path):
		return
	var settings = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not settings is Dictionary or not settings.get("age_reset", false):
		return
	settings.erase("age_reset")
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings))
		f.close()
	profile.data.age_band = ""
	profile.save()
	print("AGE reset")

func _privacy_tip() -> void:
	if ads.privacy_options_required() and not bool(profile.data.get("privacy_tip_seen", false)):
		profile.data.privacy_tip_seen = true
		save()
		popups.privacy_tip()

## Billing has already durably updated the wallet before this notification.
func _purchase_delivered(id: String, restored: bool) -> void:
	wallet_changed.emit()
	if page_name == "home" and not popups.is_open():
		goto("home")
	elif page_name == "shop" and uses_unified_shop():
		page.call("refresh_prices")
	if not restored:
		analytics.purchase(id, PurchaseService.offers.get(id, {}))
		# An order found while the game starts (one redeemed in the Play Store,
		# say) would be closed by the move to home or cover the first-launch
		# welcome, so its thanks wait for the home page.
		if page_name in ["", "splash"]:
			_thanks_due.append(id)
		else:
			popups.purchase_done(id, profile.iap(id))

## "Preview purchases" (Play review access, open to every player): the game
## goes on with a copy of the player's save in user://preview, so the nine
## products and the ad rewards can be tried, levels played and the house
## decorated, for free and with nothing kept. The copy has no orders, receipts
## or Ad Skip of the player's, so every product shows from scratch. The
## player's own pages and popups wait hidden; billing, ads and analytics
## pause; a banner over every page shows the preview and ends it.
## The player's save is written first, as on any save; from that moment until
## exit_preview nothing touches it.
func enter_preview() -> void:
	# A level in play is never swapped out from under the player.
	if preview_active or page_name == "game":
		return
	save()
	_real_profile = profile
	var start := page_name if page_name in ["home", "map", "house", "yard", "shop"] else "home"
	_real_world = {"page": page, "name": page_name, "mode": page.process_mode if is_instance_valid(page) else Node.PROCESS_MODE_INHERIT,
		"shop": _shop_source, "shop_name": _shop_source_name, "shop_mode": _shop_source_mode,
		"shop_language": _shop_source_language, "shop_popups": _shop_source_popups,
		"shop_go_back": _shop_prev_go_back, "go_back": get_tree().quit_on_go_back, "popups": []}
	for overlay: Control in popups.open:
		_real_world.popups.append({"node": overlay, "mode": overlay.process_mode})
		overlay.hide()
		overlay.process_mode = Node.PROCESS_MODE_DISABLED
	popups.open.clear()
	if is_instance_valid(page):
		page.hide()
		page.process_mode = Node.PROCESS_MODE_DISABLED
	page = null
	page_name = ""
	_shop_source = null
	_shop_source_popups = []
	_shop_prev_go_back = true
	drop_preview_save()
	DirAccess.make_dir_recursive_absolute(preview_dir)
	var trial := Profile.new(economy, preview_dir.path_join("profile.json"))
	trial.data = profile.data.duplicate(true)
	trial.data.purchases = {}
	trial.data.purchase_receipts = {}
	trial.data.no_ads = false
	trial.ads_off = profile.ads_off
	trial.iap_off = profile.iap_off
	trial.save()
	profile = trial
	preview_active = true
	ads.paused = true
	iap.paused = true
	daily_coins.paused = true
	analytics.muted = true
	preview_coins = DailyCoinAds.new()
	add_child(preview_coins)
	preview_coins.setup(trial, true, false)
	preview_coins.feedback.connect(func(message: String): toast(message, true))
	preview_coins.credited.connect(func():
		wallet_changed.emit()
		toast(tr("+%d 金币") % preview_coins.amount()))
	_real_daily = daily_coins
	daily_coins = preview_coins
	_frame_preview()
	if start == "shop" and uses_unified_shop():
		get_tree().quit_on_go_back = false
		_create_page("shop", {"tab": "coins"})
	else:
		get_tree().quit_on_go_back = true
		_create_page(start, {})
	wallet_changed.emit()

func exit_preview() -> void:
	if not preview_active:
		return
	preview_active = false
	# The whole preview goes first, hidden and with every button cut off, so
	# nothing left over can act on the player's save once it is back.
	popups.drop_all()
	for left in [page, _shop_source]:
		if is_instance_valid(left):
			popups.disarm(left)
			left.hide()
			left.queue_free()
	for saved in _shop_source_popups:
		if is_instance_valid(saved.node):
			popups.disarm(saved.node)
			saved.node.hide()
			saved.node.queue_free()
	profile = _real_profile
	_real_profile = null
	daily_coins = _real_daily
	_real_daily = null
	preview_coins.queue_free()
	preview_coins = null
	drop_preview_save()
	analytics.muted = false
	# The player's own pages and popups come back as they were.
	var w := _real_world
	_real_world = {}
	page = w.page
	page_name = w.name
	_shop_source = w.shop
	_shop_source_name = w.shop_name
	_shop_source_mode = w.shop_mode
	_shop_source_language = w.shop_language
	_shop_source_popups = w.shop_popups
	_shop_prev_go_back = w.shop_go_back
	get_tree().quit_on_go_back = w.go_back
	_frame_preview()
	for saved in w.popups:
		var overlay: Control = saved.node
		if is_instance_valid(overlay) and not overlay.is_queued_for_deletion():
			overlay.process_mode = saved.mode
			overlay.show()
			popups.open.append(overlay)
	# Language and sound changed in the preview stay there.
	var language := Lang.code
	_use_language(String(profile.data.settings.lang))
	apply_settings()
	if not is_instance_valid(page):
		goto("home")
	else:
		page.process_mode = w.mode
		page.show()
		if language != Lang.code:
			if page_name == "game":
				page.get("view").refresh_language()
			elif not popups.is_open():
				_refresh_page()
	wallet_changed.emit()
	# Ads, the daily coin task and Play results held meanwhile carry on next
	# frame, once the preview's nodes are gone.
	_resume_services.call_deferred()

func _resume_services() -> void:
	if not preview_active:
		ads.paused = false
		iap.paused = false
		daily_coins.paused = false

## The preview's frame: the page and popups shrink a little inside a pink
## border, under a banner on every page that says so and ends it.
func _frame_preview() -> void:
	for n in [_preview_bar, _preview_back]:
		if is_instance_valid(n):
			popups.disarm(n)
			n.hide()
			n.queue_free()
	_preview_bar = null
	_preview_back = null
	for c in [popup_layer, page]:
		if is_instance_valid(c):
			c.scale = Vector2.ONE
			c.position = Vector2.ZERO
	if not preview_active:
		return
	var screen := Kit.screen_rect()
	_preview_back = ColorRect.new()
	_preview_back.color = Color("#F7C6D6")
	_preview_back.position = screen.position
	_preview_back.size = screen.size
	_preview_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_preview_back)
	move_child(_preview_back, 0)
	_fit_preview(popup_layer)
	if is_instance_valid(page):
		_fit_preview(page)
	_preview_bar = Control.new()
	_preview_bar.name = "PreviewBar"
	_preview_bar.position = Vector2(0, Kit.band_shift(0.0))
	_preview_bar.size = Vector2(1080, PREVIEW_BAR)
	_preview_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_preview_bar)
	var strip := ColorRect.new()
	strip.color = Color("#E8457F")
	strip.size = _preview_bar.size
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_bar.add_child(strip)
	var note := Kit.text_at(_preview_bar, "预览模式:这里的变化不会保留", Rect2(24, 8, 556, 68), 34, Color.WHITE)
	note.horizontal_alignment = Kit.leading_alignment()
	var products := Kit.pill("付费商品", "cream", Vector2(236, 64))
	products.name = "PreviewProducts"
	products.position = Vector2(592, 10)
	products.pressed.connect(func(): popups.preview_purchases())
	_preview_bar.add_child(products)
	var leave := Kit.pill("退出", "cream", Vector2(216, 64))
	leave.name = "PreviewExit"
	leave.position = Vector2(844, 10)
	leave.pressed.connect(exit_preview)
	_preview_bar.add_child(leave)
	if Lang.is_rtl():
		note.position.x = 1080 - 24 - note.size.x
		products.position.x = 1080 - 592 - products.size.x
		leave.position.x = 1080 - 844 - leave.size.x

## Fits a full-screen layer under the banner, centred, keeping its proportions.
func _fit_preview(c: Control) -> void:
	var top := Kit.band_shift(0.0)
	var k := 1.0 - PREVIEW_BAR / (1920.0 + Kit.band_shift(1.0) - top)
	c.scale = Vector2(k, k)
	c.position = Vector2(1080.0 * (1.0 - k) / 2.0, PREVIEW_BAR + top * (1.0 - k))

func drop_preview_save() -> void:
	var dir := DirAccess.open(preview_dir)
	if dir == null:
		return
	for f in dir.get_files():
		dir.remove(f)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(preview_dir))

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

## data/house.json (rooms in unlock order, colours), read once.
func house_data() -> Dictionary:
	if _house.is_empty():
		_house = JSON.parse_string(FileAccess.get_file_as_string("res://data/house.json"))
	return _house

func house_rooms() -> Array:
	return house_data().rooms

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
	if preview_active:
		_fit_preview(page)
	var built_at := Time.get_ticks_msec()
	page.call("setup", self, args)
	if OS.has_feature("qa"):
		print("STARTUP page=%s setup_ms=%d at=%d" % [name, Time.get_ticks_msec() - built_at, Time.get_ticks_msec()])
	# A new player's first page after the welcome is level 1's tutorial.
	if name == "home" or name == "game":
		for id in _thanks_due:
			popups.purchase_done(id, profile.iap(id))
		_thanks_due.clear()

## Starts loading the shop's pictures (assets/ui/shop_gp, 35 files) on worker
## threads, so opening it a moment later does not stall on them: the coin
## shortfall note shows for 0.8 s before the shop opens, and the shop's first
## build took 0.8-1.3 s on the QA emulator (qa-121 on 69).
const PREFETCH_DIRS := {"shop": "res://assets/ui/shop_gp/"}

func prefetch_page(name: String) -> void:
	var dir: String = PREFETCH_DIRS.get(name, "")
	if dir == "":
		return
	for f in ResourceLoader.list_directory(dir):
		var p := dir + f
		if not f.ends_with(".png") or Art.has_cached(p) or p in _prefetching:
			continue
		if ResourceLoader.load_threaded_request(p, "", true) == OK:
			_prefetching.append(p)

## Pictures prefetched and finished join the picture cache.
func _collect_prefetch() -> void:
	for p in _prefetching:
		if ResourceLoader.load_threaded_get_status(p) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			Art.keep(p, ResourceLoader.load_threaded_get(p))
	_prefetching.clear()

func open_shop(tab := "boosters", product := "") -> void:
	_collect_prefetch()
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
	# Back from the background (the network or SIM may have changed): a teen
	# who is no longer covered gets no cached ad.
	if what == NOTIFICATION_APPLICATION_RESUMED and ads and ads.has_method("recheck"):
		ads.recheck()
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and popups and popups.age_back.is_valid():
		popups.age_back.call()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST and page_name == "shop" and uses_unified_shop():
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

## A short message that floats up and fades, on a dark rounded plate, so it reads over any page or
## popup (1.1.9 Redmi check: "No purchases to restore" in white over the
## Settings list sat between two rows and could hardly be read). Readable
## for about two seconds.
func toast(text: String, fit := false) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 46)
	l.add_theme_color_override("font_color", Color.WHITE)
	l.add_theme_color_override("font_outline_color", Color(0.35, 0.12, 0.08, 0.6))
	l.add_theme_constant_override("outline_size", 4)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.29, 0.13, 0.09, 0.9)
	sb.set_corner_radius_all(44)
	sb.content_margin_left = 48
	sb.content_margin_right = 48
	sb.content_margin_top = 18
	sb.content_margin_bottom = 22
	sb.shadow_color = Color(0, 0, 0, 0.25)
	sb.shadow_size = 10
	sb.shadow_offset = Vector2(0, 4)
	plate.add_theme_stylebox_override("panel", sb)
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(l)
	add_child(plate)
	if fit:
		l.clip_text = true
		l.custom_minimum_size = Vector2(904, 0)
		Kit.shrink_to_fit(l, 904.0, 80.0)
	var w := minf(1000.0, plate.get_combined_minimum_size().x)
	plate.size = Vector2(w, plate.get_combined_minimum_size().y)
	plate.position = Vector2((1080.0 - w) / 2.0, 1500)
	var tw := plate.create_tween()
	tw.tween_property(plate, "position:y", 1380.0, 0.9).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(plate, "modulate:a", 0.0, 0.5).set_delay(1.6)
	tw.tween_callback(plate.queue_free)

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
	_layout_clock += delta
	if Kit.android_safe_area.has_area() and _layout_clock >= 0.25:
		_layout_clock = 0.0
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
