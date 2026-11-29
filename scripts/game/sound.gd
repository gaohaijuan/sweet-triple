extends Node
## Background music and sound effects. One looping music player and a small
## pool of effect players so overlapping sounds do not cut each other off.

const MUSIC_DB := -9.0
const SFX := ["tap", "match", "win", "lose", "booster", "nope", "unlock"]

var music: AudioStreamPlayer
var pool: Array = []
var streams := {}
var enabled := true      # effects
var music_on := true
var vibrate_on := true

func _ready() -> void:
	music = AudioStreamPlayer.new()
	music.volume_db = MUSIC_DB
	var bgm := load("res://assets/audio/bgm_game.wav") as AudioStreamWAV
	if bgm:
		# The WAV carries loop points; make sure looping is on even if import drops them.
		bgm.loop_mode = AudioStreamWAV.LOOP_FORWARD
		if bgm.loop_end <= 0:
			bgm.loop_end = int(bgm.get_length() * bgm.mix_rate)
		music.stream = bgm
	add_child(music)
	for name in SFX:
		var path := "res://assets/audio/sfx_%s.wav" % name
		if ResourceLoader.exists(path):
			streams[name] = load(path)
	for i in 6:
		var p := AudioStreamPlayer.new()
		pool.append(p)
		add_child(p)
	# Stop each player while it is still in the tree when the game quits;
	# a playback left running is reported as a leak at exit.
	for p in pool + [music]:
		var player: AudioStreamPlayer = p
		player.tree_exiting.connect(func():
			player.stop()
			player.stream = null)

## Legacy single switch (standalone game page): music and effects together.
func set_enabled(on: bool) -> void:
	set_music(on)
	set_effects(on)

func set_music(on: bool) -> void:
	music_on = on
	if on:
		start_music()
	else:
		music.stop()

func set_effects(on: bool) -> void:
	enabled = on
	if not on:
		for p in pool:
			p.stop()

func start_music() -> void:
	# Headless runs (tests, smoke checks) have no audio device; a looping
	# playback there is never released and shows up as a leak at exit.
	if DisplayServer.get_name() == "headless":
		return
	if silent:
		return
	if music_on and music.stream and not music.playing:
		music.play()

## Haptics (1.0.2). Every buzz goes through `vibrator`, called as
## vibrator.call(ms, amplitude); tests swap it for a recorder. Amplitude is
## 0..1 (phones without amplitude control use their default strength).
## The Settings switch (vibrate_on) silences all of it, patterns already
## under way included.
var vibrator: Callable = func(ms: int, amplitude: float): Input.vibrate_handheld(ms, amplitude)
var _pattern_id := 0
var _last_match_ms := -1000
## A match buzz closer than this to the previous one is skipped, so fast
## combos and twin landings never blur into one long rattle.
const MATCH_GAP_MS := 60

## Each kind: pulses of [ms, amplitude, pause after ms].
const HAPTICS := {
	"booster": [[30, 0.6, 0]],
	"nope": [[25, 0.5, 60], [25, 0.5, 0]],
	"win": [[40, 0.6, 80], [40, 0.6, 80], [90, 0.9, 0]],
	"lose": [[120, 0.8, 0]],
}

func vibrate(ms := 30, amplitude := -1.0) -> void:
	if vibrate_on:
		vibrator.call(ms, amplitude)

## A three-of-a-kind cleared: light, a little firmer with each combo step
## (15 ms at combo 1 up to 40 ms from combo 6).
func haptic_match(combo := 1) -> void:
	if not vibrate_on:
		return
	var now := Time.get_ticks_msec()
	if now - _last_match_ms < MATCH_GAP_MS:
		return
	_last_match_ms = now
	var step := clampi(combo, 1, 6) - 1
	vibrate(15 + step * 5, minf(0.35 + step * 0.1, 0.85))

## booster / nope / win / lose, see HAPTICS.
func haptic(kind: String) -> void:
	if not vibrate_on or not HAPTICS.has(kind):
		return
	_pattern_id += 1
	_run_pattern(HAPTICS[kind], 0, _pattern_id)

func _run_pattern(pulses: Array, i: int, id: int) -> void:
	# A newer pattern or the switch turned off ends this one.
	if id != _pattern_id or not vibrate_on or i >= pulses.size():
		return
	var p: Array = pulses[i]
	vibrate(int(p[0]), float(p[1]))
	if i + 1 < pulses.size() and is_inside_tree():
		var wait := (int(p[0]) + int(p[2])) / 1000.0
		get_tree().create_timer(wait).timeout.connect(_run_pattern.bind(pulses, i + 1, id))

## `pitch` lets combos climb; `db` adjusts loudness per use.
## Debug screenshot runs (--capture) are silent: they end with --quit-after
## while sounds may still be releasing, which the engine reports as leaks.
static var silent := Array(OS.get_cmdline_user_args()).any(func(x): return String(x).begins_with("--capture"))

func play(name: String, pitch := 1.0, db := 0.0) -> void:
	if silent or not enabled or not streams.has(name):
		return
	var p: AudioStreamPlayer = null
	for q in pool:
		if not q.playing:
			p = q
			break
	if p == null:
		p = pool[0]
	p.stream = streams[name]
	p.pitch_scale = pitch
	p.volume_db = db
	p.play()

## Lowers the music briefly so a jingle stands out.
func duck(seconds: float) -> void:
	if not music_on:
		return
	var tw := create_tween()
	tw.tween_property(music, "volume_db", MUSIC_DB - 12.0, 0.15)
	tw.tween_interval(seconds)
	tw.tween_property(music, "volume_db", MUSIC_DB, 0.6)

## Closing the window: stop all sound at once.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		music.stop()
		for p in pool:
			p.stop()
