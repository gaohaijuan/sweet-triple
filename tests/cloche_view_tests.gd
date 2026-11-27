extends SceneTree
## Glass domes stay on their own tile: the dome, its badge and the dessert
## under it all fit inside the tile face, so neighbouring and back-row tiles
## stay fully visible; the base's back half is drawn before the dessert.

const TileView = preload("res://scripts/game/tile_view.gd")
const Art = preload("res://scripts/game/art.gd")

var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok: failures.append(what)

func _run() -> void:
	# The tile geometry the board uses (GameView reads it the same way).
	var layout = JSON.parse_string(FileAccess.get_file_as_string("res://data/layout.json"))
	if layout is Dictionary and layout.has("tile_face_box"):
		var fb: Array = layout.tile_face_box
		var vb: Array = layout.tile_visible_box
		TileView.face_box = Rect2(fb[0], fb[1], fb[2], fb[3])
		TileView.visible_box = Rect2(vb[0], vb[1], vb[2], vb[3])
		TileView.face_fill = layout.get("tile_face_fill", 0.97)
	for name in ["cloche_back", "cloche_front", "cloche_glass"]:
		var t := Art.ui(name)
		check(t != null and t.get_size() == Vector2(512, 588), "%s art is the 512x588 dome canvas" % name)
	for s in [72.0, 120.0, 168.0]:
		var tile = TileView.new(0, 0, s)
		var face: Rect2 = tile._face_rect()
		var box: Rect2 = tile._cloche_box()
		check(face.grow(0.5).encloses(box), "%d px tile: the dome stays inside the face" % s)
		var knob_top := box.position.y + 2.0 * box.size.y / TileView.CLOCHE_BOX.size.y
		var r := face.size.x * 0.11
		var badge_top := knob_top - r * 0.8 - r * 1.255
		check(badge_top >= face.position.y - 1.0, "%d px tile: the badge stays inside the face" % s)
		check(box.grow(0.5).encloses(tile._cloche_inner()), "%d px tile: the dessert sits inside the dome" % s)
		tile.free()
	var report := {"checks": checks, "failures": failures.size(), "errors": failures}
	print(JSON.stringify(report))
	quit(0 if failures.is_empty() else 1)
