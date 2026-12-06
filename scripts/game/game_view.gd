extends Control
## Game page: builds the HUD, board, tray and boosters, turns taps into rule
## calls on GameState and animates the result. Rules never live here.

const GameState = preload("res://scripts/core/game_state.gd")
const BoardRules = preload("res://scripts/core/board_rules.gd")
const TileView = preload("res://scripts/game/tile_view.gd")
const Kit = preload("res://scripts/ui/kit.gd")
const Lang = preload("res://scripts/core/lang.gd")
const Art = preload("res://scripts/game/art.gd")
const PulseRing = preload("res://scripts/game/pulse_ring.gd")
const IntroDemo = preload("res://scripts/game/intro_demo.gd")
const Sound = preload("res://scripts/game/sound.gd")

const FLY_TIME := 0.28
const REFLOW_TIME := 0.15
const MERGE_GATHER := 0.12
const MERGE_VANISH := 0.2
const DIM_TIME := 0.15
const COMBO_WINDOW := 3.0
const TWIN_DELAY := 0.1        # the second twin leaves just after the first

var layout: Dictionary
var levels: Array
var level_index := 0
var state: GameState
var views: Dictionary = {}          # tile id -> TileView
var display_tray: Array = []        # ids shown in the tray, incl. tiles mid-merge
var tile_px := 120.0
var board_origin := Vector2.ZERO
var board_layer: Control
var ribbon_views := {}       # later twin's id -> its ribbon-only TileView
var fly_layer: Control
var badge_layer: Control
var hud: Dictionary = {}
var booster_buttons: Dictionary = {}
var popup: Control
var hand: Control
var app = null                  # set by the app shell; null when run on its own
var start_boosters := {}
var gifts := {}               # booster kind -> gifted uses left this attempt (comeback gifts)
var retry_failure_recorded := false
var life_loss_recorded := false
var gift_tags := {}           # booster kind -> "送" tag shown on the button
var revived := false
## Revives this attempt may still take (1, or 2 after repeated losses).
var revives_left := 1
## The one-time rescue lesson's dimmer (null when not showing) and the move-out
## controls raised above it, with their old z_index.
var rescue_layer: Control
## The "+1 slot" hint hand (#8) and whether this attempt already showed it.
var slot_hand: Control
var slot_hinted := false
var rescue_raised: Array = []
var sound: Node
var box_nodes: Array = []
var jam_nodes: Array = []      # jammed tray slots, left to right
var box_badges: Array = []
var combo := 0
var last_match_time := -100.0
var tutorial_picks := 0
## Level 1's hand stays until the first triple really clears (#2).
var tutorial_matched := false
var busy_until := 0.0
var magnet_armed := false     # magnet chosen: the next dessert tapped is pulled
var debug_demo := ""
var _header_nodes: Array[Control] = []
var _header_shift := 0.0
var _android_header: Control
var _android_boosters: Control
var _last_android_safe_area := Rect2()

# Debug capture: --autoplay plays the known solution, --capture=<dir> saves frames.
var autoplay := false
var debug_open := ""
var debug_press_first := false  # debug: auto-press a popup's first button
var level_from_args := false
var autoplay_random := false
var capture_dir := ""
var capture_every := 0.1
var capture_clock := 0.0
var capture_index := 0
var autoplay_clock := 0.0

func _ready() -> void:
	layout = JSON.parse_string(FileAccess.get_file_as_string("res://data/layout.json"))
	levels = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels.json")).levels
	var app_theme := Theme.new()
	app_theme.default_font = Art.font
	app_theme.default_font_size = 40
	theme = app_theme
	size = Vector2(1080, 1920)
	for arg in OS.get_cmdline_user_args():
		if arg == "--autoplay":
			autoplay = true
		elif arg == "--autoplay=random":
			autoplay = true
			autoplay_random = true
		elif arg.begins_with("--capture="):
			capture_dir = arg.substr(10)
			DirAccess.make_dir_recursive_absolute(capture_dir)
		elif arg == "--press-first":
			debug_press_first = true
		elif arg.begins_with("--demo="):
			debug_demo = arg.substr(7)
		elif arg.begins_with("--open="):
			debug_open = arg.substr(7)
		elif arg.begins_with("--level="):
			level_index = clampi(int(arg.substr(8)) - 1, 0, levels.size() - 1)
			level_from_args = true
	if layout.has("tile_face_box"):
		var fb: Array = layout.tile_face_box
		var vb: Array = layout.tile_visible_box
		TileView.face_box = Rect2(fb[0], fb[1], fb[2], fb[3])
		TileView.visible_box = Rect2(vb[0], vb[1], vb[2], vb[3])
		TileView.face_fill = layout.get("tile_face_fill", 0.97)
	if layout.has("cover_multiply"):
		var m: Array = layout.cover_multiply
		TileView.cover_multiply = Color(m[0], m[1], m[2])
	if app:
		sound = app.sound
		capture_dir = ""
	else:
		sound = Sound.new()
		add_child(sound)
		sound.set_enabled(bool(_load_progress().get("sound", true)))
		sound.start_music()
	_build_static()
	if not level_from_args and app == null:
		level_index = clampi(int(_load_progress().get("unlocked", 1)) - 1, 0, levels.size() - 1)
	if app:
		app.wallet_changed.connect(_refresh_hud)
	start_level(level_index)
	if debug_open != "":
		get_tree().create_timer(1.4).timeout.connect(_debug_open_popup)

func _debug_open_popup() -> void:
	_close_popup()
	if debug_open == "pause":
		_on_pause()
	elif debug_open == "levels":
		_open_level_select()
	elif debug_open == "win":
		_show_win()
	elif debug_open == "lose":
		_show_lose()

func _blocked() -> bool:
	return popup != null or (app != null and app.popups.is_open())

func _rect(key: String) -> Rect2:
	var r: Array = layout[key]
	return Rect2(r[0], r[1] + _band(key), r[2], r[3])

## Tall screens: the HUD goes up to the screen top and the boosters down to the
## bottom; the board and the tray move by a share, so the gaps grow evenly and
## the playing area stays in the middle.
const BANDS := {"pause_button": 0.0, "coin_pill": 0.0, "progress_bar": 0.0,
	"board": 0.4, "hold_row": 0.6, "tray": 0.6, "boosters": 1.0}

func _band(key: String) -> float:
	if Kit.android_safe_area.has_area() and key in ["pause_button", "coin_pill", "progress_bar", "boosters"]:
		return 0.0
	return Kit.band_shift(BANDS[key]) if BANDS.has(key) else 0.0

func _sync_header() -> void:
	if _android_header != null:
		if _last_android_safe_area != Kit.android_safe_area:
			_last_android_safe_area = Kit.android_safe_area
			var bounds := _rect("pause_button").merge(_title_rect()).merge(_rect("coin_pill")).merge(_rect("progress_bar"))
			Kit.fit_android_band(_android_header, bounds, Kit.band_shift(0.0), -INF, _rect("board").position.y)
			_fit_android_boosters()
		return
	var shift := _band("pause_button")
	var delta := shift - _header_shift
	if is_zero_approx(delta):
		return
	for node in _header_nodes:
		if is_instance_valid(node):
			node.position.y += delta
	if hud.has("bar_inner"):
		var inner: Rect2 = hud.bar_inner
		inner.position.y += delta
		hud.bar_inner = inner
	_header_shift = shift

# ---------------------------------------------------------------- building

func _group_android_band(first_child: int) -> Control:
	var count := get_child_count() - first_child
	var band := Control.new()
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(band)
	for i in count:
		get_child(first_child).reparent(band, false)
	return band

func _build_static() -> void:
	var bg_tex := Art.ui("background")
	if bg_tex:
		var bg := TextureRect.new()
		bg.texture = bg_tex
		bg.position = Vector2(0, -Kit.extra)
		bg.size = Vector2(size.x, size.y + 2 * Kit.extra)
		bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg)
	else:
		var bg := ColorRect.new()
		bg.color = Color("#FCEFF3")
		bg.position = Kit.screen_rect().position
		bg.size = Kit.screen_rect().size
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bg)

	var first_header_child := get_child_count()
	var android := Kit.android_safe_area.has_area()
	var pause_rect := _rect("pause_button")
	if Art.ui("button_pause"):
		hud.pause = _texture_button(pause_rect, Art.ui("button_pause"), null)
	else:
		hud.pause = _round_button(pause_rect, "Ⅱ", Color("#F48FB1"))
	hud.pause.pressed.connect(_on_pause)
	hud.level = _level_title(_title_rect())
	if Art.ui("coin_pill"):
		hud.coins = _textured_label(_rect("coin_pill"), Art.ui("coin_pill"), _text_style("coin_text"), layout.get("coin_text_box", []))
		# Clipped so a wide balance cannot widen the label past the cream before
		# _shrink_to_fit measures it (ja digits did: sweet-update-31 C02).
		(hud.coins.get_child(0) as Label).clip_text = true
		Kit.set_number(hud.coins.get_child(0), "1280")
	else:
		hud.coins = _plaque(_rect("coin_pill"), Color("#FFF6E6"), Color("#7A4A32"), 40)
		hud.coins.get_child(0).text = "● 1280"
	if app and app.uses_unified_shop() and hud.has("coins"):
		# As tall as the pause button, so the pill and its plus are easy to hit.
		var pad := maxf(0.0, (_rect("pause_button").size.y - hud.coins.size.y) / 2.0)
		var wallet := Kit.hit_area(hud.coins, Rect2(Vector2(0, -pad), hud.coins.size + Vector2(0, pad * 2.0)))
		wallet.name = "GameShopCoins"
		wallet.pressed.connect(func():
			if not _blocked():
				app.open_shop("coins"))
	var bar_rect := _rect("progress_bar")
	if Art.ui("progress_bg") and Art.ui("progress_fill"):
		var bg_rect := _fit_rect(bar_rect, Art.ui("progress_bg"))
		_texture_rect(bg_rect, Art.ui("progress_bg"))
		hud.bar_inner = _progress_inner(bg_rect)
		var fill := NinePatchRect.new()
		fill.texture = Art.ui("progress_fill")
		var vis: Array = layout.progress_fill_visible
		var cap := float(vis[3]) / 2.0
		fill.patch_margin_left = int(vis[0] + cap)
		fill.patch_margin_right = int(Art.ui("progress_fill").get_width() - vis[0] - vis[2] + cap)
		# Scale the whole strip uniformly so the round caps stay round.
		var k: float = (hud.bar_inner.size.y - 2.0) / float(vis[3])
		fill.scale = Vector2(k, k)
		fill.position = Vector2(hud.bar_inner.position.x - float(vis[0]) * k, hud.bar_inner.position.y + 1.0 - float(vis[1]) * k)
		fill.size = Vector2(0, Art.ui("progress_fill").get_height())
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fill.visible = false
		add_child(fill)
		hud.bar_fill = fill
	else:
		hud.bar_bg = _panel(bar_rect, Color("#FFF6E6"), Color("#E9B98F"), int(bar_rect.size.y / 2))
		hud.bar_fill = _panel(Rect2(bar_rect.position + Vector2(4, 4), Vector2(0, bar_rect.size.y - 8)), Color("#F48FB1"), Color.TRANSPARENT, int(bar_rect.size.y / 2))
	hud.stars = []
	for i in 3:
		var star: Control
		var star_size: float = layout.get("star_size", 64)
		var star_x: float = layout.stars_x[i] if layout.has("stars_x") else bar_rect.position.x + bar_rect.size.x * (i + 1) / 3.0
		var at := Vector2(star_x, bar_rect.position.y + bar_rect.size.y / 2) - Vector2.ONE * star_size / 2
		if Art.ui("star"):
			star = _texture_rect(Rect2(at, Vector2.ONE * star_size), Art.ui("star_off") if Art.ui("star_off") else Art.ui("star"))
			star.pivot_offset = star.size / 2
			if not Art.ui("star_off"):
				star.material = _unlit_star_material()
		else:
			var l := Label.new()
			l.text = "★"
			l.add_theme_font_size_override("font_size", 52)
			l.position = at
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
			add_child(l)
			star = l
		hud.stars.append(star)

	if android:
		_android_header = _group_android_band(first_header_child)
	else:
		for index in range(first_header_child, get_child_count()):
			var node := get_child(index) as Control
			if node:
				_header_nodes.append(node)
		_header_shift = _band("pause_button")
	var hold_rect := _rect("hold_row")
	hud.hold = _build_hold_row(hold_rect)
	hud.hold.modulate.a = 0.0
	var tray_rect := _rect("tray")
	if Art.ui("tray"):
		hud.tray = _texture_rect(_tray_texture_rect(), Art.ui("tray"))
	else:
		hud.tray = _panel(tray_rect, Color("#F7E3CC"), Color("#D9A57A"), 40)
	for i in (0 if Art.ui("tray") else GameState.TRAY_SIZE):
		var slot := _panel(Rect2(_tray_slot(i) - Vector2.ONE * layout.tray_slot / 2, Vector2.ONE * layout.tray_slot), Color("#EBCDAE"), Color.TRANSPARENT, 24)
		slot.modulate.a = 0.7

	var first_booster_child := get_child_count()
	for i in 5:
		var key: String = ["undo", "move_out", "shuffle", "extra_slot", "magnet"][i]
		var label: String = ["撤回", "移出", "洗牌", "多一格", "磁铁"][i]
		var glyph: String = ["↶", "⇪", "⟲", "+", "U"][i]
		var c := Vector2(layout.booster_x[mini(i, 2)], layout.boosters_y + _band("boosters"))
		var side: float = layout.booster_size
		var b: BaseButton
		var disc := Art.ui("button_round_green" if key == "move_out" or key == "magnet" else "button_round_pink")
		var b_rect := Rect2(c - Vector2(side, side) / 2, Vector2(side, side))
		if disc:
			b = _texture_button(b_rect, disc, Art.ui("icon_" + key))
		else:
			b = _round_button(b_rect, glyph, Color("#7CC8B4"))
		b.pressed.connect(_on_booster.bind(key))
		var badge_side: float = layout.get("badge_size", 56)
		var badge_at := c + Vector2(side * 0.22, -side * 0.55)
		var badge: Control
		if Art.ui("badge"):
			badge = _textured_label(Rect2(badge_at, Vector2.ONE * badge_side), Art.ui("badge"), _text_style("badge_text"))
		else:
			badge = _plaque(Rect2(badge_at, Vector2(56, 56)), Color("#E5484D"), Color.WHITE, 34)
		var name_label := Label.new()
		name_label.text = label
		_apply_text_style(name_label, _text_style("booster_text"))
		name_label.size = Vector2(200, 50)
		name_label.position = c + Vector2(-100, side / 2 + 4)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(name_label)
		booster_buttons[key] = {"button": b, "badge": badge, "label": name_label, "badge_at": badge_at - c, "label_at": name_label.position - c}

	if android:
		_android_boosters = _group_android_band(first_booster_child)

	board_layer = Control.new()
	board_layer.size = size
	board_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(board_layer)
	# Candle step badges sit above every board tile (1.1.9: a tile lying over
	# a candle used to hide its count) but below tiles in flight and popups.
	badge_layer = Control.new()
	badge_layer.size = size
	badge_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge_layer.draw.connect(_draw_step_badges)
	add_child(badge_layer)
	fly_layer = Control.new()
	fly_layer.size = size
	fly_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(fly_layer)

