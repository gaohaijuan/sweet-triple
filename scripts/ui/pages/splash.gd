extends Control
## Splash: logo, loading bar (and the health notice in the mainland edition),
## then level 1's tutorial for a new player, else home.

const Kit = preload("res://scripts/ui/kit.gd")
const Common = preload("res://scripts/ui/pages/_common.gd")
const Lang = preload("res://scripts/core/lang.gd")

var app

func setup(owner_app, _args: Dictionary) -> void:
	app = owner_app
	Common.background(self, "splash_bg")
	# Rects from mockup M1_A.
	Kit.art(self, "logo", Rect2(91, 199, 901, 563))
	if not Kit.tex("logo"):
		Common.logo(self, Vector2(540, 480), 900)
	Kit.nine(self, "loading_bar_bg", Rect2(34, 1594, 1012, 96), [41, 11, 41, 11], Color("#FFF1DC"), 96.0 / 57.0)
	var fill := Kit.nine(self, "loading_bar_fill", Rect2(56, 1615, 968, 54), [38, 10, 38, 10], Color("#F0508A"), 54.0 / 50.0)
	var full_w := fill.size.x
	fill.size.x = 76.0
	# The health notice (健康游戏忠告) is a mainland China requirement: only the
	# mainland edition shows it. Google Play and overseas builds never do, in
	# Chinese either (1.1.4, producer).
	if app.mainland_edition() and Lang.is_zh():
		var lines := [
			"健康游戏忠告",
			"抵制不良游戏,拒绝盗版游戏。注意自我保护,谨防受骗上当。",
			"适度游戏益脑,沉迷游戏伤身。合理安排时间,享受健康生活。",
		]
		for i in range(lines.size()):
			var notice := Kit.label(lines[i], 30, Color("#F9E8DE"), Color("#8E2425"), 6)
			notice.position = Vector2(30, 1748 + i * 48)
			notice.size = Vector2(1020, 48)
			add_child(notice)
	var tw := create_tween()
	tw.tween_property(fill, "size:x", full_w, 1.2).set_ease(Tween.EASE_OUT)
	tw.tween_callback(_loaded)

func _loaded() -> void:
	# An unreadable save is never written over without the player knowing.
	match app.profile.load_state:
		"unreadable":
			app.popups.save_unreadable(_after_save_check)
			return
		"restored":
			app.toast(tr("存档已损坏，已从最近的备份恢复"), true)
	_after_save_check()

## No first-launch terms popup (1.1.6, producer): the game starts at once.
## The privacy policy and terms stay one tap away in Settings; ad consent
## (UMP) and the age question come where ads first could run; statistics are
## the player's own switch in Settings, off by default.
func _after_save_check() -> void:
	_start()

## Until level 1 is won the game opens straight on it, tutorial hand and all
## (no home page, no booster picker); a restart picks it up again.
func _start() -> void:
	if not bool(app.profile.data.get("tutorial_done", true)):
		app.goto("game", {"level": 0})
	else:
		app.goto("home")
