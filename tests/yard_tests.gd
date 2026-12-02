extends SceneTree
## The garden outside the candy house (1.2.1): each look bought once like
## furniture, bought looks switched free, bare ground always free, unpriced
## pieces never sold (and never free), old saves read as a bare garden, the
## house outside following the living-room wallpaper, and the approved
## layer sizes and positions (data/yard.json against assets/yard).
## godot --headless --path . --script res://tests/yard_tests.gd

const Profile = preload("res://scripts/meta/profile.gd")
const Prices = preload("res://scripts/house/prices.gd")

var checks := 0
var failures := 0

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ", what)

func _init() -> void:
	var economy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	var yard: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/yard.json"))
	_layers(yard)
	_prices()
	_buying(economy)
	_old_saves(economy)
	_house_outside(yard)
	print("yard_tests: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)

func _layers(yard: Dictionary) -> void:
	check(Vector2(yard.canvas[0], yard.canvas[1]) == Vector2(1080, 1620) and Vector2(yard.offset[0], yard.offset[1]) == Vector2(0, 150), "garden 1080x1620 at (0,150)")
	var base: Texture2D = load("res://assets/yard/yard_base.png")
	check(base != null and base.get_size() == Vector2(1080, 1620), "base at original size")
	for z in yard.zones:
		for st in ["A", "B", "C", "empty"]:
			var t: Texture2D = load("res://assets/yard/%s.png" % z.styles[st].art)
			check(t != null and t.get_size() == Vector2(z.size[0], z.size[1]), "%s %s at original size" % [z.id, st])
		check(z.mask.size() >= 3, "%s has a tap outline" % z.id)
		# Drawer cards: each look's centrepiece drawn alone, no border (2026-12-02).
		for st in ["A", "B", "C"]:
			var icon: Texture2D = load("res://assets/yard/icons/%s_%s.png" % [z.id, st])
			check(icon != null and icon.get_size() == Vector2(520, 400), "%s %s has its own card picture" % [z.id, st])
	for h in ["house_strawberry", "house_gingerbread", "house_icecream"]:
		var t: Texture2D = load("res://assets/yard/%s.png" % h)
		check(t != null and t.get_size() == Vector2(yard.house.size[0], yard.house.size[1]), "%s at original size" % h)
	# The approved art is imported lossless, without mipmaps or alpha-border fixing.
	for f in DirAccess.get_files_at("res://assets/yard"):
		if f.ends_with(".import"):
			var cfg := ConfigFile.new()
			cfg.load("res://assets/yard/" + f)
			check(int(cfg.get_value("params", "compress/mode", -1)) == 0 and not cfg.get_value("params", "mipmaps/generate", true) \
				and not cfg.get_value("params", "process/fix_alpha_border", true), "%s imported as approved" % f)

func _prices() -> void:
	Prices.test = {}
	# Each look sold on its own (producer 2026-12-02), finer ones dearer but at
	# most 30% apart: 720 / 820 / 930, 10290 for all twelve.
	var total := 0
	var lo := 1 << 30
	var hi := 0
	for z in ["tea", "garden", "falls", "play"]:
		for st in ["A", "B", "C"]:
			var v := Prices.of("yard_%s_%s" % [z, st])
			check(v > 0, "%s %s has a price" % [z, st])
			total += v
			lo = mini(lo, v)
			hi = maxi(hi, v)
	check(total == 10290 and hi <= lo * 1.3, "twelve looks 10290, dearest at most 30%% above the cheapest (%d..%d)" % [lo, hi])
	check(Prices.of("yard_moon") == Prices.NOT_FOR_SALE, "an unknown id is not for sale (not 0)")
	check(Prices.item({"id": "wall_stripe", "price": 200}) == 200, "a priced item keeps its own price")

func _buying(economy: Dictionary) -> void:
	var p := Profile.new(economy, "user://yard_test_profile.json")
	p.load_or_create(0)
	p.data.coins = 1000
	check(p.yard_style("tea") == "empty" and not p.yard_owns("tea", "A"), "a new garden is bare")
	check(not p.yard_set("tea", "A"), "a look must be bought first")
	check(p.yard_set("tea", "empty") and p.yard_owns("tea", "empty"), "bare ground is always free")
	check(not p.yard_buy("tea", "A", Prices.NOT_FOR_SALE) and p.data.coins == 1000, "unpriced look: no sale, no charge")
	check(not p.yard_buy("tea", "A", 1200) and p.data.coins == 1000 and not p.yard_owns("tea", "A"), "too few coins: nothing paid")
	check(p.yard_buy("tea", "A", 300) and p.data.coins == 700 and p.yard_owns("tea", "A"), "look bought once")
	check(p.yard_buy("tea", "A", 300) and p.data.coins == 700, "buying it again costs nothing")
	check(not p.yard_owns("tea", "B") and not p.yard_set("tea", "B"), "the area's other looks are bought on their own")
	for st in ["A", "empty", "A"]:
		check(p.yard_set("tea", st) and p.yard_style("tea") == st and p.data.coins == 700, "tea switches to %s free" % st)
	check(p.yard_buy("tea", "B", 400) and p.yard_set("tea", "B") and p.data.coins == 300, "a second look costs its own price")
	check(p.yard_style("garden") == "empty" and p.yard_style("play") == "empty", "other areas unchanged")
	check(not p.yard_set("moon", "A") and not p.yard_set("tea", "D"), "unknown area or look refused")
	# A piece with no price anywhere is never sold (and never free).
	p.data.coins = 700
	var mint := {"id": "curtain_unpriced_test", "name": "x"}
	check(not p.house_place("living", "curtain", mint) and p.data.coins == 700 and not p.house_owns("curtain_unpriced_test"), "unpriced piece not sold")
	Prices.test = {"curtain_unpriced_test": 500}
	check(p.house_place("living", "curtain", mint) and p.data.coins == 200, "piece sold at its test price")
	Prices.test = {}
	# Saved and read back.
	check(p.save(), "saved")
	var q := Profile.new(economy, "user://yard_test_profile.json")
	q.load_or_create(0)
	check(q.yard_style("tea") == "B" and q.yard_owns("tea", "A") and q.yard_owns("tea", "B") and not q.yard_owns("tea", "C") and q.data.coins == 200, "garden read back")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://yard_test_profile.json"))

func _old_saves(economy: Dictionary) -> void:
	var p := Profile.new(economy, "user://yard_old_profile.json")
	p.load_or_create(0)
	p.data.house.erase("yard")
	p.data.house.owned.append("house_gingerbread")
	p.call("_normalize")
	check(not p.data.house.has("yard") and p.yard_style("falls") == "empty", "an old save has a bare garden")
	check(p.house_owns("house_gingerbread"), "old house style kept")
	# Broken garden data is cleaned, never trusted.
	p.data.house.yard = {"owned": ["tea_C", "moon_A", "tea_C", "tea", "play_D"], "style": {"tea": "C", "play": "A", "garden": "Z"}}
	p.call("_normalize")
	check(p.data.house.yard.owned == ["tea_C"], "owned looks cleaned")
	check(p.yard_style("tea") == "C" and p.yard_style("play") == "empty" and p.yard_style("garden") == "empty", "a look not owned is dropped")

func _house_outside(yard: Dictionary) -> void:
	var by: Dictionary = yard.house.by_wallpaper
	check(by.default == "house_strawberry" and by.wall_stripe == "house_strawberry", "no wall / strawberry wall: strawberry house")
	check(by.wall_heart == "house_gingerbread" and by.wall_star == "house_icecream", "vanilla: gingerbread, peach: ice cream")
