extends SceneTree
## A second candy house (1.2.3): it opens with the win on level 100 (next
## level 101), whether or not the first house is finished. It is announced
## once on the home page with an unlock gift, the house page opens on it with
## a slide-in, and arrows / dots switch between the houses with everything
## bought kept. Old saves (no "seen" / "current") load as before.
## Profile rules on fake room data, then the actual App and pages on a save in
## --qa-root with a stand-in second room (house 1's art, its own id).

const Profile = preload("res://scripts/meta/profile.gd")
const Lang = preload("res://scripts/core/lang.gd")

var checks := 0
var failures: Array[String] = []
var qa_root := ""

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

func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout
	await _frames()

func _rooms() -> Array:
	var house: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/house.json"))
	var second: Dictionary = house.rooms[0].duplicate(true)
	second.id = "seaside_test"
	second.name = "海边汽水小屋"
	second.unlock_level = 101
	second.unlock_gift = {"coins": 500, "boosters": {"undo": 1, "shuffle": 1}}
	for s in second.slots:
		for it in s.items:
			it.id = "t2_" + String(it.id)
	return [house.rooms[0], second]

func _profile_rules(rooms: Array) -> void:
	var economy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	var path := qa_root.path_join("rooms-rules.json")
	var p := Profile.new(economy, path)
	p.load_or_create(1_800_000_000)
	check(p.data.house.seen == [] and p.data.house.current == "", "a fresh save has no seen rooms and no current room")
	check(p.house_rooms_open(rooms).size() == 1 and p.house_new_room(rooms).is_empty(), "a new player: only the first house, nothing to announce")
	check(String(p.house_current(rooms).id) == String(rooms[0].id), "the house page opens on the first house")
	p.data.unlocked = 100
	check(p.house_rooms_open(rooms).size() == 1 and p.house_new_room(rooms).is_empty(), "playing level 100: the second house is still shut")
	p.data.unlocked = 101
	var first_progress: Vector2i = p.house_progress(rooms[0])
	check(first_progress.x == 0, "the first house is not furnished at all")
	check(p.house_rooms_open(rooms).size() == 2, "level 100 won: the second house opens without finishing the first")
	check(String(p.house_new_room(rooms).get("id", "")) == "seaside_test", "and it is to be announced")
	var coins: int = p.data.coins
	var undo: int = p.booster_count("undo")
	var gift := p.open_house_room(rooms[1])
	check(int(gift.get("coins", 0)) == 500 and p.data.coins == coins + 500 and p.booster_count("undo") == undo + 1, "announcing it pays the unlock gift")
	check(p.data.house.current == "seaside_test" and String(p.house_current(rooms).id) == "seaside_test", "and the house page now opens on it")
	check(p.open_house_room(rooms[1]).is_empty() and p.data.coins == coins + 500, "the gift is paid only once")
	check(p.house_new_room(rooms).is_empty(), "nothing more to announce")
	p.data.coins = 100000
	p.house_place(rooms[1].id, "sofa", rooms[1].slots[3].items[0])
	p.house_place(rooms[0].id, "sofa", rooms[0].slots[3].items[1])
	check(p.house_slot("seaside_test", "sofa").get("item", "") == "t2_" + String(rooms[0].slots[3].items[0].id), "each house keeps its own pieces (second)")
	check(p.house_slot(rooms[0].id, "sofa").get("item", "") == String(rooms[0].slots[3].items[1].id), "each house keeps its own pieces (first)")
	p.save()
	var again := Profile.new(economy, path)
	again.load_or_create(1_800_000_100)
	check(again.data.house.seen == ["seaside_test"] and again.data.house.current == "seaside_test", "seen and current survive a restart")
	check(again.open_house_room(rooms[1]).is_empty(), "no second gift after a restart")
	# A save from 1.1.x (no "seen" / "current") loads, and a player already
	# past level 100 gets the announcement once.
	var old := again.data.duplicate(true)
	old.house.erase("seen")
	old.house.erase("current")
	old.unlocked = 104
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(old))
	f.close()
	var legacy := Profile.new(economy, path)
	legacy.load_or_create(1_800_000_200)
	check(legacy.data.house.seen == [] and legacy.data.house.current == "", "an old save loads with empty seen / current")
	check(legacy.house_slot("seaside_test", "sofa").get("item", "") != "", "and keeps what it had placed")
	check(String(legacy.house_new_room(rooms).get("id", "")) == "seaside_test", "an old player past level 100 is told once")
	# A current room that is shut (e.g. a save copied back) falls back.
	legacy.data.unlocked = 50
	legacy.data.house.current = "seaside_test"
	check(String(legacy.house_current(rooms).id) == String(rooms[0].id), "a shut current room falls back to the first house")

