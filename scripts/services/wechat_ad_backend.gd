extends Node
## Native WeChat requests use the engine's temporary in-memory filesystem.
## Reward decisions come only from the matching native close callback.

const BASE := "/tmp/sweet-triple-wechat"
const MAX_SEQUENCE := 2147483647
const ACK_TIMEOUT_MS := 10000

var last_reason := ""
var busy := false
var _host_path := BASE + "/ads-host.json"
var _game_path := BASE + "/ads-game.json"
var _host: Dictionary = {}
var _sequence := 0
var _pending_type := ""
var _pending_done := Callable()
var _requested_at := 0
var _acknowledged := false
var _poll_clock := 0.0
var _started := false

func start() -> void:
	_started = true
	_read_host()
	_sequence = _host_sequence("requestSeq")
	set_process(true)

func privacy_options_required() -> bool:
	return false

func show_privacy_options() -> void:
	pass

func has_rewarded() -> bool:
	_read_host()
	return _available("rewarded")

func show_rewarded(done: Callable) -> void:
	_request("rewarded", done)

func show_interstitial(done: Callable) -> void:
	_request("interstitial", func(_ok: bool): done.call())

func _available(kind: String) -> bool:
	var status: Variant = _host.get(kind)
	return _started and not busy and not _host.is_empty() and _host.get("visible") == true and status is Dictionary and status.get("configured") == true and status.get("supported") == true and status.get("available") == true

func _request(kind: String, done: Callable) -> void:
	if busy:
		last_reason = "busy"
		done.call(false)
		return
	_read_host()
	if not _available(kind):
		last_reason = _unavailable_reason(kind)
		done.call(false)
		return
	_sequence = maxi(_sequence, _host_sequence("requestSeq"))
	if _sequence >= MAX_SEQUENCE:
		last_reason = "bridge_unavailable"
		done.call(false)
		return
	_sequence += 1
	var file := FileAccess.open(_game_path, FileAccess.WRITE)
	if file == null:
		last_reason = "bridge_unavailable"
		done.call(false)
		return
	busy = true
	_pending_type = kind
	_pending_done = done
	_requested_at = Time.get_ticks_msec()
	_acknowledged = false
	last_reason = ""
	file.store_string(JSON.stringify({"schema": 1, "seq": _sequence, "type": kind}))
	file.close()

func _unavailable_reason(kind: String) -> String:
	if not _started or _host.is_empty():
		return "bridge_unavailable"
	var status: Variant = _host.get(kind)
	if not status is Dictionary:
		return "bridge_unavailable"
	if status.get("configured") != true:
		return "unconfigured"
	if status.get("supported") != true:
		return "unsupported"
	return "unavailable"

func _process(delta: float) -> void:
	if not _started or not busy:
		return
	_poll_clock += delta
	if _poll_clock < 0.1:
		return
	_poll_clock = 0.0
	_poll_result()

func _poll_result() -> void:
	_read_host()
	if _host_sequence("requestSeq") >= _sequence:
		_acknowledged = true
	var response: Variant = _host.get("response")
	if response is Dictionary and _valid_sequence(response.get("seq")) and int(response.seq) == _sequence and response.get("type") == _pending_type:
		var earned: bool = typeof(response.get("ok")) == TYPE_BOOL and response.ok == true
		_finish(earned, str(response.get("reason", "failed")))
	elif not _acknowledged and Time.get_ticks_msec() - _requested_at >= ACK_TIMEOUT_MS:
		_finish(false, "bridge_timeout")

func _finish(earned: bool, reason: String) -> void:
	if not busy:
		return
	var done := _pending_done
	busy = false
	_pending_type = ""
	_pending_done = Callable()
	last_reason = reason
	if done.is_valid():
		done.call(earned)

func _valid_sequence(value: Variant) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) and is_finite(float(value)) and float(value) == floor(float(value)) and float(value) >= 0 and float(value) <= MAX_SEQUENCE

func _host_sequence(key: String) -> int:
	var value: Variant = _host.get(key)
	return int(value) if _valid_sequence(value) else 0

func _read_host() -> void:
	_host = {}
	var file := FileAccess.open(_host_path, FileAccess.READ)
	if file == null or file.get_length() > 8192:
		return
	var value: Variant = JSON.parse_string(file.get_as_text())
	if value is Dictionary and value.get("schema") == 1:
		_host = value

func _exit_tree() -> void:
	_started = false
	if busy:
		_finish(false, "disposed")
