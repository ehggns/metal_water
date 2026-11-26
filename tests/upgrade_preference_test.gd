extends "res://tests/upgrade_test.gd"
## The level-up offer favors upgrades already taken, without a guarantee.


func _run() -> void:
	game = (load("res://scenes/game.tscn") as PackedScene).instantiate()
	root.add_child(game)
	game.set_process(false)
	arena = game.arena
	arena.set_physics_process(false)
	arena.rng.seed = 72591
	_apply(arena.player, "speed")
	var repeat_first := 0
	for sample in 2000:
		arena._offer_upgrades()
		_check(arena.upgrade_choices.size() == 3, "three options remain available")
		var seen := []
		for choice in arena.upgrade_choices:
			_check(not seen.has(choice["stat"]), "preferred option is not duplicated")
			seen.append(choice["stat"])
		if arena.upgrade_choices[0]["stat"] == "speed":
			repeat_first += 1
	_check(repeat_first > 1400 and repeat_first < 1750, "one slot strongly favors previous choices without guaranteeing them")
	arena.player.upgrade_ranks["speed"] = 6
	for sample in 30:
		arena._offer_upgrades()
		for choice in arena.upgrade_choices:
			_check(choice["stat"] != "speed", "capped choices cannot return through preference")
	arena.reset_episode()
	arena._offer_upgrades()
	for choice in arena.upgrade_choices:
		_check(choice["rank"] == 1, "restart clears preference history")
	game._update_hud()
	_check(game.hud.run_status.visible and game.hud.extraction_time.visible and game.hud.run_status.text == "LEVEL 1" and game.hud.extraction_time.text == "EXTRACTION 05:00", "normal HUD shows initial countdown and level")
	arena.run_time = 123.1
	arena.player.level = 7
	game._update_hud()
	_check(game.hud.run_status.text == "LEVEL 7" and game.hud.extraction_time.text == "EXTRACTION 02:57", "status tracks current time and level")
	arena.run_time = 301.0
	game._update_hud()
	_check("00:00" in game.hud.extraction_time.text, "countdown never becomes negative")
	_check(game.hud.run_status.anchor_right == 1.0 and game.hud.run_status.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT, "status aligns to right edge")
	_check(game.hud.extraction_time.anchor_left == 0.5 and game.hud.extraction_time.anchor_right == 0.5 and game.hud.extraction_time.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER, "countdown is centered")
	await process_frame
	game.free()
	if not failed:
		print("upgrade_preference_test: PASS: preference, uniqueness, caps, reset and run status")
	quit(1 if failed else 0)