## The real second house in data/house.json: every piece has its art, every
## name is translated, prices sit in the planned bands.
## The second house is Candy Beach (open air, 1.2.4): ten spots, three pieces
## each, a free default ground, every picture and name in place.
func _seaside_data() -> Dictionary:
	var house: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/house.json"))
	var sea: Dictionary = {}
	for r in house.rooms:
		if r.id == "beach": sea = r
	check(not sea.is_empty() and int(sea.get("unlock_level", 0)) == 31, "Candy Beach is in the data and opens with the win on level 30 (producer 2026-12-06)")
	# Ownership is kept by item id, so no two houses may share one.
	var seen_ids := {}
	var dup: Array = []
	for r in house.rooms:
		for s in r.slots:
			for it in s.items:
				if seen_ids.has(it.id): dup.append(it.id)
				seen_ids[it.id] = true
	check(dup.is_empty(), "item ids are unique across houses %s" % [dup])
	if sea.is_empty(): return sea
	check(sea.slots.size() == 9, "Candy Beach has nine spots, its ground fixed (%d)" % sea.slots.size())
	var dir := "res://assets/house/" + String(sea.art)
	var missing: Array = []
	if not ResourceLoader.exists(dir + String(sea.default_shell) + "_base.png"): missing.append(String(sea.default_shell) + "_base")
	var total := 0
	var prices: Array = []
	var names: Array = [String(sea.name)]
	for s in sea.slots:
		check(s.items.size() == 1, "%s has one piece, the approved set (2026-12-02)" % s.id)
		check(s.kind != "shell", "%s: no ground to choose" % s.id)
		names.append(String(s.name))
		if s.has("default"):
			var d: Array = s.items.filter(func(it): return it.id == s.default)
			check(d.size() == 1 and int(d[0].price) == 0, "%s: its default is one of its pieces and free" % s.id)
		if s.kind == "item":
			check(sea.layout.slots.has(s.id) and sea.layout.markers.has(s.id), "%s has a place and a marker" % s.id)
		for it in s.items:
			total += int(it.price)
			prices.append(int(it.price))
			names.append(String(it.name))
			var arts: Array = [String(it.id)]
			if s.kind == "shell": arts = [it.id + "_base", String(it.id)]
			for a in arts:
				if not ResourceLoader.exists(dir + a + ".png"): missing.append(a)
	check(missing.is_empty(), "every Candy Beach picture exists %s" % [missing])
	# The ground is drawn tall (studio baseline 60): bleed rows above and below
	# the 1024 x 1536 design, enough for a 9:22.5 screen (1080 x 2700).
	var ex: Dictionary = sea.layout.get("exact", {})
	var pad: Array = ex.get("pad", [0, 0])
	var gt: Texture2D = load(dir + String(ex.ground.art) + ".png")
	check(gt != null and gt.get_size() == Vector2(1024, 1536 + int(pad[0]) + int(pad[1])), "the tall ground covers the design and its bleed (%s, pad %s)" % [gt.get_size() if gt else Vector2.ZERO, pad])
	var k := float(ex.scale)
	check(150.0 - float(pad[0]) * k <= 150.0 - 390.0 and 150.0 + (1536.0 + float(pad[1])) * k >= 1770.0 + 390.0, "the bleed reaches a 1080 x 2700 screen")
	check(total == 7510, "Candy Beach costs 7,510 in all (%d)" % total)
	check(not prices.is_empty() and prices.max() <= prices.min() * 1.3, "the dearest beach piece is at most 30%% above the cheapest %s" % [prices])
	var untranslated: Array = []
	var langs := DirAccess.get_files_at("res://data/i18n")
	for f in langs:
		if not f.ends_with(".json"): continue
		var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/" + f))
		for n in names:
			if String(table.get(n, "")) == "": untranslated.append("%s:%s" % [f, n])
	check(untranslated.is_empty(), "every Candy Beach name is translated %s" % [untranslated.slice(0, 5)])
	_default_rules(sea)
	return sea

