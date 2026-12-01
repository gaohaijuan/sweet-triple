extends SceneTree
## Putting a candy-house piece away (the fourth tool under a picked piece):
## the slot empties with no "+" over it, the piece stays owned and comes back
## free in its colour, and furnishing progress and gifts stay. A house style
## cannot be put away. Actual App and house page on a save in --qa-root.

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

func _button(node: Node, word: String) -> BaseButton:
	if node.is_queued_for_deletion(): return null
	if node is BaseButton:
		for child in node.get_children():
			if child is Label and child.text.begins_with(word): return node
	for child in node.get_children():
		var result := _button(child, word)
		if result != null: return result
	return null

## The tap area of the drawer card showing `name` (added after its state pill).
func _card(panel: Node, name: String) -> BaseButton:
	for label in panel.find_children("*", "Label", true, false):
		if label.text == name:
			var tap: BaseButton = null
			for sibling in label.get_parent().get_children():
				if sibling is BaseButton: tap = sibling
			return tap
	return null

func _markers(page) -> int:
	return page.markers.get_children().filter(func(m): return m is TextureButton and not m.is_queued_for_deletion()).size()

func _has_gift(page, id: String) -> bool:
	return page.gift_nodes.any(func(n): return is_instance_valid(n) and not n.is_queued_for_deletion() and n.texture.resource_path.ends_with(id + ".png"))