func _panel(rect: Rect2, fill: Color, border: Color, radius: int) -> Panel:
	var p := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(4 if border.a > 0 else 0)
	sb.set_corner_radius_all(radius)
	p.add_theme_stylebox_override("panel", sb)
	p.position = rect.position
	p.size = rect.size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(p)
	return p

func _plaque(rect: Rect2, fill: Color, text_color: Color, font_size: int) -> Panel:
	var p := _panel(rect, fill, Color("#E9B98F") if fill.v > 0.9 else Color.TRANSPARENT, int(rect.size.y / 2))
	var l := Label.new()
	l.size = rect.size
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", text_color)
	p.add_child(l)
	return p

func _round_button(rect: Rect2, glyph: String, ring: Color) -> Button:
	var b := Button.new()
	b.position = rect.position
	b.size = rect.size
	b.text = glyph
	b.add_theme_font_size_override("font_size", int(rect.size.y * 0.42))
	for state_name in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("#FFF9F0") if state_name != "pressed" else Color("#F3E4D2")
		sb.border_color = ring
		sb.set_border_width_all(8)
		sb.set_corner_radius_all(int(rect.size.x / 2))
		sb.shadow_color = Color(0.5, 0.3, 0.2, 0.3)
		sb.shadow_size = 6
		sb.shadow_offset = Vector2(0, 6)
		if state_name == "focus":
			sb.draw_center = false
			sb.set_border_width_all(0)
			sb.shadow_size = 0
		b.add_theme_stylebox_override(state_name, sb)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, Color("#7A4A32"))
	b.add_theme_color_override("font_disabled_color", Color("#7A4A32", 0.4))
	b.focus_mode = Control.FOCUS_NONE
	add_child(b)
	return b

func _texture_rect(rect: Rect2, tex: Texture2D) -> TextureRect:
	var t := TextureRect.new()
	t.texture = tex
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_SCALE
	t.position = rect.position
	t.size = rect.size
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(t)
	return t

## Largest rect with the texture's aspect that fits inside `rect`, centred.
func _fit_rect(rect: Rect2, tex: Texture2D) -> Rect2:
	var aspect := float(tex.get_width()) / tex.get_height()
	var sz := rect.size
	if sz.x / sz.y > aspect:
		sz.x = sz.y * aspect
	else:
		sz.y = sz.x / aspect
	return Rect2(rect.position + (rect.size - sz) / 2, sz)

## The level number stands on the background itself (no ribbon behind it),
## centred on the screen between the wallet and the pause button.
const TITLE_GAP := 24.0

func _title_rect() -> Rect2:
	var coin := _rect("coin_pill")
	var pause := _rect("pause_button")
	var half := minf(540.0 - coin.end.x, pause.position.x - 540.0) - TITLE_GAP
	return Rect2(540.0 - half, pause.position.y, half * 2.0, pause.size.y)

func _level_title(rect: Rect2) -> Label:
	var l := Label.new()
	l.name = "LevelTitle"
	l.position = rect.position
	l.size = rect.size
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_text_style(l, _text_style("level_text"))
	add_child(l)
	return l

## Long titles ("Уровень 100") shrink to the space, outline included, instead
## of running under the wallet or the pause button; the box is set again since
## the full-size text has already widened the label.
func _show_level_title(id: int) -> void:
	var l: Label = hud.level
	var style := _text_style("level_text")
	var box := _title_rect()
	l.text = tr("第 %d 关") % id
	l.add_theme_font_size_override("font_size", int(style.get("size", 56)))
	Kit.shrink_to_fit(l, box.size.x - float(style.get("outline_size", 0)), box.size.y)
	l.position = box.position
	l.size = box.size

## `text_box` is [x, y, w, h] in the texture's own pixels (measured from the art);
## the label is centred inside it so the words sit on the art, not on the canvas.
func _textured_label(rect: Rect2, tex: Texture2D, style: Dictionary, text_box: Array = []) -> TextureRect:
	var fitted := _fit_rect(rect, tex)
	var t := _texture_rect(fitted, tex)
	var l := Label.new()
	var k := fitted.size.x / tex.get_width()
	# The intended box (Control clamps a label's size to its minimum height,
	# which a taller script's font raises, so the face is kept from here).
	var box := Rect2(Vector2.ZERO, fitted.size)
	if text_box.size() == 4:
		box = Rect2(Vector2(text_box[0], text_box[1]) * k, Vector2(text_box[2], text_box[3]) * k)
	box.position += Vector2(style.get("offset_x", 0.0), style.get("offset_y", 0.0))
	l.position = box.position
	l.size = box.size
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_apply_text_style(l, style)
	t.add_child(l)
	# The count sits on the plate's face by its letters (re-centred whenever
	# it changes, see _set_badge / Kit.set_number); empty words are placed
	# once they have something to say, so the box keeps the plate's size.
	l.set_meta("face", box)
	l.set_meta("face_src", "art:" + tex.resource_path.get_file())
	if l.text != "":
		Kit.place_caption(l, l.get_meta("face"))
	return t

## New words on a plate made by _textured_label, kept centred on its face.
func _set_badge(plate: Control, text: String) -> void:
	var l: Label = plate.get_child(0)
	l.text = text
	if l.has_meta("face"):
		Kit.place_caption(l, l.get_meta("face"))

func _texture_button(rect: Rect2, base: Texture2D, icon: Texture2D) -> TextureButton:
	var b := TextureButton.new()
	b.texture_normal = base
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_SCALE
	b.position = rect.position
	b.size = rect.size
	b.pivot_offset = rect.size / 2
	b.focus_mode = Control.FOCUS_NONE
	b.button_down.connect(func(): create_tween().tween_property(b, "scale", Vector2(0.92, 0.92), 0.06))
	b.button_up.connect(func(): create_tween().tween_property(b, "scale", Vector2.ONE, 0.1).set_trans(Tween.TRANS_BACK))
	if icon:
		var ic := TextureRect.new()
		ic.texture = icon
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var pad := rect.size * 0.2
		ic.position = pad
		ic.size = rect.size - pad * 2
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(ic)
	add_child(b)
	return b

## Text styles come from layout.json ("text_styles"), measured from the approved mockup.
func _text_style(key: String) -> Dictionary:
	var defaults := {
		"level_text": {"size": 56, "color": "#FFFFFF", "outline": "#E05A87", "outline_size": 10},
		"coin_text": {"size": 44, "color": "#7A4A32", "outline": "#FFFFFF", "outline_size": 0},
		"badge_text": {"size": 36, "color": "#FFFFFF", "outline": "#B8323A", "outline_size": 0},
		"booster_text": {"size": 44, "color": "#6B3A26", "outline": "#FFFFFF", "outline_size": 10},
		"box_count_text": {"size": 40, "color": "#FFFFFF", "outline": "#9C1F1F", "outline_size": 8},
	}
	var styles: Dictionary = layout.get("text_styles", {})
	var out: Dictionary = defaults.get(key, {}).duplicate()
	out.merge(styles.get(key, {}), true)
	return out

func _apply_text_style(l: Label, style: Dictionary) -> void:
	if Lang.is_rtl():
		l.text_direction = Control.TEXT_DIRECTION_AUTO
	l.add_theme_font_size_override("font_size", int(style.get("size", 40)))
	l.add_theme_color_override("font_color", Color(style.get("color", "#7A4A32")))
	if int(style.get("outline_size", 0)) > 0:
		l.add_theme_color_override("font_outline_color", Color(style.get("outline", "#FFFFFF")))
		l.add_theme_constant_override("outline_size", int(style.outline_size))
	if style.has("shadow"):
		l.add_theme_color_override("font_shadow_color", Color(style.shadow))
		l.add_theme_constant_override("shadow_offset_x", int(style.get("shadow_x", 0)))
		l.add_theme_constant_override("shadow_offset_y", int(style.get("shadow_y", 4)))
		l.add_theme_constant_override("shadow_outline_size", int(style.get("shadow_outline", style.get("outline_size", 0))))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE

# ---------------------------------------------------------------- level

## The app's play-data service, or null (tests and demos run without one).
func _analytics() -> Node:
	return app.get("analytics") if app else null

func start_level(index: int) -> void:
	level_index = index
	state = GameState.new(levels[index])
	revived = false
	revives_left = 1
	_end_rescue()
	_hide_slot_hint()
	slot_hinted = false
	retry_failure_recorded = false
	life_loss_recorded = false
	if _analytics():
		_analytics().level_start(int(levels[index].id), bool(levels[index].get("tutorial", false)) and app != null and not bool(app.profile.data.get("tutorial_done", true)))
	if app:
		# In the full game boosters come from the player's inventory.
		state.boosters = {"undo": 9999, "move_out": 9999, "shuffle": 9999, "magnet": 1 if start_boosters.get("magnet", false) else 0}
		if start_boosters.get("extra_slot", false):
			state.tray_size = GameState.TRAY_SIZE + 1
		# Hidden easing after losing this level again and again (studio
		# baseline 61): tier 1 adds the eighth slot (or, when it was bought,
		# a second revive); tier 2 also allows the second revive.
		var ease: int = app.profile.easing_tier(int(levels[index].id)) if debug_demo == "" else 0
		if ease >= 1:
			if state.tray_size == GameState.TRAY_SIZE:
				state.tray_size = GameState.TRAY_SIZE + 1
			else:
				revives_left = 2
		if ease >= 2:
			revives_left = 2
	gifts = {}
	if app and debug_demo == "":
		var grng := RandomNumberGenerator.new()
		grng.randomize()
		gifts = app.profile.claim_retry_gift(int(levels[index].id), grng)
		if not gifts.is_empty():
			# Consume the retry ticket before its temporary use is presented.
			app.save()
	_apply_tray_art()
	_place_boosters()
	_arm_magnet(false)
	for v in views.values():
		v.queue_free()
	views.clear()
	display_tray.clear()
	combo = 0
	tutorial_picks = 0
	tutorial_matched = false
	if popup:
		popup.queue_free()
		popup = null
	_show_level_title(int(levels[index].id))
	_fit_board()
	var by_layer := state.tiles.values()
	by_layer.sort_custom(_draw_before)
	var order := 0
	for t in by_layer:
		var v := TileView.new(t.id, t.type, _tile_side(t))
		v.face_down = t.get("mystery", false) and not t.get("revealed", false)
		v.blank = t.has("stack") and not state.is_free(t.id)
		v.ice = int(t.get("ice", 0))
		v.key_id = int(t.get("key", -1))
		v.lock_id = int(t.get("lock", -1))
		v.fuse = int(t.get("fuse", -1))
		v.badge_outside = true
		v.cloche = int(t.get("cloche", -1))
		if t.has("gift"):
			var shut := state.gift_closed(t.id)
			v.gift_closed = shut and int(state.gift_top[t.gift]) == int(t.id)
			v.visible = not shut or v.gift_closed
		board_layer.add_child(v)
		views[t.id] = v
		var target := _board_pos(t)
		v.position = target - Vector2(0, 90)
		v.modulate.a = 0.0
		var tw := create_tween().set_parallel()
		var delay: float = mini(int(t.layer), 4) * 0.22 + order * 0.006
		tw.tween_property(v, "position", target, 0.25).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(v, "modulate:a", 1.0, 0.18).set_delay(delay)
		order += 1
	_build_boxes()
	_tie_ribbons()
	_build_jam()
	_refresh_cover(false)
	_refresh_hud()
	busy_until = Time.get_ticks_msec() / 1000.0 + 1.2
	if debug_demo != "":
		get_tree().create_timer(1.6).timeout.connect(_run_demo)
	if levels[index].get("tutorial", false):
		_show_hand()
	_refresh_gift_tags()
	var intro_at := 1.25
	if not gifts.is_empty():
		get_tree().create_timer(1.25).timeout.connect(_present_gifts)
		busy_until += 2.4
		intro_at += 2.5
	if levels[index].has("intro") and not autoplay and debug_demo == "":
		var intro: Dictionary = levels[index].intro
		get_tree().create_timer(intro_at).timeout.connect(func():
			if state.tiles.size() > 0 and not _blocked():
				_open_intro(intro))

## New-mechanic popup: the rule in words plus a looping demo of it.
func _open_intro(intro: Dictionary) -> void:
	var def: Dictionary = levels[level_index]
	var mechanic := ""
	for k in ["candles", "locks", "stacks", "ice", "mystery", "twins", "cloches", "jam", "gifts"]:
		if def.has(k):
			mechanic = k
			break
	var h := 540.0 if mechanic != "" else 0.0
	var panel := _open_popup(intro.title, intro.text, [["知道了", _close_popup]], -1, h + 20)
	if mechanic == "":
		return
	var demo := IntroDemo.new()
	var w: float = panel.size.x - 100
	demo.setup(mechanic, w, h)
	demo.position = Vector2(50, float(panel.get_meta("body_top")))
	panel.add_child(demo)

