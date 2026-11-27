extends SceneTree
## Level check-up adapter for the shared difficulty tuner (game-tuner, docs/PROTOCOL.md):
##   godot --headless --path . --script res://tools/audit.gd -- [part=I/N] [trials=N] [batch=B] [only=3,7]
## Plays each level with the measure tools/author.gd chose it by (simulated
## players below target 5, the planners of width 1, 4 and 12 from 5 up), on
## seeds authoring never used (family 1000 + batch), and prints one JSON line
## a level. tools/tuner.json says how the tuner runs and judges these lines.
const Author = preload("res://tools/author.gd")

func _init() -> void:
	var part := 0
	var parts := 1
	var trials := 16
	var batch := 0
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("part="):
			var p := a.substr(5).split("/")
			part = int(p[0])
			parts = int(p[1])
		elif a.begins_with("trials="):
			trials = int(a.substr(7))
		elif a.begins_with("batch="):
			batch = int(a.substr(6))
		elif a.begins_with("only=") and a.length() > 5:
			for s in a.substr(5).split(","):
				only.append(int(s))
	var levels: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/levels.json")).levels
	var picked: Array = []
	for n in levels.size():
		if only.is_empty() or only.has(int(levels[n].id)):
			picked.append(n)
	for i in picked.size():
		if i % parts != part:
			continue
		var level: Dictionary = levels[picked[i]]
		var target := float(level.target_rating)
		Author.planner = target >= 5.0
		var m: Dictionary = Author._measure(level, trials, 1000 + batch)
		print(JSON.stringify({
			"id": int(level.id), "n": picked[i] + 1, "role": _role(level),
			"mode": "planner" if Author.planner else "players",
			"rating": m.rating, "casual": m.casual, "expert": m.skilled,
			"target": {"rating": target, "expert": _expert_floor(target)},
			"games": {"default": trials}, "batch": batch}))
	quit()

## The authoring roles: first sight of a mechanic, the two bosses, the rest.
static func _role(level: Dictionary) -> String:
	if level.get("tutorial", false) or level.has("intro"):
		return "learn"
	if level.get("boss", false):
		return "boss"
	return "normal"

## The careful player's lowest win rate tools/author.gd accepts (its _miss).
static func _expert_floor(target: float) -> float:
	if target < 5.0:
		return 0.3
	return 0.6 if target <= 7.0 else (0.4 if target <= 8.5 else 0.25)
