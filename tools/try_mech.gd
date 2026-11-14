extends SceneTree
## Quick check of new-mechanic authoring: godot --headless --path . --script res://tools/try_mech.gd
## For each sample spec, authors candidates, checks the winning order replays,
## and plays a few rounds with the simulated players.
const GameState = preload("res://scripts/core/game_state.gd")
const Generator = preload("res://scripts/core/level_generator.gd")
const Players = preload("res://tests/players.gd")

func _init() -> void:
	var plan: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/level_plan.json")).levels
	var base: Dictionary = plan[19].duplicate(true)
	base.erase("stacks")
	var specs := [{"twins": 3}, {"cloches": 2}, {"jam": 2}, {"gifts": 2}, {"twins": 2, "cloches": 2}, {"jam": 1, "gifts": 1}]
	for extra in specs:
		var ok := 0
		var wins := {"casual": 0, "skilled": 0}
		var rounds := 0
		for seed in 6:
			var rng := RandomNumberGenerator.new()
			rng.seed = 777 + seed
			var spec := base.duplicate(true)
			spec.merge(extra, true)
			spec.types = 9
			var made := Generator.author_candidate(spec, rng)
			if made.is_empty():
				continue
			var level := spec.duplicate(true)
			level.board = made
			var s := GameState.new(level)
			if not s.wins_with(s.solution.duplicate()):
				printerr("  replay failed ", extra)
				continue
			ok += 1
			for skill in ["casual", "skilled"]:
				for r in 4:
					var prng := RandomNumberGenerator.new()
					prng.seed = r
					if Players.play(GameState.new(level), skill, false, prng):
						wins[skill] += 1
			rounds += 4
		print("%s authored %d/6 casual %d/%d skilled %d/%d" % [JSON.stringify(extra), ok, wins.casual, rounds, wins.skilled, rounds])
	quit()