func _fit_board() -> void:
	var minx := 999; var maxx := -999; var miny := 999; var maxy := -999
	for t in state.tiles.values():
		if t.has("stack"):
			continue
		minx = mini(minx, t.x); maxx = maxi(maxx, t.x + 2)
		miny = mini(miny, t.y); maxy = maxi(maxy, t.y + 2)
	var area := _rect("board")
	var cols := (maxx - minx) / 2.0
	var rows := (maxy - miny) / 2.0
	tile_px = minf(layout.board_tile_max, minf(area.size.x / cols, area.size.y / rows))
	var used := Vector2(cols, rows) * tile_px
	board_origin = area.position + (area.size - used) / 2 - Vector2(minx, miny) * tile_px / 2

func _board_pos(t: Dictionary) -> Vector2:
	if t.has("stack"):
		var side := _tile_side(t)
		var step: Array = layout.stack_step
		var anchor := _stack_anchor(int(t.stack))
		var dir := 1.0 if int(t.stack) == 0 else -1.0
		var x: float = anchor.x + dir * float(step[0]) * int(t.depth)
		if dir < 0:
			x -= side
		return Vector2(x, anchor.y + float(step[1]) * int(t.depth))
	var lift: float = t.layer * layout.layer_lift
	if t.has("gift"):
		# A gift's three desserts sit in a little pile, the top one highest.
		lift += int(t.gd) * tile_px * 0.07
	return board_origin + Vector2(t.x, t.y) * tile_px / 2 - Vector2(0, lift)

## Drawing order on the board: lower layers first, then top to bottom and
## left to right; a gift's pile bottom up.
func _draw_before(a: Dictionary, b: Dictionary) -> bool:
	if a.layer != b.layer:
		return a.layer < b.layer
	if a.y != b.y:
		return a.y < b.y
	if a.x != b.x:
		return a.x < b.x
	return int(a.get("gd", 0)) < int(b.get("gd", 0))

## Twins still on the board get their ribbon: a ribbon-only view riding on
## the later of the two, drawn after every tile of their layer.
func _tie_ribbons() -> void:
	for v in ribbon_views.values():
		v.queue_free()
	ribbon_views.clear()
	for t in state.board_tiles():
		var other := state.twin_of(t.id)
		if other < 0 or not views.has(t.id):
			continue
		var o: Dictionary = state.tiles[other]
		if _draw_before(o, t):
			var r := TileView.new(t.id, t.type, _tile_side(t))
			r.follow = views[t.id]
			r.position = views[t.id].position
			r.ribbon_to = _board_pos(o) - _board_pos(t)
			board_layer.add_child(r)
			ribbon_views[t.id] = r
	_order_ribbons()

## Each ribbon goes right after the last tile of its layer.
func _order_ribbons() -> void:
	for id in ribbon_views:
		var r: Control = ribbon_views[id]
		var layer := int(state.tiles[id].layer)
		var last := -1
		for t in state.board_tiles():
			if int(t.layer) <= layer and views.has(t.id) and views[t.id].get_parent() == board_layer:
				last = maxi(last, views[t.id].get_index())
		board_layer.move_child(r, last if r.get_index() < last else last + 1)

## A twin left the board: its ribbon goes with it.
func _untie(id: int) -> void:
	for key in ribbon_views.keys():
		if key == id or state.twin_of(key) == id or int(state.tiles[key].get("twin", -1)) == id:
			ribbon_views[key].queue_free()
			ribbon_views.erase(key)

## Jam over the rightmost tray slots while the level still has some.
func _build_jam() -> void:
	for n in jam_nodes:
		n.queue_free()
	jam_nodes.clear()
	var side: float = _tray_tile()
	for i in range(state.capacity(), state.tray_size):
		# jam_slot.png (360x447): the jam's body (19, 31, 321, 334) covers
		# the slot; its drips hang below.
		var k := side * 1.04 / 321.0
		var c := Kit.art(self, "jam_slot", Rect2(_tray_slot(i) - Vector2.ONE * side * 0.52 - Vector2(19, 31) * k, Vector2(360, 447) * k), "", Color(0.86, 0.12, 0.25, 0.82))
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		move_child(c, fly_layer.get_index())
		jam_nodes.append(c)

