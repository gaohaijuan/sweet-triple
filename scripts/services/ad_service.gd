extends Node
## One interface for native WeChat ads, Android AdMob and desktop mock ads.
## WeChat rewards require the native completed-video response; no mock fallback.

class NativeAdInputBlock extends Control:
	func _input(_event: InputEvent) -> void:
		get_viewport().set_input_as_handled()

signal ad_finished(placement: String, rewarded: bool)

const MOCK_SECONDS := 2.0

var overlay_parent: Control
var fail_next := false          # testing: make the next ad fail to load
var busy := false
## Returns true when the player bought "remove ads": rewarded ads then grant
## at once and interstitials are skipped.
var ad_free := Callable()
var backend: Node
var _wechat_backend := false
var _was_muted := false
var _muting := false
var _input_block: Control

## Select the platform backend without requesting or showing an ad at startup.
func setup() -> void:
	if OS.has_feature("wechat"):
		_wechat_backend = true
		backend = load("res://scripts/services/wechat_ad_backend.gd").new()
		add_child(backend)
		backend.start()
		return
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
		done.call(false)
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
		_block_game_input(true)
		backend.show_interstitial(func():
			_block_game_input(false)
			_mute(false)
			busy = false
			ad_finished.emit("interstitial", false)
			done.call())
		return
	_play("interstitial", func(_ok): done.call(), false)

func _real(placement: String, done: Callable) -> void:
	if not _wechat_backend and not backend.has_rewarded():
		backend.show_rewarded(func(_e): pass)    # starts loading one
		_toast("广告加载失败,请稍后再试")
		done.call(false)
		return
	busy = true
	_mute(true)
	_block_game_input(true)
	backend.show_rewarded(func(earned: bool):
		_block_game_input(false)
		_mute(false)
		busy = false
		ad_finished.emit(placement, earned)
		if _wechat_backend and not earned:
			_wechat_failure_toast()
		done.call(earned))

## Game sound off while an ad plays its own.
func _mute(on: bool) -> void:
	if on and not _muting:
		_was_muted = AudioServer.is_bus_mute(0)
		_muting = true
		AudioServer.set_bus_mute(0, true)
	elif not on and _muting:
		AudioServer.set_bus_mute(0, _was_muted)
		_muting = false

## This transparent Control blocks only game input while the native SDK is
## loading/showing. It cannot intercept the separate WeChat advertising UI.
func _block_game_input(on: bool) -> void:
	if not on:
		if is_instance_valid(_input_block):
			_input_block.hide()
			_input_block.set_process_input(false)
			_input_block.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_input_block.queue_free()
		_input_block = null
		return
	if not _wechat_backend or is_instance_valid(_input_block) or not is_instance_valid(overlay_parent):
		return
	_input_block = NativeAdInputBlock.new()
	_input_block.name = "WechatAdInputBlock"
	_input_block.mouse_filter = Control.MOUSE_FILTER_STOP
	_input_block.z_index = 4096
	_input_block.process_mode = Node.PROCESS_MODE_ALWAYS
	var extra: float = preload("res://scripts/ui/kit.gd").extra
	_input_block.position = Vector2(0, -extra)
	_input_block.size = Vector2(1080, 1920 + 2 * extra)
	overlay_parent.add_child(_input_block)

func _wechat_failure_toast() -> void:
	var reason := str(backend.last_reason)
	if reason == "cancelled":
		_toast("完整观看广告后可领取奖励")
	elif reason == "unconfigured":
		_toast("广告暂未开放，请稍后再试")
	elif reason == "unsupported":
		_toast("当前环境暂不支持广告，请用手机微信体验")
	else:
		_toast("广告加载失败,请稍后再试")

func _exit_tree() -> void:
	_block_game_input(false)
	_mute(false)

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
	if is_instance_valid(overlay_parent) and overlay_parent.has_method("toast"):
		overlay_parent.toast(text)
