extends SceneTree
## The garden outside the candy house (1.2.1): whole areas bought once,
## looks switched free, bare ground always free, unpriced areas and the mint
## curtain never sold (and never free), old saves read as a bare garden, the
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
	# Set 2026-12-02 (producer: "你来定"): one price buys an area's three looks.
	var want := {"yard_tea": 1200, "yard_garden": 1500, "yard_falls": 1800, "yard_play": 2400}
	for id in want:
		check(Prices.of(id) == want[id], "%s costs %d" % [id, want[id]])
	check(Prices.of("yard_moon") == Prices.NOT_FOR_SALE, "an unknown id is not for sale (not 0)")
	check(Prices.item({"id": "wall_stripe", "price": 200}) == 200, "a priced item keeps its own price")

func _buying(economy: Dictionary) -> void:
	var p := Profile.new(economy, "user://yard_test_profile.json")
	p.load_or_create(0)
	p.data.coins = 1000
	check(p.yard_style("tea") == "empty" and not p.yard_owns("tea"), "a new garden is bare")
	check(not p.yard_set("tea", "A"), "a look needs the area first")
	check(p.yard_set("tea", "empty"), "bare ground is always free")
	check(not p.yard_buy("tea", Prices.NOT_FOR_SALE) and p.data.coins == 1000, "unpriced area: no sale, no charge")
	check(not p.yard_buy("tea", 1200) and p.data.coins == 1000 and not p.yard_owns("tea"), "too few coins: nothing paid")
	check(p.yard_buy("tea", 300) and p.data.coins == 700 and p.yard_owns("tea"), "area bought once")
	check(p.yard_buy("tea", 300) and p.data.coins == 700, "buying again costs nothing")
	for st in ["A", "B", "C", "empty", "B"]:
		check(p.yard_set("tea", st) and p.yard_style("tea") == st and p.data.coins == 700, "tea switches to %s free" % st)
	check(p.yard_style("garden") == "empty" and p.yard_style("play") == "empty", "other areas unchanged")
	check(not p.yard_set("moon", "A") and not p.yard_set("tea", "D"), "unknown area or look refused")
	# A piece with no price anywhere is never sold (and never free).
	var mint := {"id": "curtain_unpriced_test", "name": "x"}
	check(not p.house_place("living", "curtain", mint) and p.data.coins == 700 and not p.house_owns("curtain_unpriced_test"), "unpriced piece not sold")
	Prices.test = {"curtain_unpriced_test": 500}
	check(p.house_place("living", "curtain", mint) and p.data.coins == 200, "piece sold at its test price")
	Prices.test = {}
	# Saved and read back.
	check(p.save(), "saved")
	var q := Profile.new(economy, "user://yard_test_profile.json")
	q.load_or_create(0)
	check(q.yard_owns("tea") and q.yard_style("tea") == "B" and q.data.coins == 200, "garden read back")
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
	p.data.house.yard = {"owned": ["tea", "moon", "tea"], "style": {"tea": "C", "play": "A", "garden": "Z"}}
	p.call("_normalize")
	check(p.data.house.yard.owned == ["tea"], "owned areas cleaned")
	check(p.yard_style("tea") == "C" and p.yard_style("play") == "empty" and p.yard_style("garden") == "empty", "a look without the area dropped")

func _house_outside(yard: Dictionary) -> void:
	var by: Dictionary = yard.house.by_wallpaper
	check(by.default == "house_strawberry" and by.wall_stripe == "house_strawberry", "no wall / strawberry wall: strawberry house")
	check(by.wall_heart == "house_gingerbread" and by.wall_star == "house_icecream", "vanilla: gingerbread, peach: ice cream")