## One jammed slot wiped clean (the leftmost, next to the free slots).
func _wipe_jam(count: int) -> void:
	for i in count:
		if jam_nodes.is_empty():
			return
		var c: Control = jam_nodes.pop_front()
		c.pivot_offset = c.size / 2
		var tw := c.create_tween()
		tw.tween_property(c, "scale", Vector2(1.15, 0.85), 0.1)
		tw.tween_property(c, "scale", Vector2(0.1, 0.1), 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(c, "modulate:a", 0.0, 0.22)
		tw.tween_callback(c.queue_free)
		_burst(c.position + c.size / 2, Color("#E53950"))
		sound.play("unlock", 0.9)

## Side piles sit beside the hold row and move with it on tall screens.
func _stack_anchor(i: int) -> Vector2:
	var a: Array = layout.stacks[i]
	return Vector2(float(a[0]), float(a[1]) + _band("hold_row"))

## Wooden box under each side pile. The box is drawn behind the tiles and its
## front wall (a crop of the same art) in front, so tiles stand inside the box.
func _build_boxes() -> void:
	for n in box_nodes:
		n.queue_free()
	box_nodes.clear()
	box_badges.clear()
	var stacks: Array = levels[level_index].get("stacks", [])
	var bm: Dictionary = layout.box
	var side := float(layout.stack_tile)
	for i in stacks.size():
		var tex := Art.ui("box_base_left" if i == 0 else "box_base_right")
		var anchor := _stack_anchor(i)
		var pile_w := side + float(layout.stack_step[0]) * (int(stacks[i].count) - 1)
		var w: float = pile_w + float(bm.side_pad) * 2
		var k: float = w / float(bm.visible[2])
		var pile_left := anchor.x if i == 0 else anchor.x - pile_w
		var visible_left := pile_left - float(bm.side_pad)
		# Tile bottoms rest on the box's inner floor line, behind the front wall.
		var tile_bottom := anchor.y + _tile_visible_bottom(side)
		var top := tile_bottom - float(bm.rest_y) * k
		var origin := Vector2(visible_left, top) - Vector2(bm.visible[0], 0) * k
		if tex:
			var back := TextureRect.new()
			back.texture = tex
			back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			back.stretch_mode = TextureRect.STRETCH_SCALE
			back.size = Vector2(tex.get_width(), tex.get_height()) * k
			back.position = origin
			back.mouse_filter = Control.MOUSE_FILTER_IGNORE
			board_layer.add_child(back)
			board_layer.move_child(back, 0)
			box_nodes.append(back)
			var lip_tex := AtlasTexture.new()
			lip_tex.atlas = tex
			var lip_y: float = bm.lip_y
			lip_tex.region = Rect2(0, lip_y, tex.get_width(), tex.get_height() - lip_y)
			var lip := TextureRect.new()
			lip.texture = lip_tex
			lip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			lip.stretch_mode = TextureRect.STRETCH_SCALE
			lip.size = lip_tex.region.size * k
			lip.position = origin + Vector2(0, lip_y * k)
			lip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			fly_layer.add_child(lip)
			fly_layer.move_child(lip, 0)
			box_nodes.append(lip)
		var bsz: float = bm.badge_size
		var bc := origin + Vector2(bm.badge_center[0], bm.badge_center[1]) * k
		var badge_tex := Art.ui("box_count_badge")
		var badge: Control = _textured_label(Rect2(bc - Vector2(bsz, bsz) / 2, Vector2(bsz, bsz)), badge_tex, _text_style("box_count_text")) if badge_tex else _plaque(Rect2(bc - Vector2(bsz, bsz) / 2, Vector2(bsz, bsz)), Color("#E5484D"), Color.WHITE, 36)
		badge.reparent(fly_layer)
		box_nodes.append(badge)
		box_badges.append(badge)
	_refresh_box_counts()

## Distance from a tile view's top to the bottom of its drawn biscuit.
func _tile_visible_bottom(side: float) -> float:
	var k := side * TileView.face_fill / TileView.face_box.size.x
	return (side + TileView.visible_box.size.y * k) / 2

func _refresh_box_counts() -> void:
	for i in box_badges.size():
		var left := state.board_tiles().filter(func(t): return t.has("stack") and int(t.stack) == i).size()
		_set_badge(box_badges[i], str(left))
		box_badges[i].visible = left > 0

func _tile_side(t: Dictionary) -> float:
	return float(layout.stack_tile) if t.has("stack") else tile_px

## Screen rect for the tray texture so that its visible wooden frame (measured
## inside the PNG) lands exactly on the layout's tray rect.
func _tray_texture_rect() -> Rect2:
	var tex := Art.ui("tray")
	var target := _rect("tray")
	if not tex or not layout.has("tray_texture_frame"):
		return target
	var f: Array = layout.tray_texture_frame
	var k := Vector2(target.size.x / f[2], target.size.y / f[3])
	return Rect2(target.position - Vector2(f[0], f[1]) * k, Vector2(tex.get_width(), tex.get_height()) * k)

## True when this level uses the eight-slot tray art ("多一格").
func _tray8_art() -> bool:
	return state != null and state.tray_size > GameState.TRAY_SIZE and Art.ui("tray_8") != null and layout.has("tray_texture_slots_8")

## Shows the seven- or eight-slot tray picture for the current level. Both
## pictures share one canvas, so the frame rect is the same.
func _apply_tray_art() -> void:
	if hud.get("tray") is TextureRect and Art.ui("tray"):
		(hud.tray as TextureRect).texture = Art.ui("tray_8") if _tray8_art() else Art.ui("tray")

## Tile size in the tray; smaller when the tray holds eight.
func _tray_tile() -> float:
	var side: float = layout.tray_slot
	if _tray8_art():
		return side * float(layout.tray_texture_slots_8.w) / float(layout.tray_texture_slots.w)
	return side * 0.86 if state and state.tray_size > GameState.TRAY_SIZE else side

func _tray_slot(i: int) -> Vector2:
	if _tray8_art():
		var r := _tray_texture_rect()
		var tex := Art.ui("tray")
		var k := r.size / Vector2(tex.get_width(), tex.get_height())
		var s8: Dictionary = layout.tray_texture_slots_8
		return r.position + Vector2(float(s8.cx[i]), float(s8.cy)) * k
	if state and state.tray_size > GameState.TRAY_SIZE:
		var a := _tray_slot7(0)
		var b := _tray_slot7(GameState.TRAY_SIZE - 1)
		return a.lerp(b, float(i) / (state.tray_size - 1))
	return _tray_slot7(i)

func _tray_slot7(i: int) -> Vector2:
	if Art.ui("tray") and layout.has("tray_texture_slots"):
		var r := _tray_texture_rect()
		var tex := Art.ui("tray")
		var k := r.size / Vector2(tex.get_width(), tex.get_height())
		var s: Dictionary = layout.tray_texture_slots
		return r.position + Vector2(float(s.cx[i]), float(s.cy)) * k
	var r := _rect("tray")
	var slot: float = layout.tray_slot
	var gap := (r.size.x - slot * GameState.TRAY_SIZE) / (GameState.TRAY_SIZE + 1)
	return Vector2(r.position.x + gap + i * (slot + gap) + slot / 2, r.position.y + r.size.y / 2)

## Top-left offset that centres a tile (face plus thickness) on a slot centre.
func _tile_anchor(side: float) -> Vector2:
	return Vector2(side, side) / 2

## The "move out" row: three cells cut from the tray art, spaced like the
## tray's, on a soft panel. Parked tiles keep the seven-slot tray size, so
## tiles and cells match whatever the tray holds.
func _hold_cell() -> Dictionary:
	var tex := Art.ui("tray")
	if not tex or not layout.has("tray_texture_slots"):
		var slot: float = layout.tray_slot
		return {"tex": null, "size": Vector2(slot, slot), "pitch": slot + 16.0}
	var k: float = _tray_texture_rect().size.x / tex.get_width()
	var s: Dictionary = layout.tray_texture_slots
	var cell := AtlasTexture.new()
	cell.atlas = tex
	cell.region = Rect2(float(s.cx[0]) - float(s.w) / 2, float(s.cy) - float(s.h) / 2, float(s.w), float(s.h))
	return {"tex": cell, "size": Vector2(float(s.w), float(s.h)) * k, "pitch": (float(s.cx[1]) - float(s.cx[0])) * k}

func _build_hold_row(area: Rect2) -> Control:
	var c := _hold_cell()
	var pad := 16.0
	var w: float = c.pitch * (GameState.HOLD_SIZE - 1) + c.size.x + pad * 2
	var h: float = c.size.y + pad * 2
	var panel := _panel(Rect2(area.get_center() - Vector2(w, h) / 2, Vector2(w, h)), Color(1, 0.96, 0.9, 0.95), Color("#D9A57A"), 30)
	for i in GameState.HOLD_SIZE:
		var at: Vector2 = _hold_slot(i) - panel.position - c.size / 2
		if c.tex:
			var cell := TextureRect.new()
			cell.texture = c.tex
			cell.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			cell.stretch_mode = TextureRect.STRETCH_SCALE
			cell.position = at
			cell.size = c.size
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
			panel.add_child(cell)
	return panel

func _hold_tile() -> float:
	return layout.tray_slot

func _hold_slot(i: int) -> Vector2:
	var r := _rect("hold_row")
	var pitch: float = _hold_cell().pitch
	return r.get_center() + Vector2((i - (GameState.HOLD_SIZE - 1) / 2.0) * pitch, 0)

# ---------------------------------------------------------------- input

func _gui_input(event: InputEvent) -> void:
	# Touches also arrive as emulated mouse clicks; handle only the mouse
	# event, otherwise one tap picks two tiles (top tile, then the one it uncovered).
	var press: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	if not press or _blocked() or Time.get_ticks_msec() / 1000.0 < busy_until:
		return
	if magnet_armed:
		var target := _any_tile_at(event.position)
		if target >= 0:
			_use_magnet(target)
		return
	var id := _tile_at(event.position)
	if id >= 0:
		_pick(id)

## Any dessert under the point, covered or not (for the magnet).
func _any_tile_at(point: Vector2) -> int:
	var side := _tray_tile()
	for i in display_tray.size():
		if state.tiles[display_tray[i]].place == "tray" and Rect2(_tray_slot(i) - Vector2.ONE * side / 2, Vector2.ONE * side).has_point(point):
			return display_tray[i]
	for id in state.hold:
		if Rect2(_hold_slot(state.hold.find(id)) - Vector2.ONE * _hold_tile() / 2, Vector2.ONE * _hold_tile()).has_point(point):
			return id
	var best := -1
	var best_height := -1
	for t in state.board_tiles():
		var ts := _tile_side(t)
		var height: int = int(t.layer) * 10 + int(t.get("gd", 0))
		if Rect2(_board_pos(t), Vector2(ts, ts)).has_point(point) and height > best_height and views[t.id].visible:
			best = t.id
			best_height = height
	return best

func _tile_at(point: Vector2) -> int:
	for id in state.hold:
		if Rect2(_hold_slot(state.hold.find(id)) - Vector2.ONE * _hold_tile() / 2, Vector2.ONE * _hold_tile()).has_point(point):
			return id
	var best := -1
	var best_height := -1
	for t in state.board_tiles():
		var side := _tile_side(t)
		var height: int = int(t.layer) * 10 + int(t.get("gd", 0))
		if Rect2(_board_pos(t), Vector2(side, side)).has_point(point) and height > best_height:
			best = t.id
			best_height = height
	if best >= 0 and not state.is_free(best):
		_nudge(best)
		return -1
	if best >= 0 and state.is_domed(best):
		_nudge(best)
		_float_text(_board_pos(state.tiles[best]) + Vector2(tile_px / 2, -10), "罩着呢", Color("#3A86C8"), 40)
		return -1
	if best >= 0 and state.is_locked(best):
		_nudge(best)
		_float_text(_board_pos(state.tiles[best]) + Vector2(tile_px / 2, -10), "需要钥匙", Color("#B07A20"), 40)
		return -1
	if best >= 0 and state.is_frozen(best):
		_nudge(best)
		_float_text(_board_pos(state.tiles[best]) + Vector2(tile_px / 2, -10), "还冻着", Color("#2A7CC7"), 40)
		return -1
	return best

func _nudge(id: int) -> void:
	sound.play("nope")
	sound.haptic("nope")
	var v: Control = views[id]
	var tw := create_tween()
	tw.tween_property(v, "rotation", 0.06, 0.05)
	tw.tween_property(v, "rotation", -0.06, 0.08)
	tw.tween_property(v, "rotation", 0.0, 0.05)

# ---------------------------------------------------------------- actions

func _pick(id: int) -> void:
	var r := state.pick(id)
	if not r.ok:
		return
	_hide_hand()
	_hide_slot_hint()
	tutorial_picks += 1
	if not r.matched.is_empty() or not r.get("twin", {}).get("matched", []).is_empty():
		tutorial_matched = true
	sound.play("tap", randf_range(0.95, 1.08))
	var twin: Dictionary = r.get("twin", {})
	if twin.is_empty():
		_land(id, r.index, r.matched, state.tray.duplicate(), r.from == "hold")
	else:
		# The tray as it stood between the two landings: the second twin not
		# yet in, the pair it completed (if any) still there.
		var between: Array = state.tray.duplicate()
		between.erase(twin.id)
		var others: Array = twin.matched.filter(func(x): return x != twin.id)
		for i in others.size():
			between.insert(int(twin.index) - 2 + i, others[i])
		_untie(id)
		_untie(twin.id)
		_land(id, r.index, r.matched, between, false)
		get_tree().create_timer(TWIN_DELAY).timeout.connect(func():
			sound.play("tap", 1.1)
			_land(twin.id, twin.index, twin.matched, state.tray.duplicate(), false))
	_refresh_cover(true)
	_refresh_hud()
	var later: float = TWIN_DELAY if not twin.is_empty() else 0.0
	if not r.thawed.is_empty():
		get_tree().create_timer(FLY_TIME + MERGE_GATHER + later).timeout.connect(_thaw.bind(r.thawed))
	if not r.unlocked.is_empty():
		get_tree().create_timer(FLY_TIME + MERGE_GATHER + later).timeout.connect(_unlock.bind(r.unlocked))
	if not r.lifted.is_empty():
		get_tree().create_timer(FLY_TIME + MERGE_GATHER + later).timeout.connect(_lift.bind(r.lifted))
	if int(r.wiped) > 0:
		get_tree().create_timer(FLY_TIME + MERGE_GATHER + later).timeout.connect(_wipe_jam.bind(int(r.wiped)))
	_burn(r.burning)
	if r.won:
		get_tree().create_timer(FLY_TIME + MERGE_GATHER + MERGE_VANISH + 0.3 + later).timeout.connect(_show_win)
	elif r.lost:
		get_tree().create_timer(FLY_TIME + 0.05 + later).timeout.connect(_show_lose)
	elif _rescue_due():
		get_tree().create_timer(FLY_TIME + MERGE_GATHER + MERGE_VANISH + 0.2 + later).timeout.connect(_teach_rescue)
	elif _slot_hint_due():
		get_tree().create_timer(FLY_TIME + MERGE_GATHER + MERGE_VANISH + 0.2 + later).timeout.connect(_show_slot_hint.bind(state))
	elif levels[level_index].get("tutorial", false) and not tutorial_matched:
		get_tree().create_timer(FLY_TIME + 0.4).timeout.connect(_tutorial_hint.bind(state))

## One tile flies into its tray slot. `tray_now` is the tray right after it
## landed (its own triple, if any, already gone): the triple is drawn there
## until it merges.
func _land(id: int, index: int, matched: Array, tray_now: Array, from_hold: bool) -> void:
	var v: Control = views[id]
	v.fuse = -1
	v.cloche = -1
	if v.face_down:
		_reveal(v, true)
	var start := v.global_position
	v.reparent(fly_layer)
	v.global_position = start
	display_tray = tray_now
	if not matched.is_empty():
		var at: int = index - 2
		for i in matched.size():
			display_tray.insert(at + i, matched[i])
	_reflow(display_tray, [id])
	var slot: Vector2 = _tray_slot(display_tray.find(id)) - _tile_anchor(_tray_tile())
	var press := create_tween()
	press.tween_property(v, "scale", Vector2(0.93, 0.93), 0.06)
	press.tween_property(v, "scale", Vector2.ONE, 0.06)
	_fly(v, start, slot, FLY_TIME, _tray_tile())
	if from_hold:
		_layout_hold()
	if not matched.is_empty():
		get_tree().create_timer(FLY_TIME).timeout.connect(_merge.bind(matched))

## Glass domes whose dessert was just cleared lift off.
func _lift(ids: Array) -> void:
	if not ids.is_empty():
		sound.play("unlock", 1.1)
	for id in ids:
		if not views.has(id):
			continue
		var v: Control = views[id]
		var tw := v.create_tween()
		tw.tween_property(v, "scale", Vector2(1.12, 1.12), 0.1)
		tw.tween_callback(func(): v.cloche = -1)
		tw.tween_property(v, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_burst(v.global_position - global_position + v.size / 2, Color("#BDE6FF"))

## `from` is the tile's global position, `to` a point in this view (slots and
## board positions are local; on tall screens the view itself is offset).
func _fly(v: Control, from: Vector2, to: Vector2, duration: float, side: float) -> void:
	to += global_position
	var lift := Vector2(0, -minf(220.0, from.distance_to(to) * 0.35))
	var mid := (from + to) / 2 + lift
	var start_side := v.size.x
	var tw := create_tween()
	tw.tween_method(func(t: float):
		var a := from.lerp(mid, t)
		var b := mid.lerp(to, t)
		v.global_position = a.lerp(b, t)
		v.set_side(lerpf(start_side, side, t)), 0.0, 1.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

func _reflow(order: Array, skip: Array) -> void:
	for i in order.size():
		var id: int = order[i]
		if skip.has(id):
			continue
		var v: Control = views[id]
		var target: Vector2 = global_position + _tray_slot(i) - _tile_anchor(_tray_tile())
		create_tween().tween_property(v, "global_position", target, REFLOW_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _merge(ids: Array) -> void:
	var center_id: int = ids[1]
	var center: Vector2 = views[center_id].global_position
	var color: Color = Art.DESSERTS[state.tiles[center_id].type].color
	for id in ids:
		var v: Control = views[id]
		var tw := create_tween()
		tw.tween_property(v, "global_position", center, MERGE_GATHER).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(v, "scale", Vector2(1.15, 1.15), MERGE_GATHER)
		tw.tween_property(v, "scale", Vector2(0.2, 0.2), MERGE_VANISH).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(v, "modulate:a", 0.0, MERGE_VANISH)
		tw.tween_callback(v.queue_free)
		views.erase(id)
	var burst_at: Vector2 = center - global_position + _tile_anchor(_tray_tile())
	get_tree().create_timer(MERGE_GATHER).timeout.connect(func():
		_burst(burst_at, color)
		_float_text(burst_at + Vector2(0, -90), "+30", Color("#E5484D"), 46)
		_combo_feedback(burst_at))
	get_tree().create_timer(MERGE_GATHER + MERGE_VANISH).timeout.connect(func():
		display_tray = state.tray.duplicate()
		_reflow(display_tray, []))

func _combo_feedback(at: Vector2) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	combo = combo + 1 if now - last_match_time <= COMBO_WINDOW else 1
	last_match_time = now
	# Each combo step plays the chime a little higher.
	sound.play("match", pow(2.0, mini(combo - 1, 6) / 12.0 * 2.0))
	sound.haptic_match(combo)
	if combo >= 2:
		var words := ["棒!", "太棒了!", "完美!"]
		_float_text(Vector2(540, at.y - 200), words[mini(combo - 2, 2)], Color("#F06292"), 72)

func _burst(at: Vector2, color: Color) -> void:
	var p := CPUParticles2D.new()
	p.position = at
	p.one_shot = true
	p.amount = 26
	p.lifetime = 0.6
	p.explosiveness = 0.95
	p.spread = 180.0
	p.initial_velocity_min = 260.0
	p.initial_velocity_max = 520.0
	p.gravity = Vector2(0, 700)
	p.scale_amount_min = 6.0
	p.scale_amount_max = 12.0
	var tex := Art.ui("fx_sparkle")
	if tex:
		p.texture = tex
		p.scale_amount_min = 0.3
		p.scale_amount_max = 0.6
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 0.98, 0.9))
	ramp.add_point(0.45, color.lightened(0.35))
	ramp.set_color(1, Color(color.lightened(0.2), 0.0))
	p.color_ramp = ramp
	fly_layer.add_child(p)
	p.emitting = true
	get_tree().create_timer(1.0).timeout.connect(p.queue_free)

func _float_text(at: Vector2, text: String, color: Color, font_size: int) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.WHITE)
	l.add_theme_constant_override("outline_size", 12)
	l.size = Vector2(500, 100)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.position = at - Vector2(250, 50)
	l.pivot_offset = l.size / 2
	l.scale = Vector2(0.6, 0.6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fly_layer.add_child(l)
	var tw := create_tween()
	tw.tween_property(l, "scale", Vector2.ONE, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "position:y", l.position.y - 60, 0.5)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.5).set_delay(0.2)
	tw.tween_callback(l.queue_free)

func _on_booster(kind: String) -> void:
	if _blocked():
		return
	if kind == "magnet":
		_arm_magnet(not magnet_armed and int(state.boosters.get("magnet", 0)) > 0)
		return
	_arm_magnet(false)
	if kind == "extra_slot":
		_use_extra_slot()
		return
	if app and app.profile.booster_count(kind) + int(gifts.get(kind, 0)) <= 0:
		app.popups.booster_shortage(kind, func():
			app.save()
			_refresh_hud())
		return
	var used_before: int = state.boosters_used
	match kind:
		"undo":
			var r := state.undo()
			if r.ok:
				_animate_back(r.id, r.to)
				if int(r.twin) >= 0:
					_animate_back(int(r.twin), "board")
					get_tree().create_timer(FLY_TIME).timeout.connect(_tie_ribbons)
		"move_out":
			var r := state.move_out()
			if r.ok:
				display_tray = state.tray.duplicate()
				_layout_hold()
				_reflow(display_tray, [])
		"shuffle":
			var r := state.shuffle()
			if r.ok:
				for id in r.ids:
					var v: Control = views[id]
					var tw := create_tween()
					tw.tween_property(v, "scale", Vector2(0.0, 1.0), 0.12)
					tw.tween_callback(func(): v.type = state.tiles[id].type)
					tw.tween_property(v, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if state.boosters_used > used_before:
		sound.play("booster")
		sound.haptic("booster")
		if app:
			# Gifted uses go first; they never touch the inventory.
			var gifted := int(gifts.get(kind, 0)) > 0
			if _analytics():
				_analytics().booster_used(kind, gifted)
			if gifted:
				gifts[kind] = int(gifts[kind]) - 1
				_refresh_gift_tags()
			else:
				app.profile.use_booster(kind)
			app.save()
	_refresh_hud()

## Comeback gifts (producer 2026-11-09): a gift box opens in the middle of
## the board, the gifted booster icons fly to their buttons and the buttons
## keep a "送" tag while the gift lasts.
func _present_gifts() -> void:
	if state == null or state.is_finished():
		return
	sound.play("booster")
	var center := Vector2(540, _rect("board").get_center().y)
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.size = size
	fly_layer.add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0.25, 0.12, 0.1, 0.45)
	dim.size = Vector2(1080, 1920 + 2 * Kit.extra)
	dim.position = Vector2(0, -Kit.extra)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.modulate.a = 0.0
	layer.add_child(dim)
	var box := TextureRect.new()
	box.texture = Art.ui("starter_gift")
	box.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	box.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	box.size = Vector2(440, 440)
	box.pivot_offset = box.size / 2
	box.position = center - box.size / 2 - Vector2(0, 80)
	box.scale = Vector2.ZERO
	layer.add_child(box)
	# The gift art has an empty name plate across its lower part.
	var plate := Label.new()
	plate.text = "赠送"
	plate.size = Vector2(440, 100)
	plate.position = Vector2(0, 440 * 0.76 - 50)
	plate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plate.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	plate.add_theme_font_size_override("font_size", 60)
	plate.add_theme_color_override("font_color", Color("#C2185B"))
	box.add_child(plate)
	var note := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#FFF6E8")
	sb.border_color = Color("#FF8FB5")
	sb.set_border_width_all(6)
	sb.set_corner_radius_all(48)
	note.add_theme_stylebox_override("panel", sb)
	note.size = Vector2(760, 110)
	note.position = Vector2(540 - 380, box.position.y + 450)
	note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var nl := Label.new()
	nl.text = tr("送你 %d 个道具,本关可用") % gifts.size()
	nl.size = note.size
	nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nl.add_theme_font_size_override("font_size", 50)
	nl.add_theme_color_override("font_color", Color("#7A3E2E"))
	note.add_child(nl)
	note.modulate.a = 0.0
	layer.add_child(note)
	var tw := create_tween()
	tw.tween_property(dim, "modulate:a", 1.0, 0.2)
	tw.tween_property(box, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(note, "modulate:a", 1.0, 0.25)
	tw.tween_property(box, "rotation", 0.12, 0.08)
	tw.tween_property(box, "rotation", -0.12, 0.08)
	tw.tween_property(box, "rotation", 0.0, 0.08)
	tw.tween_callback(func():
		var i := 0
		for kind in gifts:
			var icon := TextureRect.new()
			icon.texture = Art.ui("icon_" + kind)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.size = Vector2(170, 170)
			icon.pivot_offset = icon.size / 2
			icon.position = center - icon.size / 2 - Vector2(0, 60)
			layer.add_child(icon)
			var b: Control = booster_buttons[kind].button
			var to: Vector2 = b.position + b.size / 2 - icon.size / 2
			var fw := create_tween()
			fw.tween_property(icon, "position", icon.position + Vector2((i * 2 - gifts.size() + 1) * 120, -120), 0.25).set_delay(i * 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			fw.tween_property(icon, "position", to, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			fw.parallel().tween_property(icon, "scale", Vector2(0.6, 0.6), 0.45)
			fw.tween_callback(func():
				icon.queue_free()
				var bt := create_tween()
				bt.tween_property(b, "scale", Vector2(1.18, 1.18), 0.1)
				bt.tween_property(b, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				_refresh_gift_tags()
				_refresh_hud())
			i += 1)
	tw.tween_interval(1.1)
	tw.tween_property(layer, "modulate:a", 0.0, 0.3)
	tw.tween_callback(layer.queue_free)

## A small pink "送" tag on each button whose gift is still unused.
func _refresh_gift_tags() -> void:
	for kind in ["undo", "move_out", "shuffle", "extra_slot"]:
		var left := int(gifts.get(kind, 0)) > 0
		if left and not gift_tags.has(kind):
			var tag := _plaque(Rect2(Vector2.ZERO, Vector2(84, 58)), Color("#FF5C93"), Color.WHITE, 38)
			tag.get_child(0).text = "送"
			tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tag.get_parent().move_child(tag, booster_buttons[kind].button.get_index() + 1)
			gift_tags[kind] = tag
		if gift_tags.has(kind):
			gift_tags[kind].visible = left
			var b: Control = booster_buttons[kind].button
			# By the button's place on screen: on Android the buttons sit in
			# their own fitted band (qa-121 73: the tag was 300 px off).
			gift_tags[kind].global_position = b.get_global_rect().position + Vector2(-22, -10) * b.get_global_transform().get_scale()

func _animate_back(id: int, to: String) -> void:
	var v: Control = views[id]
	for t in state.tiles.values():
		if t.has("fuse") and views.has(t.id):
			views[t.id].fuse = int(t.fuse) if t.place == "board" else -1
	display_tray = state.tray.duplicate()
	_reflow(display_tray, [])
	if to == "hold":
		_layout_hold()
		return
	var t: Dictionary = state.tiles[id]
	var start := v.global_position
	v.reparent(board_layer)
	v.global_position = start
	_fly(v, start, _board_pos(t), FLY_TIME, tile_px)
	get_tree().create_timer(FLY_TIME).timeout.connect(_restack)
	_refresh_cover(true)

func _restack() -> void:
	var board := state.board_tiles()
	board.sort_custom(_draw_before)
	for t in board:
		board_layer.move_child(views[t.id], -1)
	_order_ribbons()

func _layout_hold() -> void:
	var tw := create_tween()
	tw.tween_property(hud.hold, "modulate:a", 1.0 if not state.hold.is_empty() else 0.0, 0.15)
	for i in state.hold.size():
		var v: Control = views[state.hold[i]]
		var start := v.global_position
		v.reparent(fly_layer)
		v.global_position = start
		_fly(v, start, _hold_slot(i) - _tile_anchor(_hold_tile()), 0.22, _hold_tile())

func _refresh_cover(animate: bool) -> void:
	for t in state.board_tiles():
		var v: Control = views[t.id]
		if v.gift_closed and not state.gift_closed(t.id):
			_open_gift(int(t.gift), animate)
		var free := state.is_free(t.id)
		# Box tiles show their dessert once on top; mystery tiles stay hidden
		# until they are taken (see _pick).
		if free and v.blank:
			_reveal(v, animate)
		if t.has("gift"):
			# A shut gift is waiting on its neighbours, not buried: it only
			# darkens under tiles actually lying on it.
			free = not state.cover[t.id].any(func(c): return state.tiles[c].place == "board" and not BoardRules.beside(t, state.tiles[c]))
		var target := 0.0 if free else 1.0
		if animate and not is_equal_approx(v.dim, target):
			create_tween().tween_property(v, "dim", target, DIM_TIME)
		else:
			v.dim = target

## A gift's neighbours are gone: the box pops open and its three desserts
## show as a little pile.
func _open_gift(g: int, animate: bool) -> void:
	var top: Control = views[int(state.gift_top[g])]
	var pile: Array = state.board_tiles().filter(func(t): return t.has("gift") and int(t.gift) == g)
	if not animate:
		top.gift_closed = false
		for t in pile:
			views[t.id].visible = true
		return
	sound.play("unlock", 1.25)
	var tw := top.create_tween()
	tw.tween_property(top, "scale", Vector2(1.2, 0.85), 0.1)
	tw.tween_property(top, "scale", Vector2(0.9, 1.15), 0.1)
	tw.tween_callback(func():
		top.gift_closed = false
		for t in pile:
			var v: Control = views[t.id]
			v.visible = true
			if v != top:
				v.scale = Vector2(0.3, 0.3)
				v.create_tween().tween_property(v, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_burst(top.global_position - global_position + top.size / 2, Color("#FFD54F")))
	tw.tween_property(top, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## Flip a face-down tile (mystery or buried box tile) to show its dessert.
func _reveal(v: Control, animate: bool) -> void:
	if not animate:
		v.face_down = false
		v.blank = false
		return
	var tw := v.create_tween()
	tw.tween_property(v, "scale:x", 0.0, 0.12).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		v.face_down = false
		v.blank = false)
	tw.tween_property(v, "scale:x", 1.0, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## Three booster buttons, or four when the magnet was chosen for this level.
func _place_boosters() -> void:
	var with_magnet := state != null and int(state.boosters.get("magnet", 0)) > 0
	# The "+1 slot" key (#8) joins the row: four keys, five with the magnet.
	var keys := ["undo", "move_out", "shuffle", "extra_slot", "magnet"] if with_magnet else ["undo", "move_out", "shuffle", "extra_slot"]
	var side: float = layout.booster_size * (0.72 if with_magnet else 0.86)
	var y: float = layout.boosters_y + _band("boosters")
	booster_buttons.magnet.button.visible = with_magnet
	booster_buttons.magnet.badge.visible = with_magnet
	booster_buttons.magnet.label.visible = with_magnet
	for i in keys.size():
		var e: Dictionary = booster_buttons[keys[i]]
		var x: float = 1080.0 * (2 * i + 1) / (2.0 * keys.size())
		var c := Vector2(x, y)
		var k: float = side / float(layout.booster_size)
		var b: Control = e.button
		b.scale = Vector2.ONE
		b.size = Vector2(side, side)
		b.position = c - b.size / 2
		b.pivot_offset = b.size / 2
		for ic in b.get_children():
			if ic is TextureRect:
				ic.position = b.size * 0.2
				ic.size = b.size * 0.6
		e.badge.position = c + e.badge_at * k
		# Each name gets its own cell (#19: German names ran into each other).
		var cell: float = 1080.0 / keys.size() - 36.0  # room for the outline
		e.label.add_theme_font_size_override("font_size", int(_text_style("booster_text").get("size", 40)))
		_shrink_to_width(e.label, cell)
		e.label.size = Vector2(cell, 50)
		e.label.position = c + Vector2(-cell / 2.0, e.label_at.y * k)
	_fit_android_boosters()

func _fit_android_boosters() -> void:
	if _android_boosters == null:
		return
	var bounds := Rect2()
	for control: Control in _android_boosters.get_children():
		if control.visible:
			var rect := control.get_rect()
			bounds = bounds.merge(rect) if bounds.has_area() else rect
	Kit.fit_android_band(_android_boosters, bounds, Kit.band_shift(1.0), hud.tray.get_rect().end.y)

## Magnet chosen: the button glows and the next dessert tapped is pulled.
func _arm_magnet(on: bool) -> void:
	magnet_armed = on
	if not booster_buttons.has("magnet"):
		return
	var b: Control = booster_buttons.magnet.button
	if b.has_meta("pulse"):
		(b.get_meta("pulse") as Tween).kill()
		b.remove_meta("pulse")
		b.modulate = Color.WHITE
	if on:
		var tw := b.create_tween().set_loops()
		tw.tween_property(b, "modulate", Color(1.25, 1.2, 0.8), 0.35)
		tw.tween_property(b, "modulate", Color.WHITE, 0.35)
		b.set_meta("pulse", tw)
		_float_text(Vector2(540, 1180 + _band("hold_row")), "点选一块甜点,吸走同款3块", Color("#2E8B57"), 44)

## Magnet: the tapped dessert flies out with two of its kind, wherever they are.
func _use_magnet(id: int) -> void:
	if state.is_locked(id) or state.is_frozen(id) or state.is_domed(id) or state.gift_closed(id):
		# Stay armed: the player picks another dessert.
		sound.play("nope")
		sound.haptic("nope")
		app.toast("带锁或冰封的甜点吸不走" if not (state.is_domed(id) or state.gift_closed(id)) else "罩住或包着的甜点吸不走")
		return
	var r := state.magnet(id)
	_arm_magnet(false)
	if not r.ok:
		return
	_hide_hand()
	sound.play("booster")
	sound.haptic("booster")
	var center := Vector2(540, 1250 + _band("hold_row"))
	for tid in r.ids:
		var v: Control = views[tid]
		if v.face_down or v.blank:
			_reveal(v, true)
		v.fuse = -1
		v.cloche = -1
		_untie(tid)
		var start := v.global_position
		v.reparent(fly_layer)
		v.global_position = start
		_fly(v, start, center - Vector2(tile_px, tile_px) / 2, 0.45, tile_px)
	display_tray = state.tray.duplicate()
	_reflow(display_tray, [])
	_layout_hold()
	get_tree().create_timer(0.5).timeout.connect(func():
		for tid in r.ids:
			var v: Control = views[tid]
			var tw := v.create_tween()
			tw.tween_property(v, "scale", Vector2(0.2, 0.2), 0.2)
			tw.parallel().tween_property(v, "modulate:a", 0.0, 0.2)
			tw.tween_callback(v.queue_free)
			views.erase(tid)
		_burst(center, Color("#F48FB1"))
		sound.play("match")
		sound.haptic_match(1)
		_unlock(r.unlocked)
		_thaw(r.thawed)
		_lift(r.lifted)
		_wipe_jam(int(r.wiped))
		_tie_ribbons()
		_refresh_cover(true)
		_refresh_hud()
		if state.is_won():
			get_tree().create_timer(0.5).timeout.connect(_show_win))
	_refresh_hud()

## Debug captures: --demo=moveout parks three tray tiles, --demo=magnet pulls a
## buried dessert's triple, --demo=extra shows the eight-slot tray, --demo=fill
## puts six desserts in the tray, --demo=shuffle shuffles at once.
func _run_demo() -> void:
	if debug_demo == "shuffle":
		var before := {}
		for t in state.board_tiles():
			before[t.id] = t.type
		_on_booster("shuffle")
		var changed := state.board_tiles().filter(func(t): return before[t.id] != t.type).size()
		print("RESULT level=%d shuffle changed=%d of %d" % [levels[level_index].id, changed, before.size()])
		return
	if debug_demo == "extra":
		state.tray_size = GameState.TRAY_SIZE + 1
		_apply_tray_art()
	if debug_demo in ["moveout", "magnet", "extra", "fill"]:
		for i in (7 if debug_demo == "extra" else (6 if debug_demo == "fill" else 3)):
			for t in state.solution:
				if state.can_pick(t) and not state.tray.any(func(x): return int(state.tiles[x].type) == int(state.tiles[t].type)):
					_pick(t)
					break
		if debug_demo == "moveout":
			get_tree().create_timer(0.8).timeout.connect(_on_booster.bind("move_out"))
		elif debug_demo == "magnet":
			state.boosters.magnet = 1
			_place_boosters()
			_refresh_hud()
			get_tree().create_timer(0.8).timeout.connect(func():
				_on_booster("magnet")
				var deep: Dictionary = state.board_tiles().reduce(func(a, t): return t if int(t.layer) < int(a.layer) else a)
				get_tree().create_timer(0.8).timeout.connect(_use_magnet.bind(int(deep.id))))

func _unlock(ids: Array) -> void:
	if not ids.is_empty():
		sound.play("unlock")
	for id in ids:
		if not views.has(id):
			continue
		var v: Control = views[id]
		var tw := v.create_tween()
		tw.tween_property(v, "scale", Vector2(1.15, 1.15), 0.1)
		tw.tween_callback(func(): v.lock_id = -1)
		tw.tween_property(v, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_burst(v.global_position - global_position + v.size / 2, Color("#F2B233"))

## Draws the step badge of every candle on the board, each with its tile's
## own transform and shade, so it follows the tile's moves and pulses.
func _draw_step_badges() -> void:
	if board_layer == null:
		return
	var to_layer := badge_layer.get_global_transform().affine_inverse()
	for v in board_layer.get_children():
		if not v is TileView or not v.badge_outside or not v.is_visible_in_tree() or not v.shows_step_badge():
			continue
		badge_layer.draw_set_transform_matrix(to_layer * v.get_global_transform())
		v.draw_step_badge(badge_layer, v.current_shade() * v.modulate)
	badge_layer.draw_set_transform_matrix(Transform2D.IDENTITY)

## Candles show their remaining steps; the last three pulse as a warning.
func _burn(ids: Array) -> void:
	for id in ids:
		if not views.has(id):
			continue
		var v: Control = views[id]
		var left := int(state.tiles[id].fuse)
		v.fuse = left
		if left <= 3:
			var tw := v.create_tween()
			tw.tween_property(v, "scale", Vector2(1.08, 1.08), 0.08)
			tw.tween_property(v, "scale", Vector2.ONE, 0.12)

## Ice loses one level per cleared triple; at zero it shatters.
func _thaw(ids: Array) -> void:
	for id in ids:
		if not views.has(id):
			continue
		var v: Control = views[id]
		var left := int(state.tiles[id].get("ice", 0))
		var tw := v.create_tween()
		tw.tween_property(v, "rotation", 0.08, 0.05)
		tw.tween_property(v, "rotation", -0.08, 0.07)
		tw.tween_property(v, "rotation", 0.0, 0.05)
		tw.tween_callback(func(): v.ice = left)
		if left == 0:
			sound.play("unlock", 1.2)
			_burst(v.global_position - global_position + v.size / 2, Color("#A8DBFF"))

func refresh_language() -> void:
	theme.default_font = Art.font
	_show_level_title(int(levels[level_index].id))
	_place_boosters()
	_refresh_hud()

func _refresh_hud() -> void:
	_refresh_box_counts()
	var total := state.tiles.size()
	var done := total - state.remaining()
	var frac := float(done) / total
	var bar_rect := _rect("progress_bar")
	if hud.bar_fill is NinePatchRect:
		var fill: NinePatchRect = hud.bar_fill
		var vis: Array = layout.progress_fill_visible
		var pad := float(fill.texture.get_width() - vis[2])
		var inner: Rect2 = hud.bar_inner
		var shown: float = inner.size.x * frac / fill.scale.x
		var min_shown := float(vis[3])
		fill.visible = frac > 0.0
		create_tween().tween_property(fill, "size:x", maxf(shown, min_shown) + pad, 0.2)
	else:
		var fill_w := maxf(0.0, (bar_rect.size.x - 8) * frac)
		create_tween().tween_property(hud.bar_fill, "size:x", fill_w, 0.2)
	for i in 3:
		var threshold: float = (i + 1) / 3.0
		if layout.has("stars_x"):
			threshold = (float(layout.stars_x[i]) - bar_rect.position.x) / bar_rect.size.x
		var lit := frac >= threshold - 0.001
		var star: Control = hud.stars[i]
		if star is Label:
			star.add_theme_color_override("font_color", Color("#FFC233") if lit else Color("#D9C7B8"))
		elif lit != bool(star.get_meta("lit", false)):
			star.set_meta("lit", lit)
			_set_star_lit(star, lit)
	var enabled := {"undo": state.can_undo(), "move_out": state.can_move_out(), "shuffle": state.can_shuffle(), "extra_slot": _can_add_slot()}
	for key in booster_buttons:
		var entry: Dictionary = booster_buttons[key]
		if key == "magnet":
			var left := int(state.boosters.get("magnet", 0))
			_set_badge(entry.badge, str(left))
			entry.badge.visible = left > 0
			entry.button.disabled = left <= 0 or state.is_finished()
			entry.button.modulate.a = 1.0 if left > 0 else 0.55
			continue
		entry.button.disabled = not enabled[key]
		entry.button.modulate.a = 1.0 if enabled[key] else 0.55
		if key == "extra_slot" and not _can_add_slot():
			# Used this round (#17): grey and no "+", whatever the stock.
			entry.badge.visible = false
			entry.button.disabled = true
			entry.button.modulate.a = 0.55
			continue
		if app:
			var have: int = app.profile.booster_count(key) + int(gifts.get(key, 0))
			_set_badge(entry.badge, str(have) if have > 0 else "+")
			entry.badge.visible = true
			entry.button.disabled = not enabled[key] and have > 0
			entry.button.modulate.a = 1.0 if (enabled[key] or have <= 0) else 0.55
		else:
			_set_badge(entry.badge, str(int(state.boosters.get(key, 0))))
			entry.badge.visible = int(state.boosters.get(key, 0)) > 0
	if app and is_instance_valid(hud.get("coins")):
		var cl: Label = hud.coins.get_child(0)
		Kit.set_number(cl, str(app.profile.data.coins))
		cl.add_theme_font_size_override("font_size", int(_text_style("coin_text").get("size", 40)))
		_shrink_to_fit(cl)

func _unlit_star_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform vec3 tint = vec3(0.86, 0.76, 0.66);
uniform float amount = 1.0;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float g = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(mix(c.rgb, tint * (0.55 + 0.6 * g), amount), c.a);
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	return m

## Inner groove of the progress bar on screen, from the groove measured in the PNG.
func _progress_inner(bg_rect: Rect2) -> Rect2:
	var tex := Art.ui("progress_bg")
	var k := bg_rect.size.x / tex.get_width()
	var r: Array = layout.get("progress_inner_slot", [0, 0, tex.get_width(), tex.get_height()])
	return Rect2(bg_rect.position + Vector2(r[0], r[1]) * k, Vector2(r[2], r[3]) * k)

## Lit stars use the gold art at 1.2x after a pop; unlit stars are solid and muted.
func _set_star_lit(star: TextureRect, lit: bool) -> void:
	if lit:
		star.texture = Art.ui("star")
		star.material = null
		var tw := create_tween()
		tw.tween_property(star, "scale", Vector2(1.5, 1.5), 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(star, "scale", Vector2(1.2, 1.2), 0.18)
		_burst(star.global_position - global_position + star.size / 2, Color("#FFC233"))
	else:
		star.texture = Art.ui("star_off") if Art.ui("star_off") else Art.ui("star")
		star.material = null if Art.ui("star_off") else _unlit_star_material()
		star.scale = Vector2.ONE

# ---------------------------------------------------------------- "+1 slot" key (#8)

## Usable while the tray still has its seven slots and the round is on.
func _can_add_slot() -> bool:
	return state != null and not state.is_finished() and state.tray_size == GameState.TRAY_SIZE

## The key: a gifted or stocked use adds the eighth slot for this round; with
## none, the shortage prompt (watching an ad leads).
func _use_extra_slot() -> void:
	if not _can_add_slot():
		return
	var gifted := int(gifts.get("extra_slot", 0)) > 0
	if app and not gifted and app.profile.booster_count("extra_slot") <= 0:
		app.popups.booster_shortage("extra_slot", func():
			app.save()
			_refresh_hud())
		return
	_hide_slot_hint()
	state.tray_size = GameState.TRAY_SIZE + 1
	_apply_tray_art()
	for i in display_tray.size():
		var v: Control = views[display_tray[i]]
		var side := _tray_tile()
		var tw := create_tween().set_parallel()
		tw.tween_property(v, "size", Vector2(side, side), REFLOW_TIME)
		tw.tween_property(v, "global_position", global_position + _tray_slot(i) - _tile_anchor(side), REFLOW_TIME)
	sound.play("booster")
	sound.haptic("booster")
	if app:
		if _analytics():
			_analytics().booster_used("extra_slot", gifted)
		if gifted:
			gifts["extra_slot"] = int(gifts["extra_slot"]) - 1
			if int(levels[level_index].id) == 4:
				app.profile.data.slot_gift_given = true
			_refresh_gift_tags()
		else:
			app.profile.use_booster("extra_slot")
		app.save()
	_refresh_hud()

## First near-stuck moment of each attempt, once the move-out lesson is done.
func _slot_hint_due() -> bool:
	if app == null or autoplay or debug_demo != "" or slot_hinted or not _can_add_slot():
		return false
	return _near_stuck()

## The hand taps the "+1 slot" key (no dimmer, play goes on). Level 4's first
## time brings one free use (#8; counted as given once it is used).
func _show_slot_hint(attempt) -> void:
	if attempt != state or _blocked() or rescue_layer != null or not _slot_hint_due():
		return
	slot_hinted = true
	if int(levels[level_index].id) == 4 and not bool(app.profile.data.get("slot_gift_given", false)) and int(gifts.get("extra_slot", 0)) == 0:
		gifts["extra_slot"] = 1
		_refresh_gift_tags()
		_refresh_hud()
	var tex := Art.ui("tutorial_hand")
	if tex == null:
		return
	var b: Control = booster_buttons.extra_slot.button
	var pic := TextureRect.new()
	pic.texture = tex
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_SCALE
	var side: float = layout.get("hand_size", 170)
	pic.size = Vector2(side, side)
	var tip_px: Array = layout.get("hand_tip", [48, 28])
	var at := Vector2(tip_px[0], tip_px[1]) * side / tex.get_width()
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fly_layer.add_child(pic)
	var center := b.get_global_rect().get_center() - fly_layer.global_position
	var rest := center + Vector2(40, 46) - at
	pic.position = rest
	var tw := pic.create_tween().set_loops()
	tw.tween_property(pic, "position", center - at, 0.32).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.3)
	tw.tween_property(pic, "position", rest, 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_interval(0.2)
	slot_hand = pic

func _hide_slot_hint() -> void:
	if slot_hand:
		slot_hand.queue_free()
		slot_hand = null

# ---------------------------------------------------------------- rescue lesson

## Studio baseline 61 done our own way (producer 2026-12-03: no new rules or
## art, code only). From level 3 on, the first time the player is truly about
## to be stuck - one free tray slot, no pair in the tray that a takeable
## dessert completes, and move-out usable - the screen dims around the
## move-out key, which is free this once. Taught once per player.
func _rescue_due() -> bool:
	if app == null or autoplay or debug_demo != "" or state == null or state.is_finished():
		return false
	if int(levels[level_index].id) < 3 or bool(app.profile.data.get("rescue_taught", false)):
		return false
	return _near_stuck() and state.can_move_out()

## One free tray slot and no pair in the tray that a takeable dessert finishes.
func _near_stuck() -> bool:
	if state.capacity() - state.tray.size() != 1:
		return false
	var counts := {}
	for id in state.tray:
		var t := int(state.tiles[id].type)
		counts[t] = int(counts.get(t, 0)) + 1
	for id in state.tiles:
		if int(counts.get(int(state.tiles[id].type), 0)) >= 2 and state.tiles[id].place != "tray" and state.can_pick(id):
			return false
	return true

func _teach_rescue() -> void:
	if _blocked() or rescue_layer != null or not _rescue_due():
		return
	# Taught only once the player really moves out (#3): leaving now means
	# the lesson and its free use come back at the next near-stuck moment.
	gifts["move_out"] = int(gifts.get("move_out", 0)) + 1
	_hide_hand()
	_refresh_gift_tags()
	_refresh_hud()
	var e: Dictionary = booster_buttons.move_out
	var b: Control = e.button
	var dim := ColorRect.new()
	dim.color = Color(0.25, 0.12, 0.1, 0.62)
	dim.size = Vector2(1080, 1920 + 2 * Kit.extra)
	dim.position = Vector2(0, -Kit.extra)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.z_index = 50
	add_child(dim)
	rescue_layer = dim
	for c in [b, e.badge, e.label, gift_tags.get("move_out")]:
		if c is CanvasItem:
			rescue_raised.append([c, c.z_index])
			c.z_index = 51
	var key := b.get_global_rect()
	var center: Vector2 = key.get_center() - dim.global_position
	var tip := Label.new()
	tip.text = "用“移出”继续"
	tip.add_theme_font_size_override("font_size", 56)
	tip.add_theme_color_override("font_color", Color.WHITE)
	tip.add_theme_color_override("font_outline_color", Color("#C2185B"))
	tip.add_theme_constant_override("outline_size", 12)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tip.size = Vector2(1000, 90)
	# In the open strip above the tray, clear of the desserts in it.
	tip.position = Vector2(40, hud.tray.get_global_rect().position.y - dim.global_position.y - 120)
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.add_child(tip)
	var tex := Art.ui("tutorial_hand")
	if tex:
		var pic := TextureRect.new()
		pic.texture = tex
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_SCALE
		var side: float = layout.get("hand_size", 170)
		pic.size = Vector2(side, side)
		var tip_px: Array = layout.get("hand_tip", [48, 28])
		var at := Vector2(tip_px[0], tip_px[1]) * side / tex.get_width()
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.z_index = 2
		var rest := center + Vector2(40, 46) - at
		pic.position = rest
		dim.add_child(pic)
		var tw := pic.create_tween().set_loops()
		tw.tween_property(pic, "position", center - at, 0.32).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_interval(0.3)
		tw.tween_property(pic, "position", rest, 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_interval(0.2)
	else:
		var ring := PulseRing.new()
		ring.size = key.size
		ring.position = key.position - dim.global_position
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ring.z_index = 2
		dim.add_child(ring)
	sound.play("booster")
	# Only the move-out key answers while the lesson shows.
	dim.gui_input.connect(func(ev: InputEvent):
		var up: bool = (ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT and not ev.pressed) \
			or (ev is InputEventScreenTouch and not ev.pressed)
		# Android sends a touch and its emulated click for one tap: the first
		# ends the lesson, the second must not spend a use (qa-121 73).
		if rescue_layer != dim:
			return
		if up and b.get_global_rect().has_point(dim.get_global_transform() * ev.position):
			app.profile.data.rescue_taught = true
			_end_rescue()
			_on_booster("move_out"))

func _end_rescue() -> void:
	for pair in rescue_raised:
		if is_instance_valid(pair[0]):
			pair[0].z_index = pair[1]
	rescue_raised.clear()
	if rescue_layer:
		rescue_layer.queue_free()
		rescue_layer = null

# ---------------------------------------------------------------- tutorial hand

## A delayed level-1 hint checks again when it fires (#5): same attempt, first
## triple still not cleared, nothing open on top.
func _tutorial_hint(attempt) -> void:
	if attempt != state or tutorial_matched or not levels[level_index].get("tutorial", false):
		return
	_show_hand()

## Back from a popup (pause): the unfinished level-1 lesson shows its hand again.
func _resume_hint() -> void:
	get_tree().create_timer(0.15).timeout.connect(_tutorial_hint.bind(state))

func _show_hand() -> void:
	if _blocked() or state.is_finished() or state.solution.is_empty():
		return
	_hide_hand()
	var target: int = _tutorial_target() if levels[level_index].get("tutorial", false) else state.solution[0]
	if target < 0 or not state.is_free(target):
		return
	var tile_center := _board_pos(state.tiles[target]) + Vector2(tile_px, tile_px) / 2
	var tex := Art.ui("tutorial_hand")
	if not tex:
		hand = PulseRing.new()
		hand.size = Vector2(tile_px, tile_px)
		hand.position = _board_pos(state.tiles[target])
		hand.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fly_layer.add_child(hand)
		return
	hand = Control.new()
	hand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fly_layer.add_child(hand)
	var pic := TextureRect.new()
	pic.texture = tex
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_SCALE
	var side: float = layout.get("hand_size", 170)
	pic.size = Vector2(side, side)
	var tip_px: Array = layout.get("hand_tip", [48, 28])
	var tip := Vector2(tip_px[0], tip_px[1]) * side / tex.get_width()
	pic.pivot_offset = tip
	pic.position = -tip
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hand.add_child(pic)
	var press_tex := Art.ui("tutorial_hand_press")
	var rest := tile_center + Vector2(46, 52)
	hand.position = rest
	var tw := hand.create_tween().set_loops()
	tw.tween_property(hand, "position", tile_center, 0.32).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func():
		if press_tex: pic.texture = press_tex
		_tap_ripple(tile_center))
	tw.tween_property(pic, "scale", Vector2(0.88, 0.88), 0.08)
	tw.tween_property(pic, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func(): pic.texture = tex)
	tw.tween_interval(0.25)
	tw.tween_property(hand, "position", rest, 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_interval(0.2)

func _tap_ripple(at: Vector2) -> void:
	if hand == null:
		return
	var ring := PulseRing.new()
	ring.set_process(false)
	ring.size = Vector2(tile_px, tile_px) * 0.5
	ring.position = at - ring.size / 2
	ring.pivot_offset = ring.size / 2
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fly_layer.add_child(ring)
	var tw := ring.create_tween().set_parallel()
	tw.tween_property(ring, "scale", Vector2(2.2, 2.2), 0.4).set_ease(Tween.EASE_OUT)
	tw.tween_property(ring, "modulate:a", 0.0, 0.4)
	tw.chain().tween_callback(ring.queue_free)

## Tutorial hint: always guide a real triple. Continue the dessert already in
## the tray; otherwise start the one with the most free tiles (ties follow the
## winning order, so the hint stays on a winning path).
func _tutorial_target() -> int:
	var free_by_type := {}
	for id in state.solution:
		if state.is_free(id):
			var ty: int = int(state.tiles[id].type)
			if not free_by_type.has(ty):
				free_by_type[ty] = []
			free_by_type[ty].append(id)
	for tid in state.tray:
		var ty: int = int(state.tiles[tid].type)
		if free_by_type.has(ty):
			return free_by_type[ty][0]
	var best := -1
	var best_n := 0
	for ty in free_by_type:
		var n: int = free_by_type[ty].size()
		if n > best_n:
			best_n = n
			best = free_by_type[ty][0]
	return best

func _hide_hand() -> void:
	if hand:
		hand.queue_free()
		hand = null

# ---------------------------------------------------------------- popups

func _on_pause() -> void:
	if _blocked():
		return
	if app:
		var spends: bool = app.profile.level_costs_life(level_index + 1) and state.started() and not state.is_won()
		app.popups.pause(spends, _resume_hint, func(): _give_up("restart"), func(): _give_up("home"))
		return
	var sound_label := "声音:开" if sound.enabled else "声音:关"
	_open_popup("暂停", "", [["继续", _close_popup], ["重新开始", func(): start_level(level_index), "cream"], ["选择关卡", _open_level_select, "cream"], [sound_label, _toggle_sound, "cream"]])

func _toggle_sound() -> void:
	sound.set_enabled(not sound.enabled)
	var progress := _load_progress()
	progress["sound"] = sound.enabled
	_write_progress(progress)
	_close_popup()
	_on_pause()

func _open_level_select() -> void:
	_close_popup()
	var cols := 5
	var cell := 140.0
	var rows := ceili(levels.size() / float(cols))
	var panel: Control = _open_popup("选择关卡", "", [["返回", _close_popup, "cream"]], -1, rows * cell + 20)
	var unlocked := _unlocked()
	var top: float = panel.get_meta("body_top")
	var grid_w := cols * cell
	for i in levels.size():
		var b := Button.new()
		b.text = str(int(levels[i].id))
		b.size = Vector2(cell - 20, cell - 20)
		b.position = Vector2((panel.size.x - grid_w) / 2 + (i % cols) * cell + 10, top + (i / cols) * cell)
		b.add_theme_font_size_override("font_size", 50)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("#F48FB1") if i < unlocked else Color("#E8DCCF")
		sb.border_color = Color("#E05A87") if i < unlocked else Color("#D9C7B8")
		sb.set_border_width_all(5)
		sb.set_corner_radius_all(32)
		for st_name in ["normal", "hover", "pressed", "disabled"]:
			b.add_theme_stylebox_override(st_name, sb)
		b.add_theme_color_override("font_color", Color.WHITE)
		b.add_theme_color_override("font_outline_color", Color("#9C3219"))
		b.add_theme_constant_override("outline_size", 8)
		b.focus_mode = Control.FOCUS_NONE
		b.disabled = i >= unlocked
		b.pressed.connect(func(): start_level(i))
		panel.add_child(b)

## Highest level the player may start (all levels are open in this test build).
func _unlocked() -> int:
	if not OS.has_feature("store") and bool(_build_flags().get("unlock_all", false)):
		return levels.size()
	return clampi(int(_load_progress().get("unlocked", 1)), 1, levels.size())

func _build_flags() -> Dictionary:
	if not FileAccess.file_exists("res://data/build.json"):
		return {}
	return JSON.parse_string(FileAccess.get_file_as_string("res://data/build.json"))

func _load_progress() -> Dictionary:
	if not FileAccess.file_exists("user://progress.json"):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string("user://progress.json"))
	return d if d is Dictionary else {}

func _save_progress(unlocked: int) -> void:
	var progress := _load_progress()
	progress["unlocked"] = unlocked
	_write_progress(progress)

func _write_progress(progress: Dictionary) -> void:
	var f := FileAccess.open("user://progress.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(progress))

func _show_win() -> void:
	if autoplay or debug_demo != "":
		print("RESULT level=%d won" % levels[level_index].id)
	sound.play("win")
	sound.haptic("win")
	sound.duck(2.2)
	if app:
		var stars := state.stars()
		var tutorial_before := bool(app.profile.data.get("tutorial_done", true))
		var coins: int = app.profile.record_win(level_index + 1, stars, app.difficulty(level_index))
		if _analytics():
			_analytics().level_complete(int(levels[level_index].id), stars, state.boosters_used, int(app.profile.data.coins))
			if not tutorial_before and bool(app.profile.data.tutorial_done):
				_analytics().tutorial_complete()
		var chapter: Dictionary = app.profile.claim_chapter_chest(level_index + 1)
		app.save()
		_confetti()
		var last := level_index >= levels.size() - 1
		var idx := level_index
		# Leaving the first level's win is where the age question comes, before
		# the next level's start (13+ release; once only).
		var go_on := func():
			app.ask_age(func():
				# The last level's button says "play again" (#6): replay it.
				app.popups.level_start(idx if last else idx + 1))
		app.popups.win(level_index, stars, coins, func():
			if chapter.is_empty():
				go_on.call()
			else:
				app.popups.reward(chapter, go_on, "章节宝箱"))
		return
	var progress := int(_load_progress().get("unlocked", 1))
	_save_progress(maxi(progress, mini(level_index + 2, levels.size())))
	var stars := state.stars()
	var last := level_index >= levels.size() - 1
	var next_label := "再玩一次" if last else "下一关"
	var next_action := func(): start_level(0 if last else level_index + 1)
	_open_popup("过关!", "全部关卡完成!" if last else "", [[next_label, next_action]], stars)
	_confetti()

func _show_lose() -> void:
	if autoplay or debug_demo != "":
		print("RESULT level=%d lost reason=%s" % [levels[level_index].id, state.lose_reason()])
	sound.play("lose")
	sound.haptic("lose")
	if app:
		var reason: String = state.lose_reason()
		if _analytics():
			_analytics().level_lost(int(levels[level_index].id), reason)
		var texts := {"tray": ["托盘满了", "再想想顺序吧"], "candle": ["蜡烛烧完了", "下次早点把蜡烛拿走"], "stuck": ["没有可以拿的了", "冰块和锁挡住了去路"]}
		var tx: Array = texts.get(reason, texts.tray)
		# With the hold row already full (an earlier move-out) the revive takes back
		# the last pick instead (qa-121 73).
		var can_revive := revives_left > 0 and (state.can_undo() if reason == "candle" else (state.can_move_out() or state.can_undo()))
		# The same choice _revive() makes, so the prompt names the real action (#7).
		var by_undo: bool = state.can_undo() and (reason == "candle" or not state.can_move_out())
		get_tree().create_timer(0.35).timeout.connect(func():
			app.popups.lose(level_index, tx[0], tx[1], can_revive, _revive, _give_up,
				not revived and app.profile.in_protection(int(levels[level_index].id)), by_undo))
		return
	var tw := create_tween()
	var rest_x: float = hud.tray.position.x
	for i in 4:
		tw.tween_property(hud.tray, "position:x", rest_x + (14 if i % 2 == 0 else -14), 0.05)
	tw.tween_property(hud.tray, "position:x", rest_x, 0.05)
	var buttons := [["重新开始", func(): start_level(level_index)]]
	var titles := {"tray": ["托盘满了", "再想想顺序吧"], "candle": ["蜡烛烧完了", "下次早点把蜡烛拿走"], "stuck": ["没有可以拿的了", "冰块和锁挡住了去路"]}
	var reason: String = state.lose_reason()
	if state.can_undo():
		buttons.push_front(["用“撤回”救一下", func():
			_close_popup()
			var u := state.undo()
			if u.ok:
				_animate_back(u.id, u.to)
				_refresh_cover(true)
				_refresh_hud(), "green"])
	if state.can_move_out():
		buttons.push_front(["用“移出”继续", func():
			_close_popup()
			var r := state.move_out()
			if r.ok:
				display_tray = state.tray.duplicate()
				_layout_hold()
				_reflow(display_tray, [])
				_refresh_hud(), "green"])
	var text: Array = titles.get(reason, titles.tray)
	get_tree().create_timer(0.35).timeout.connect(func(): _open_popup(text[0], text[1], buttons))

## Popup built from the approved popup art (panel, ribbon, candy buttons).
## Each button entry is [label, callable] or [label, callable, "pink"|"green"|"cream"].
## Returns the panel so callers may add content; `body_height` reserves space
## for that content above the buttons.
## Revive after a loss: undo the burned-out candle pick, or park three tray tiles.
func _revive() -> void:
	revived = true
	revives_left -= 1
	if _analytics():
		_analytics().level_revived(int(levels[level_index].id))
	if state.can_undo() and (state.lose_reason() == "candle" or not state.can_move_out()):
		var u := state.undo()
		if u.ok:
			_animate_back(u.id, u.to)
	else:
		var r := state.move_out()
		if r.ok:
			display_tray = state.tray.duplicate()
			_layout_hold()
			_reflow(display_tray, [])
	_refresh_cover(true)
	_refresh_hud()

## Leaving a level without winning costs a life (outside the first levels).

func _give_up(where: String) -> void:
	_close_popup()
	# A stale button from the already-closed loss/pause must not open a second
	# recovery flow while its current start/lives popup is still active.
	if app.popups.is_open():
		return
	if (not state.is_won() and state.started()) or state.is_lost():
		var changed := false
		if not life_loss_recorded:
			if _analytics():
				_analytics().level_fail(int(levels[level_index].id))
			app.profile.lose_life(app.now(), level_index + 1)
			life_loss_recorded = true
			changed = true
		# Life settlement and retry gifts each belong to this attempt, not to
		# every later press on the same failed board after cancelling a popup.
		if state.is_lost() and not retry_failure_recorded:
			app.profile.note_failure(int(levels[level_index].id), state.lose_reason())
			retry_failure_recorded = true
			changed = true
		if changed:
			app.save()
	if where == "restart":
		app.popups.level_start(level_index)
	else:
		app.goto("home")

func _open_popup(title: String, subtitle: String, buttons: Array, stars := -1, body_height := 0.0) -> Control:
	_hide_hand()
	popup = Control.new()
	popup.size = size
	add_child(popup)
	var dimmer := ColorRect.new()
	var dim: Array = layout.get("popup_dim", [47, 11, 0, 0.69])
	dimmer.color = Color8(int(dim[0]), int(dim[1]), int(dim[2]), int(float(dim[3]) * 255))
	dimmer.position = Kit.screen_rect().position
	dimmer.size = Kit.screen_rect().size
	popup.add_child(dimmer)
	var pl: Dictionary = layout.popup
	var panel_w: float = pl.panel_width
	var panel := Control.new()
	panel.size = Vector2(panel_w, 400)
	popup.add_child(panel)
	var frame: Control
	if Art.ui("popup_panel"):
		var np := NinePatchRect.new()
		np.texture = Art.ui("popup_panel")
		var m: Array = pl.panel_nine_slice
		np.patch_margin_left = int(m[0]); np.patch_margin_right = int(m[1])
		np.patch_margin_top = int(m[2]); np.patch_margin_bottom = int(m[3])
		var vis: Array = pl.panel_visible
		var k: float = panel_w / float(vis[2])
		np.scale = Vector2(k, k)
		np.position = -Vector2(vis[0], vis[1]) * k
		frame = np
	else:
		var flat := Panel.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("#FFF9F0"); sb.border_color = Color("#F48FB1")
		sb.set_border_width_all(10); sb.set_corner_radius_all(48)
		flat.add_theme_stylebox_override("panel", sb)
		frame = flat
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(frame)
	# Title ribbon overlaps the panel's top edge.
	var ribbon_tex := Art.ui("popup_ribbon")
	var rb: Array = pl.ribbon_rect
	if ribbon_tex:
		var rr := Rect2(rb[0], rb[1], rb[2], rb[3])
		var ribbon := TextureRect.new()
		ribbon.texture = ribbon_tex
		ribbon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ribbon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ribbon.position = rr.position
		ribbon.size = rr.size
		ribbon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(ribbon)
		Kit.ribbon_title(panel, title, rr)
	else:
		var t := Label.new()
		t.text = title
		t.add_theme_font_size_override("font_size", 80)
		t.add_theme_color_override("font_color", Color("#E05A87"))
		t.size = Vector2(panel_w, 120)
		t.position = Vector2(0, 40)
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		panel.add_child(t)
	var y: float = pl.content_top
	if stars >= 0:
		var d: float = pl.star_size
		var gap: float = pl.star_gap
		for i in 3:
			var star := TextureRect.new()
			star.texture = Art.ui("star_off")
			star.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			star.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			star.size = Vector2(d, d)
			star.position = Vector2(panel_w / 2 + (i - 1) * gap - d / 2, y)
			star.pivot_offset = star.size / 2
			star.mouse_filter = Control.MOUSE_FILTER_IGNORE
			panel.add_child(star)
			if i < stars:
				var tw := create_tween()
				tw.tween_interval(0.3 + i * 0.18)
				tw.tween_callback(func(): star.texture = Art.ui("star"))
				tw.tween_property(star, "scale", Vector2(1.25, 1.25), 0.1)
				tw.tween_property(star, "scale", Vector2.ONE, 0.12)
		y += d + float(pl.block_gap)
	if subtitle != "":
		var st := Label.new()
		_apply_text_style(st, _text_style("popup_subtitle"))
		st.text = _balance_lines(tr(subtitle), st, panel_w - 160)
		# A line too wide wraps at full size (up to five lines, each written
		# line on its own) before the text is shrunk, so every introduction keeps one size (1.1.9).
		# Thai has no spaces and no break-anywhere rule: its lines stay as
		# written. Chinese and Japanese may break between any characters.
		if not Lang.code in NO_WRAP_LANGS:
			var wrap_font: Font = Art.font if Lang.code in Lang.COMPLEX_SCRIPTS else st.get_theme_font("font")
			st.text = "\n".join(wrap_subtitle(st.text, wrap_font, st.get_theme_font_size("font_size"), panel_w - 160, 5, tr(subtitle)))
		var lines := st.text.count("\n") + 1
		var lh: float = pl.subtitle_line
		if Lang.code in Lang.COMPLEX_SCRIPTS:
			st.clip_text = true
		st.size = Vector2(panel_w - 160, lh * lines)
		st.position = Vector2(80, y)
		st.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		st.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		if Lang.code in Lang.COMPLEX_SCRIPTS:
			panel.add_child(st)
			_shrink_to_fit(st)
		else:
			_shrink_to_fit(st)
			panel.add_child(st)
		y += lh * lines + float(pl.block_gap)
	panel.set_meta("body_top", y)
	y += body_height
	for entry in buttons:
		var style: String = entry[2] if entry.size() > 2 else "pink"
		var b := _pill_button(entry[0], style, Vector2(pl.button_width, pl.button_height))
		b.position = Vector2((panel_w - b.size.x) / 2, y)
		b.pressed.connect(entry[1])
		panel.add_child(b)
		y += b.size.y + float(pl.button_gap)
	panel.size.y = y - float(pl.button_gap) + float(pl.bottom_pad)
	if frame is NinePatchRect:
		# Visible frame maps onto the panel; keep the PNG's transparent padding outside it.
		var tex := Art.ui("popup_panel")
		var vis: Array = pl.panel_visible
		frame.size = panel.size / frame.scale.x + Vector2(tex.get_width() - float(vis[2]), tex.get_height() - float(vis[3]))
	else:
		frame.size = panel.size
	panel.position = (size - panel.size) / 2 + Vector2(0, float(pl.get("center_offset_y", 40)))
	panel.pivot_offset = panel.size / 2
	panel.scale = Vector2(0.7, 0.7)
	panel.modulate.a = 0.0
	var tw2 := create_tween().set_parallel()
	tw2.tween_property(panel, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw2.tween_property(panel, "modulate:a", 1.0, 0.15)
	if debug_press_first and not buttons.is_empty():
		var first: Callable = buttons[0][1]
		get_tree().create_timer(1.0).timeout.connect(func():
			if _blocked():
				print("debug: pressing ", buttons[0][0])
				first.call())
	return panel

## Candy pill button from the approved art: stretched horizontally by nine-slice.
func _pill_button(label: String, style: String, sz: Vector2) -> BaseButton:
	var tex := Art.ui("button_pill_" + style)
	var b := TextureButton.new()
	b.size = sz
	b.pivot_offset = sz / 2
	b.focus_mode = Control.FOCUS_NONE
	b.button_down.connect(func(): create_tween().tween_property(b, "scale", Vector2(0.94, 0.94), 0.06))
	b.button_up.connect(func(): create_tween().tween_property(b, "scale", Vector2.ONE, 0.1).set_trans(Tween.TRANS_BACK))
	if tex:
		# Height fits the button; width stretches through the nine-slice middle,
		# so the round caps keep their drawn shape for every style.
		var pm: Dictionary = layout.popup.pill[style]
		var vis: Array = pm.visible
		var nine: Array = pm.nine
		var k: float = sz.y / float(vis[3])
		var np := NinePatchRect.new()
		np.texture = tex
		np.patch_margin_left = int(nine[0]); np.patch_margin_right = int(nine[1])
		np.patch_margin_top = int(nine[2]); np.patch_margin_bottom = int(nine[3])
		np.scale = Vector2(k, k)
		np.position = -Vector2(vis[0], vis[1]) * k
		np.size = Vector2(sz.x / k + (tex.get_width() - float(vis[2])), tex.get_height())
		np.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(np)
	var l := Label.new()
	l.text = label
	if Lang.code in Lang.COMPLEX_SCRIPTS:
		l.clip_text = true
	l.size = sz - Vector2(60, 12)
	l.position = Vector2(30, 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_apply_text_style(l, _text_style("pill_text_cream" if style == "cream" else "pill_text"))
	if Lang.code in Lang.COMPLEX_SCRIPTS:
		b.add_child(l)
		_shrink_to_fit(l)
	else:
		_shrink_to_fit(l)
		b.add_child(l)
	return b

## Reduce a label's font size until its text fits its box.
## A one-line text too wide for `width` is split in two near the middle
## (at a space, or between CJK characters but never before punctuation),
## so it keeps its size instead of shrinking.
func _balance_lines(text: String, l: Label, width: float) -> String:
	if "\n" in text:
		return text
	var fs := l.get_theme_font_size("font_size")
	var font := Art.font if Lang.code in Lang.COMPLEX_SCRIPTS else l.get_theme_font("font")
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x <= width:
		return text
	if Lang.code == "th":
		var paragraph := TextParagraph.new()
		paragraph.width = width
		paragraph.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND
		paragraph.add_string(text, font, fs, "th")
		var lines := PackedStringArray()
		for i in paragraph.get_line_count():
			var line := paragraph.get_line_range(i)
			lines.append(text.substr(line.x, line.y - line.x).strip_edges())
		return "\n".join(lines)
	var mid := text.length() / 2
	if " " in text:
		var best := -1
		for i in text.length():
			if text[i] == " " and (best < 0 or absi(i - mid) < absi(best - mid)):
				best = i
		return text.substr(0, best) + "\n" + text.substr(best + 1)
	while mid < text.length() - 1 and text[mid] in "，。、！？；：…）」』,.!?":
		mid += 1
	return text.substr(0, mid) + "\n" + text.substr(mid)

## `text` as lines at size `fs` within `width`: kept as given when every
## line fits, else re-flowed as one paragraph at word breaks (characters for
## text without spaces); kept as given if that needs more than `max_lines`.
## The popup subtitle as lines that fit `width` at size `fs`: the shown
## lines (`text`) when they all fit; else each line of the translation
## (`source`, default `text`) wrapped on its own at word breaks (characters
## where there are no spaces), so a sentence break the translator wrote stays
## a line break (1.1.9: "...can't be taken / Match the dessert..."); if that
## needs more than `max_lines`, the whole translation wrapped as one
## paragraph; if that does too, the shown lines, left to the shrink.
## Introductions in these languages keep the translator's lines: Thai has
## no spaces and may not break between any two characters.
const NO_WRAP_LANGS := ["th"]
## Never at the start of a line when breaking between characters.
const NO_LINE_START := ",.!?;:)，。！？、；：）」』ー～…"

static func wrap_subtitle(text: String, font: Font, fs: int, width: float, max_lines: int, source := "") -> PackedStringArray:
	var given := text.split("\n")
	var fits := true
	for line in given:
		if font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width:
			fits = false
	if fits:
		return given
	var src := source if source != "" else text
	var out := PackedStringArray()
	for sentence in src.split("\n"):
		out.append_array(_wrap_words(sentence, font, fs, width))
	if out.size() <= max_lines:
		return out
	out = _wrap_words((" " if " " in src else "").join(src.split("\n")), font, fs, width)
	return out if out.size() <= max_lines else given

## Greedy word wrap at `width`, then the narrowest width that still gives as
## many lines, so the lines come out even (no lone last word).
static func _wrap_words(sentence: String, font: Font, fs: int, width: float) -> PackedStringArray:
	var out := _wrap_greedy(sentence, font, fs, width)
	if out.size() < 2:
		return out
	var lo := width * 0.4
	var hi := width
	for i in 12:
		var mid := (lo + hi) / 2
		if _wrap_greedy(sentence, font, fs, mid).size() <= out.size():
			hi = mid
		else:
			lo = mid
	return _wrap_greedy(sentence, font, fs, hi)

static func _wrap_greedy(sentence: String, font: Font, fs: int, width: float) -> PackedStringArray:
	var spaced := " " in sentence
	var parts: PackedStringArray = sentence.split(" ", false) if spaced else PackedStringArray(Array(sentence.split("")))
	var out := PackedStringArray()
	var cur := ""
	for w in parts:
		var trial := w if cur == "" else (cur + (" " if spaced else "") + w)
		if cur != "" and not (not spaced and NO_LINE_START.contains(w)) and font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > width:
			out.append(cur)
			cur = w
		else:
			cur = trial
	if cur != "":
		out.append(cur)
	return out

## Shrinks a label's font until its widest line (outline included) fits
## `w`; the label's own size can't be trusted, it grows to fit its text.
func _shrink_to_width(l: Label, w: float) -> void:
	if Lang.code in Lang.COMPLEX_SCRIPTS:
		Kit.shrink_to_fit(l, w - float(l.get_theme_constant("outline_size")))
		return
	var fs := l.get_theme_font_size("font_size")
	var font := l.get_theme_font("font")
	var widest := 0.0
	for line in tr(l.text).split("\n"):
		widest = maxf(widest, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	widest += float(l.get_theme_constant("outline_size"))
	if widest > w and widest > 0:
		l.add_theme_font_size_override("font_size", int(fs * w / widest))

func _shrink_to_fit(l: Label) -> void:
	if Lang.code in Lang.COMPLEX_SCRIPTS:
		Kit.shrink_to_fit(l, l.size.x, l.size.y)
		return
	var fs := l.get_theme_font_size("font_size")
	var font := l.get_theme_font("font")
	var widest := 0.0
	for line in tr(l.text).split("\n"):
		widest = maxf(widest, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	if widest > l.size.x and widest > 0:
		l.add_theme_font_size_override("font_size", int(fs * l.size.x / widest))

func _close_popup() -> void:
	if popup:
		popup.queue_free()
		popup = null

func _confetti() -> void:
	# One emitter per confetti slice; falls in front of the win popup.
	var host: Node = app.popup_layer if app else self
	for i in 4:
		var p := CPUParticles2D.new()
		p.z_index = 100
		p.position = Vector2(540, -30 - Kit.extra)
		p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		p.emission_rect_extents = Vector2(560, 10)
		p.amount = 26
		p.lifetime = 3.2
		p.direction = Vector2(0, 1)
		p.spread = 25.0
		p.initial_velocity_min = 180.0
		p.initial_velocity_max = 420.0
		p.gravity = Vector2(0, 240)
		p.angular_velocity_min = -300.0
		p.angular_velocity_max = 300.0
		p.angle_min = 0.0
		p.angle_max = 360.0
		p.one_shot = true
		p.explosiveness = 0.35
		var t: Texture2D = Art.ui("confetti_%d" % (i + 1))
		if t:
			p.texture = t
			p.scale_amount_min = 0.7
			p.scale_amount_max = 1.1
		else:
			p.scale_amount_min = 10.0
			p.scale_amount_max = 18.0
			p.color = [Color("#F48FB1"), Color("#FFC233"), Color("#7CC8B4"), Color("#B39DDB")][i]
		host.add_child(p)
		p.emitting = true
		get_tree().create_timer(3.8).timeout.connect(p.queue_free)

# ---------------------------------------------------------------- debug capture

func _process(delta: float) -> void:
	_sync_header()
	if badge_layer:
		badge_layer.queue_redraw()
	if autoplay and not _blocked() and not state.is_finished() and Time.get_ticks_msec() / 1000.0 >= busy_until:
		autoplay_clock += delta
		if autoplay_clock >= 0.45 and not state.solution.is_empty():
			autoplay_clock = 0.0
			if autoplay_random:
				var free: Array = state.board_tiles().filter(func(t): return state.can_pick(t.id))
				if not free.is_empty():
					_pick(free[state.rng.randi_range(0, free.size() - 1)].id)
			else:
				_pick(state.solution[0])
	if capture_dir != "":
		capture_clock += delta
		if capture_clock >= capture_every:
			capture_clock = 0.0
			var img := get_viewport().get_texture().get_image()
			img.save_png("%s/frame_%04d.png" % [capture_dir, capture_index])
			capture_index += 1
