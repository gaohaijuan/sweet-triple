extends Node
## One interface for native WeChat ads and Android AdMob.

class NativeAdInputBlock extends Control:
	func _input(_event: InputEvent) -> void:
		get_viewport().set_input_as_handled()

signal ad_finished(placement: String, rewarded: bool)

var overlay_parent: Control
var busy := false
## Returns true when the player bought "remove ads": rewarded ads then grant
## at once and interstitials are skipped.
var ad_free := Callable()
var backend: Node
var _wechat_backend := false
var _booster_test := false
var _was_muted := false
var _muting := false
var _input_block: Control

## Select the platform backend without requesting or showing an ad at startup.
func setup(enabled := true) -> void:
	if OS.has_feature("wechat"):
		_wechat_backend = true
		backend = load("res://scripts/services/wechat_ad_backend.gd").new()
		add_child(backend)
		backend.start()
		return
	if OS.get_name() != "Android" or not Engine.has_singleton("PoingGodotAdMob"):
		return
	_booster_test = OS.is_debug_build() and OS.has_feature("admob_rewarded_test")
	if not enabled and not _booster_test:
		return
	backend = load("res://scripts/services/admob_backend.gd").new()
	add_child(backend)
	if _booster_test:
		backend.start_rewarded_test()
	else:
		backend.start()

## Whether settings should show "Privacy options" (consent may be changed).
func privacy_options_required() -> bool:
	return backend != null and backend.privacy_options_required()

func show_privacy_options() -> void:
	if backend:
		backend.show_privacy_options()

func _skip() -> bool:
	return ad_free.is_valid() and bool(ad_free.call())

func can_offer_rewarded(placement := "") -> bool:
	return backend != null and (not _booster_test or placement == "booster")

## Reward only the native playback completion. A hidden or stale button
## cannot yield a free reward when the ad backend is unavailable.
func show_rewarded(placement: String, done: Callable) -> void:
	if busy or not can_offer_rewarded(placement):
		done.call(false)
		return
	_real(placement, done)

## Interstitial between levels; done always runs afterwards.
func show_interstitial(done: Callable) -> void:
	if busy or _booster_test or _skip() or backend == null:
		done.call()
		return
	busy = true
	_mute(true)
	_block_game_input(true)
	backend.show_interstitial(func():
		_block_game_input(false)
		_mute(false)
		busy = false
		ad_finished.emit("interstitial", false)
		done.call())

func _real(placement: String, done: Callable) -> void:
	if not _wechat_backend and not backend.has_rewarded():
		backend.show_rewarded(func(_e): pass)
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

func _toast(text: String) -> void:
	if is_instance_valid(overlay_parent) and overlay_parent.has_method("toast"):
		overlay_parent.toast(text)
