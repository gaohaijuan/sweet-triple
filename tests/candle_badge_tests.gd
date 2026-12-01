extends SceneTree
## Candle step badges (1.1.9): the count is drawn bigger than before and, on
## the board, from a layer above every tile, so a tile lying over a candle
## never hides it; tiles in flight and popups still draw over the badges.

const TileView = preload("res://scripts/game/tile_view.gd")

var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok: failures.append(what)

func _run() -> void:
	check(TileView.STEP_BADGE_RADIUS >= 0.25, "step badge radius is at least 0.25 of the face (was 0.205)")
	var tile = TileView.new(0, 0, 120.0)
	tile.fuse = 12
	check(tile.shows_step_badge(), "a candle tile shows its step badge")
	tile.face_down = true
	check(not tile.shows_step_badge(), "a face-down tile hides its step badge")
	tile.free()
	var levels: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels.json")).levels
	var candle_level := -1
	for i in levels.size():
		if JSON.stringify(levels[i]).contains("\"fuse\""):
			candle_level = i
			break
	check(candle_level >= 0, "some level has candles")
	var game = load("res://scenes/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	if candle_level >= 0:
		game.start_level(candle_level)
		await process_frame
	var board: Control = game.board_layer
	var badges: Control = game.badge_layer
	var fly: Control = game.fly_layer
	check(badges != null, "the game view has a badge layer")
	if badges:
		check(badges.get_parent() == board.get_parent(), "badge layer sits beside the board layer")
		check(badges.get_index() > board.get_index(), "badges draw above every board tile")
		check(badges.get_index() < fly.get_index(), "tiles in flight draw above the badges")
	var candles := 0
	for v in board.get_children():
		if v is TileView and v.follow == null:
			check(v.badge_outside, "board tile %d leaves its badge to the badge layer" % v.tile_id)
			if v.fuse >= 0:
				candles += 1
	if candle_level >= 0:
		check(candles > 0, "the candle level's board has candles")
	for line in failures:
		printerr("FAIL: ", line)
	print("candle badge: %d checks, %d failures" % [checks, failures.size()])
	quit(1 if failures.size() > 0 else 0)
