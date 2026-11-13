extends Node
## Ads behind one interface. On Android with the AdMob plugin the ads are
## real (admob_backend.gd: consent form, then rewarded and interstitial ads);
## elsewhere a mock shows a short "ad playing" overlay, then reports the
## result. Both keep the same two calls and the same callbacks.

signal ad_finished(placement: String, rewarded: bool)

const MOCK_SECONDS := 2.0

var overlay_parent: Control
var fail_next := false          # testing: make the next ad fail to load
var busy := false
## Returns true when the player bought "remove ads": rewarded ads then grant
## at once and interstitials are skipped.
var ad_free := Callable()
var backend: Node              # AdMob, when the native plugin is there

## Starts real ads where the AdMob plugin is built in (Android).
func setup() -> void:
	if OS.get_name() != "Android" or not Engine.has_singleton("PoingGodotAdMob"):
		return
	backend = load("res://scripts/services/admob_backend.gd").new()
	add_child(backend)
	backend.start()

## Whether settings should show "Privacy options" (consent may be changed).
func privacy_options_required() -> bool:
	return backend != null and backend.privacy_options_required()

func show_privacy_options() -> void:
	if backend:
		backend.show_privacy_options()

func _skip() -> bool:
	return ad_free.is_valid() and bool(ad_free.call())

## Rewarded video. `done` is called with true only when the reward is earned.
func show_rewarded(placement: String, done: Callable) -> void:
	if busy:
		return
	if _skip():
		ad_finished.emit(placement, true)
		done.call(true)
		return
	if fail_next:
		fail_next = false
		_toast("广告加载失败,请稍后再试")
		done.call(false)
		return
	if backend:
		_real(placement, done)
		return
	_play(placement, done, true)

## Interstitial between levels; `done` always runs afterwards.
func show_interstitial(done: Callable) -> void:
	if busy or _skip():
		done.call()
		return
	if backend:
		busy = true
		_mute(true)
		backend.show_interstitial(func():
			_mute(false)
			busy = false
			ad_finished.emit("interstitial", false)
			done.call())
		return
	_play("interstitial", func(_ok): done.call(), false)

func _real(placement: String, done: Callable) -> void:
	if not backend.has_rewarded():
		backend.show_rewarded(func(_e): pass)    # starts loading one
		_toast("广告加载失败,请稍后再试")
		done.call(false)
		return
	busy = true
	_mute(true)
	backend.show_rewarded(func(earned: bool):
		_mute(false)
		busy = false
		ad_finished.emit(placement, earned)
		done.call(earned))

## Game sound off while an ad plays its own.
func _mute(on: bool) -> void:
	AudioServer.set_bus_mute(0, on)

func _play(placement: String, done: Callable, rewarded: bool) -> void:
	busy = true
	var o := Control.new()
	o.size = Vector2(1080, 1920)
	o.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.06, 0.1, 0.94)
	var extra: float = preload("res://scripts/ui/kit.gd").extra
	bg.position = Vector2(0, -extra)
	bg.size = Vector2(1080, 1920 + 2 * extra)
	o.add_child(bg)
	var l := Label.new()
	l.text = "广告播放中…\n(测试版模拟广告)"
	l.size = Vector2(1080, 300)
	l.position = Vector2(0, 800)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 56)
	l.add_theme_color_override("font_color", Color.WHITE)
	o.add_child(l)
	overlay_parent.add_child(o)
	get_tree().create_timer(MOCK_SECONDS).timeout.connect(func():
		o.queue_free()
		busy = false
		ad_finished.emit(placement, rewarded)
		done.call(true))

func _toast(text: String) -> void:
	if overlay_parent and overlay_parent.has_method("toast"):
		overlay_parent.toast(text)
