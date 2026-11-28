extends Node
## One optional rewarded-video task. The app owns it across shop rebuilds.

const Profile = preload("res://scripts/meta/profile.gd")
const WATCH_TIMEOUT := 180.0

enum State { READY, UNAVAILABLE, WATCHING, FULL, RETRY }
signal changed
signal credited
signal feedback(message: String)

var visible_in_shop := false
var _profile: Profile
var _backend: Node
var _simulate: Callable
var _today: Callable = Time.get_date_string_from_system
var _request := 0
var _watching := false
var _earned_day := ""
var _last_day := ""
var _poll_elapsed := 0.0

func setup(profile: Profile, show_task: bool, allow_android_ads: bool, simulate := Callable()) -> void:
	_profile = profile
	visible_in_shop = show_task
	if not show_task:
		set_process(false)
		return
	_simulate = simulate
	_last_day = _day()
	if not allow_android_ads or profile.ads_off or not Engine.has_singleton("PoingGodotAdMob"):
		return
	var settings = JSON.parse_string(FileAccess.get_file_as_string("res://data/ads.json"))
	if not settings is Dictionary:
		return
	var app_id := String(settings.get("app_id", "")).strip_edges()
	var unit := String(settings.get("rewarded", "")).strip_edges()
	if not _valid_rewarded_config(app_id, unit, OS.is_debug_build()):
		return
	_backend = load("res://scripts/services/admob_backend.gd").new()
	add_child(_backend)
	_backend.rewarded_availability_changed.connect(func(): changed.emit())
	_backend.start_rewarded_only(unit)

static func _valid_rewarded_config(app_id: String, unit: String, debug_build: bool) -> bool:
	var app_pattern := RegEx.create_from_string("^ca-app-pub-[0-9]{16}~[0-9]{10}$")
	var unit_pattern := RegEx.create_from_string("^ca-app-pub-[0-9]{16}/[0-9]{10}$")
	var test_publisher := "ca-app-pub-3940256099942544"
	return app_pattern.search(app_id) != null and unit_pattern.search(unit) != null \
		and app_id.get_slice("~", 0) == unit.get_slice("/", 0) \
		and (not unit.begins_with(test_publisher) or debug_build)

func _day() -> String:
	return String(_today.call())

func limit() -> int:
	return int(_profile.economy.ad_limits.free_coins)

func amount() -> int:
	return int(_profile.economy.ad_free_coins)

func is_simulated() -> bool:
	return _simulate.is_valid()

func remaining() -> int:
	return _profile.daily_coin_ads_left(_day())

func state() -> State:
	if not _earned_day.is_empty():
		return State.RETRY
	if _watching:
		return State.WATCHING
	if remaining() <= 0:
		return State.FULL
	if not _simulate.is_valid() and (_profile.ads_off or _backend == null or not _backend.can_show_coin_rewarded()):
		return State.UNAVAILABLE
	return State.READY

func activate() -> void:
	match state():
		State.RETRY:
			_commit_reward()
		State.READY:
			_request += 1
			_watching = true
			var request := _request
			var completion := _completed.bind(request)
			changed.emit()
			if _simulate.is_valid():
				_simulate.call(completion)
			else:
				get_tree().create_timer(WATCH_TIMEOUT, true, false, true).timeout.connect(
					func(): _completed("failed", request))
				_backend.show_coin_rewarded(completion)

func _completed(result: String, request: int) -> void:
	if not _watching or request != _request:
		return
	_watching = false
	if result == "earned" and (_simulate.is_valid() or not _profile.ads_off):
		_earned_day = _day()
		_commit_reward()
		return
	if result == "cancelled":
		feedback.emit("完整观看广告后可领取奖励")
	elif result == "failed":
		feedback.emit("广告播放失败，请稍后重试")
	else:
		feedback.emit("广告暂不可用")
	changed.emit()

func _commit_reward() -> void:
	if _profile.daily_coin_ads_left(_earned_day) <= 0:
		_earned_day = ""
		feedback.emit("今日次数已用完")
	elif _profile.claim_daily_coin_ad(_earned_day):
		_earned_day = ""
		credited.emit()
	else:
		feedback.emit("金币未保存，请重试领取")
	changed.emit()

func privacy_options_required() -> bool:
	return _backend != null and _backend.privacy_options_required()

func show_privacy_options() -> void:
	if _backend != null:
		_backend.show_privacy_options()

func _process(delta: float) -> void:
	_poll_elapsed += delta
	if _poll_elapsed >= 1.0:
		_poll_elapsed = 0.0
		_refresh_day()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED and visible_in_shop:
		_refresh_day()

func _refresh_day() -> void:
	var today := _day()
	if today != _last_day:
		_last_day = today
		changed.emit()