## The beach's ground is fixed (one set since 2026-12-02): nothing counts
## until a piece is bought, and nine pieces finish it.
func _default_rules(sea: Dictionary) -> void:
	var economy: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/economy.json"))
	var p := Profile.new(economy, qa_root.path_join("default-profile.json"))
	p.load_or_create(1_800_000_000)
	p.data.coins = 100000
	check(p.house_progress(sea) == Vector2i(0, 9), "a new beach counts 0 of 9")
	for s in sea.slots:
		p.house_place("beach", s.id, s.items[0])
	check(p.house_progress(sea) == Vector2i(9, 9) and p.house_reward_ready(sea), "the nine pieces finish it")
	check(p.data.coins == 100000 - 7510, "and cost 7,510")

func _run() -> void:
	var rooms := _rooms()
	_profile_rules(rooms)
	var sea := _seaside_data()

	var app = load("res://scenes/app.tscn").instantiate()
	var path := qa_root.path_join("rooms-profile.json")
	app.debug_args = {"profile": path, "page": "home"}
	root.add_child(app)
	await process_frame
	app.popups.close_all()
	var data: Dictionary = app.house_data().duplicate(true)
	data.rooms = rooms
	app._house = data
	var st: Dictionary = app.profile.data.settings
	st.lang = "zh"
	st.lang_chosen = true
	st.music = false
	st.sfx = false
	app.profile.data.privacy_accepted = true
	app.profile.data.age_band = "adult"
	Lang.use("zh")
	app.apply_settings()
	var p: Profile = app.profile

	# One house open: no switcher.
	p.data.unlocked = 30
	app.goto("house")
	await _frames()
	check(app.page_name == "house" and String(app.page.room.id) == String(rooms[0].id), "the house page shows the first house")
	check(app.page.find_child("RoomNext", true, false) == null, "with one house there are no arrows")

	# Level 100 won: back home, the new house is announced.
	p.data.unlocked = 101
	app.save()
	app.goto("home")
	await _wait(1.0)
	var popup = app.popups.open.back() if not app.popups.open.is_empty() else null
	var go: BaseButton = null
	if popup:
		for b in popup.find_children("*", "BaseButton", true, false):
			for c in b.get_children():
				if c is Label and c.text == "去看看": go = b
	check(go != null, "home announces the new house with a Go button")
	var coins: int = p.data.coins
	if go: go.pressed.emit()
	await _frames()
	check(app.page_name == "house" and String(app.page.room.id) == "seaside_test", "Go opens the house page on the new house")
	check(p.data.coins == coins + 500 and p.data.house.seen.has("seaside_test"), "the unlock gift is paid as it opens")
	check(app.page.scene.modulate.a < 1.0, "the new house fades in")
	await _wait(1.6)
	check(not app.popups.open.is_empty(), "then the gift is shown")
	app.popups.close_all()
	var disk: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(disk.house.current == "seaside_test" and disk.house.seen.has("seaside_test"), "the save remembers it")

	# Rooms indoors carry no arrows (§11: only the garden and Candy Beach do);
	# each house keeps its own pieces.
	p.data.coins = 100000
	p.house_place("seaside_test", "sofa", rooms[1].slots[3].items[0])
	app.goto("house")
	await _frames()
	check(app.page.find_child("RoomNext", true, false) == null and app.page.find_child("RoomPrev", true, false) == null, "an indoor room has no scene arrows")
	check(String(app.page.room.id) == "seaside_test" and not app.page.drawn.get("sofa", []).is_empty(), "it reopens on the last house, its sofa drawn")
	app.goto("house", {"room": String(rooms[0].id)})
	await _frames()
	check(String(app.page.room.id) == String(rooms[0].id) and app.page.drawn.get("sofa", []).is_empty(), "the first house has no sofa")
	check(p.data.house.current == String(rooms[0].id), "and that becomes the current house")

	# No second announcement.
	app.goto("home")
	await _wait(1.0)
	check(app.popups.open.is_empty(), "the new house is announced only once")

	# Candy Beach: empty it shows the approved ground and a "+" on every spot;
	# with its one piece in every spot each is drawn, on the same ground.
	if not sea.is_empty():
		app._house = JSON.parse_string(FileAccess.get_file_as_string("res://data/house.json"))
		# #30: straight from the garden's arrow, before the home popup, the
		# first visit still pays the unlock gift once and counts as announced.
		app.popups.close_all()
		p.data.house.seen = ["seaside_test"]
		var before_gift: int = p.data.coins
		app.goto("yard")
		await _frames()
		var arrow: BaseButton = app.page.find_child("RoomNext", true, false)
		if arrow: arrow.pressed.emit()
		await _frames()
		var paid := int(sea.get("unlock_gift", {}).get("coins", 0))
		check(app.page_name == "house" and String(app.page.room.id) == "beach" and p.data.house.seen.has("beach") and p.data.coins == before_gift + paid, "the garden arrow's first visit pays the beach gift (%d coins)" % paid)
		app.popups.close_all()
		app.goto("yard")
		await _frames()
		var again: BaseButton = app.page.find_child("RoomNext", true, false)
		if again: again.pressed.emit()
		await _frames()
		check(p.data.coins == before_gift + paid, "a second visit pays nothing more")
		app.popups.close_all()
		app.goto("home")
		await _wait(1.0)
		check(app.popups.open.is_empty(), "and home no longer announces the beach")
		p.data.house.seen = ["seaside_test", "beach"]
		p.data.coins = 100000
		app.goto("house", {"room": "beach"})
		await _frames()
		check(String(app.page.room.id) == "beach", "Candy Beach opens")
		# §11: "<" back to the garden, two dots; the garden gets ">" to the beach.
		check(app.page.find_child("RoomPrev", true, false) != null and app.page.find_child("RoomNext", true, false) == null, "the beach has one arrow, on the left")
		check(app.page.find_child("RoomDot0", true, false) != null and app.page.find_child("RoomDot1", true, false) != null and app.page.find_child("RoomDot2", true, false) == null, "two dots on the beach")
		var back_arrow: BaseButton = app.page.find_child("RoomPrev", true, false)
		if back_arrow: back_arrow.pressed.emit()
		await _frames()
		check(app.page_name == "yard" and p.data.house.current == String(rooms[0].id), "the arrow goes to the garden")
		var to_beach: BaseButton = app.page.find_child("RoomNext", true, false)
		check(to_beach != null and app.page.find_child("RoomPrev", true, false) == null, "the garden has one arrow, on the right")
		if to_beach: to_beach.pressed.emit()
		await _frames()
		check(app.page_name == "house" and String(app.page.room.id) == "beach" and p.data.house.current == "beach", "and it goes back to the beach")
		app.goto("home")
		await _frames()
		app.page._open_house()
		await _frames()
		check(app.page_name == "house" and String(app.page.room.id) == "beach", "home's Candy House opens the last place, the beach")
		# The default sand is the approved ground layer (layout.exact, 2026-12-02).
		var ground_art := String(sea.layout.get("exact", {}).get("ground", {}).get("art", String(sea.default_shell) + "_base"))
		check(app.page.shell_base != null and app.page.shell_base.texture.resource_path.ends_with(ground_art + ".png"), "an empty beach shows the default sand")
		check(app.page.markers.get_children().filter(func(c): return c is TextureButton).size() == sea.slots.size(), "a + on every spot")
		for s in sea.slots:
			p.house_place("beach", s.id, s.items[0])
		app.goto("house", {"room": "beach"})
		await _frames()
		var undrawn: Array = []
		for s in sea.slots:
			if s.kind != "shell" and app.page.drawn.get(s.id, []).is_empty(): undrawn.append(s.id)
		check(undrawn.is_empty(), "every beach piece is drawn %s" % [undrawn])
		check(app.page.shell_base.texture.resource_path.ends_with(ground_art + ".png"), "the approved ground stays down")
		# Finished (it opened with every spot filled, so the reward plays at once):
		# the empty beach - its sand, not a blank - wipes away before the reward.
		var wipe: Array = app.page.get_children().filter(func(c): return c is Control and c.clip_contents)
		check(wipe.size() == 1 and wipe[0].get_child(0) is TextureRect and (wipe[0].get_child(0) as TextureRect).texture == app.page.shell_base.texture, "the finished beach wipes away its own sand")
		await _wait(2.5)
		app.popups.close_all()
		app.goto("house", {"room": "beach"})
		await _frames()
		app.page._select("parasol")
		check(app.page.tools.find_child("tool_color", true, false) == null and app.page.tools.find_child("tool_swap", true, false) != null, "beach pieces swap and stow, no recolouring")
		app.page._select("")

	app.queue_free()
	await _frames()
	for line in failures:
		printerr("FAIL: ", line)
	print("house rooms: %d checks, %d failures" % [checks, failures.size()])
	quit(1 if failures.size() > 0 else 0)