func _run() -> void:
	var app = load("res://scenes/app.tscn").instantiate()
	var path := qa_root.path_join("house-profile.json")
	app.debug_args = {"profile": path, "page": "home"}
	root.add_child(app)
	await process_frame
	app.popups.close_all()
	var st: Dictionary = app.profile.data.settings
	st.lang = "zh"
	st.lang_chosen = true
	st.music = false
	st.sfx = false
	app.profile.data.privacy_accepted = true
	Lang.use("zh")
	app.apply_settings()
	var p: Profile = app.profile
	var house: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/house.json"))
	var room: Dictionary = house.rooms[0]
	var sofa_id := ""
	p.data.coins = 100000
	for s in room.slots:
		if s.id != "house":
			p.house_place(room.id, s.id, s.items[0])
		if s.id == "sofa":
			sofa_id = String(s.items[0].id)
	p.house_set_color(room.id, "sofa", 2)
	app.save()
	var coins: int = p.data.coins
	app.goto("house")
	await _frames()
	var page = app.page
	check(app.page_name == "house", "the house page is open")
	var progress: Vector2i = p.house_progress(room)
	var markers := _markers(page)
	check(progress == Vector2i(9, 10) and _has_gift(page, "gift_teddy"), "nine pieces placed, the teddy sits on the sofa")

	# A colour saved by an older version is not drawn any more: the sofa shows as painted.
	var sofa_art: Array = page.drawn.get("sofa", []).filter(func(n): return n is TextureRect)
	check(not sofa_art.is_empty() and not bool((sofa_art[0].material as ShaderMaterial).get_shader_parameter("enabled")), "an old saved colour is ignored (fixed colours only)")

	# A picked piece has three tools (no recolouring); the name plate keeps clear of them.
	page._select("sofa")
	var stow: BaseButton = page.tools.find_child("tool_stow", true, false)
	var swap_tool: BaseButton = page.tools.find_child("tool_swap", true, false)
	check(stow != null and swap_tool != null and page.tools.find_child("tool_back", true, false) != null and page.tools.find_child("tool_color", true, false) == null, "swap, put away and back; no colour")
	check(swap_tool != null and page.tag.position.x + page.tag.size.x <= swap_tool.position.x - 8, "the name plate ends before the first tool")
	if stow: stow.pressed.emit()
	await _frames()
	check(p.house_slot(room.id, "sofa").is_empty() and p.house_stowed(room.id, "sofa") and p.house_owns(sofa_id), "the sofa is put away and still owned")
	check(p.data.coins == coins and p.house_progress(room) == progress, "putting away costs nothing and keeps progress")
	check(page.drawn.get("sofa", []).is_empty() and page.hit.get("sofa", []).is_empty() and page.selected == "", "nothing of it is drawn or tappable, nothing stays picked")
	check(_markers(page) == markers, "no \"+\" appears over the emptied spot")
	check(not _has_gift(page, "gift_teddy") and _has_gift(page, "gift_plant"), "the teddy waits for a sofa; the other gifts stay")
	var disk: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(disk.house.stowed.living.has("sofa") and not disk.house.placed.living.has("sofa"), "the save remembers it")

	# A sofa only tried on over the emptied spot, then the drawer closed: the
	# teddy goes with it (0.9.0 left it standing on the floor).
	page._show_preview("sofa", sofa_id, -1)
	await _frames()
	check(not page.drawn.get("sofa", []).is_empty() and _has_gift(page, "gift_teddy"), "a sofa tried on carries the teddy")
	page._close_panel()
	await _frames()
	check(page.drawn.get("sofa", []).is_empty() and not _has_gift(page, "gift_teddy") and _has_gift(page, "gift_plant"), "closing the drawer takes the teddy away with the sofa")

	# Its card shows "+"; the drawer has it owned; using it is free, in its colour.
	var drawer := false
	for card in page.bar.get_children():
		var hit_area: BaseButton = null
		for c in card.get_children():
			if c is BaseButton: hit_area = c
			if c is Label and c.text == "沙发": drawer = true
		if drawer and hit_area:
			hit_area.pressed.emit()
			break
	await _frames()
	check(drawer and page.panel != null, "tapping the sofa card opens its drawer")
	var item_card := _card(page.panel, String(room.slots[3].items[0].name)) if page.panel else null
	if item_card: item_card.pressed.emit()
	await _frames(1)
	check(page.preview.get("item", "") == sofa_id and int(page.preview.get("color", -1)) == -1, "the owned sofa previews as painted (fixed colours only)")
	var use := _button(page.panel, "使用") if page.panel else null
	check(use != null and use.visible, "and offers Use")
	if use: use.pressed.emit()
	await _frames()
	check(p.house_slot(room.id, "sofa").get("item", "") == sofa_id and int(p.house_slot(room.id, "sofa").color) == 2 and not p.house_stowed(room.id, "sofa"), "it is back, colour kept")
	check(p.data.coins == coins and p.house_progress(room) == progress, "for free, progress unchanged")
	check(not page.drawn.get("sofa", []).is_empty() and _has_gift(page, "gift_teddy"), "drawn again, with the teddy on it")
	check(not (is_instance_valid(page.said) and page.said.text.contains("装修度")), "no new-furnishing gift message for a piece put back")

	# Wallpaper too: the bare wall shows.
	page._select("wallpaper")
	stow = page.tools.find_child("tool_stow", true, false)
	if stow: stow.pressed.emit()
	await _frames()
	check(p.house_slot(room.id, "wallpaper").is_empty() and page.drawn.get("wallpaper", []).is_empty(), "the wallpaper can be put away")

	# A house always wears a style: no put away there.
	p.house_place(room.id, "house", room.slots[9].items[0])
	page._draw_slot("house")
	page._select("house")
	check(page.tools.find_child("tool_stow", true, false) == null and page.tools.find_child("tool_swap", true, false) != null, "a house style can be swapped, not put away")
	page._select("")

	# Every piece put away: the free decorations still stand, the ones that
	# sit on a piece wait for it.
	for s in room.slots:
		if String(s.kind) != "shell" and not p.house_slot(room.id, s.id).is_empty():
			p.house_stow(room.id, s.id)
	app.save()
	app.goto("home")
	await _frames()
	app.goto("house")
	await _frames()
	page = app.page
	check(_has_gift(page, "gift_clock") and _has_gift(page, "gift_plant") and _has_gift(page, "gift_bunting"), "a room with everything put away keeps its free decorations")
	check(not _has_gift(page, "gift_teddy") and not _has_gift(page, "gift_bouquet"), "and no teddy or flowers without their sofa and table")

	# Profile rules.
	check(not p.house_stow(room.id, "wallpaper"), "an empty slot has nothing to put away")
	p.house_stow(room.id, "rug")
	check(p.house_place(room.id, "rug", room.slots[7].items[1]) and not p.house_stowed(room.id, "rug") and p.house_slot(room.id, "rug").item == room.slots[7].items[1].id, "another piece can fill a slot whose piece was put away")
	var old_path := qa_root.path_join("old-profile.json")
	var old := FileAccess.open(old_path, FileAccess.WRITE)
	old.store_string(JSON.stringify({"coins": 5, "house": {"placed": {"living": {"sofa": {"item": sofa_id, "color": 1}}}, "owned": [sofa_id], "rewarded": []}}))
	old.close()
	var q := Profile.new(app.economy, old_path)
	q.load_or_create(1_800_000_000)
	check(not q.data.house.has("stowed") and q.house_progress(room).x == 1, "an older save loads as it was")
	check(q.house_stow("living", "sofa") and q.house_progress(room).x == 1 and q.house_place("living", "sofa", room.slots[3].items[0]) and int(q.house_slot("living", "sofa").color) == 1 and q.data.coins == 5, "and can put a piece away and back")

	app.queue_free()
	await _frames()
	print(JSON.stringify({"checks": checks, "failures": failures.size(), "errors": failures}))
	quit(0 if failures.is_empty() else 1)
