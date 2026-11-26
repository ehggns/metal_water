extends "res://tests/upgrade_test.gd"
## Ranked upgrades: caps, per-rank texts and effects.


func _run() -> void:
	game = (load("res://scenes/game.tscn") as PackedScene).instantiate()
	root.add_child(game)
	game.set_process(false)
	arena = game.arena
	arena.set_physics_process(false)
	for member in arena.squad.specialists:
		member.recruit()
	var p := arena.player
	var squad_stats := ["max_hp", "speed", "pickup_radius", "xp_gain", "armor", "luck"]
	var initial_pool := Upgrades.available(arena.player, arena.squad.following())
	var counts := [0, 0, 0, 0, 0]
	for option in initial_pool:
		var member: Node2D = option["owner"]
		var stat: String = option["stat"]
		var squad: bool = member == p and stat in squad_stats
		var limit := 6 if squad else 9
		counts[0 if squad else (1 if member == p else member.role + 2)] += 1
		for rank in range(1, limit + 1):
			var choice := _find(member, stat)
			_check(not choice.is_empty(), "every option remains available up to its rank cap")
			if choice.is_empty():
				break
			var text: String = choice["text"]
			_check(text.split("\n")[0].ends_with("(%d/%d)" % [rank, limit]), "title shows next rank in parentheses")
			_check("px" not in text, "upgrade cards use percentages instead of pixel units")
			if stat == "pickup_radius":
				_check("XP pickup radius: +17.86%" in text, "pickup gain is relative to base radius")
			if stat == "knockback":
				_check("Knockback per blast: +11.11% of maximum strength" in text, "zero-base knockback uses its maximum as reference")
			if member == p and stat == "burst_range":
				_check("Range: +7.41%" in text, "range percentage remains based on initial range at every rank")
			_check("—" not in text and "→" not in text, "cards omit em dashes and before/after values")
			_check(text.split("\n").size() >= 2 and ": " in text.split("\n")[1], "description follows title with immediate effects")
			if squad and stat == "speed":
				_check(text == "SQUAD + Movement speed (%d/6)\nMovement speed: +7%%" % rank, "movement card always grants seven base percent")
			if stat in ["burst_size", "hits", "pellets"]:
				var milestone: bool = rank in ([3, 5, 7, 9] if stat == "pellets" else [3, 6, 9])
				_check((text.split("\n").size() == 3) == milestone, "only milestone cards advertise a count increase")
				_check("Damage per " in text and ": +1%" in text, "every count rank grants damage")
			_apply(member, stat)
			_check(member.upgrade_ranks[stat] == rank, "selection advances precisely one rank")
			if stat == "burst_size":
				_check(p.burst_size == [3, 3, 4, 4, 4, 5, 5, 5, 6][rank - 1], "Assault bullet milestones")
			elif stat == "hits":
				_check(member.weapon["hits"] == [3, 3, 4, 4, 4, 5, 5, 5, 6][rank - 1], "Sniper pierce milestones")
			elif stat == "pellets":
				_check(member.weapon["pellets"] == [7, 7, 8, 8, 9, 9, 10, 10, 11][rank - 1], "Engineer pellet milestones")
			elif stat == "speed" and squad:
				_check(is_equal_approx(p.speed, 180 * (1 + rank * 0.07)), "movement adds seven percent of baseline without compounding")
			elif stat == "armor":
				_check(is_equal_approx(p.armor, rank * 25.0 / 6), "fractional armor progression")
			elif stat == "xp_gain":
				_check(is_equal_approx(p.xp_gain, 100 + rank * 50.0 / 6), "fractional XP progression")
		_check(_find(member, stat).is_empty(), "option disappears only after its last rank")
	_check(counts == [6, 6, 5, 6, 6], "all six squad options and all role options are represented")
	_check(Upgrades.available(arena.player, arena.squad.following()).is_empty(), "all 243 ranks exhausted without leftovers")
	_check(is_equal_approx(p.damage_min, 39 * 1.09) and is_equal_approx(p.damage_max, 51 * 1.09), "Assault damage endpoint plus nine percent bonus")
	var engineer: Squadmate = arena.squad.specialists[1]
	_check(is_equal_approx(engineer.weapon["damage_min"], 18 * 1.18) and is_equal_approx(engineer.weapon["damage_max"], 25 * 1.18), "Engineer bonuses add to eighteen percent without compounding")
	var rng := RandomNumberGenerator.new()
	rng.seed = 19
	for sample in 100:
		var amount := p.roll_damage(rng)
		_check(amount >= 43 and amount <= 56 and amount == roundf(amount), "round effective damage only at roll time")

	var reference := engineer.weapon.duplicate()
	arena.reset_episode()
	engineer = arena.squad.specialists[1]
	engineer.recruit()
	for stat in ["pellets", "spread", "damage"]:
		for rank in 9:
			_apply(engineer, stat)
	for stat in ["damage_min", "damage_max", "pellets", "spread"]:
		_check(is_equal_approx(engineer.weapon[stat], reference[stat]), "rank result independent of order: " + stat)
	_check(engineer.weapon["pellets"] == 11 and engineer.weapon["spread"] == 90, "independent Engineer options can both reach nine")
	arena.reset_episode()
	_check(p.upgrade_ranks.is_empty(), "restart clears all leader ranks")
	for member in arena.squad.specialists:
		_check(member.upgrade_ranks.is_empty(), "restart clears all specialist ranks")
	_check(p.damage_min == 14 and p.damage_max == 20 and p.speed == 180, "restart clears fractional stats and milestone bonuses")
	await process_frame
	game.free()
	if not failed:
		print("rank_upgrade_test: PASS: six/nine selections, card effects, all milestones, bonus stacking, order and restart")
	quit(1 if failed else 0)


func _find(member: Node2D, stat: String) -> Dictionary:
	for choice in Upgrades.available(arena.player, arena.squad.following()):
		if choice["owner"] == member and choice["stat"] == stat:
			return choice
	return {}
