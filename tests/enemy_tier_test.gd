extends SceneTree
## Enemy roles and tiers over the run, tier stats and colors, and XP drop chances and grades.

var arena: Arena
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error("enemy_tier_test: " + message)


func _run() -> void:
	var game := (load("res://scenes/game.tscn") as PackedScene).instantiate()
	_check(game.run_duration == 300.0, "default run lasts five minutes")
	root.add_child(game)
	game.set_process(false)
	arena = game.arena
	arena.set_physics_process(false)
	for kind in Enemy.Kind.values():
		for tier in 3:
			var enemy := Enemy.new()
			enemy.setup(arena.player, 1.0, 1.0, kind, tier)
			var applied_tier := 0 if kind == Enemy.Kind.RIFLE else tier
			var base: Dictionary = Enemy.ARCHETYPES[kind]
			var modifiers: Dictionary = Enemy.TIERS[applied_tier]
			_check(enemy.tier == applied_tier, "Rifle excluded from tiers")
			_check(is_equal_approx(enemy.hp, base["hp"] * modifiers["hp"]), "tier HP")
			_check(is_equal_approx(enemy.speed, base["speed"] * modifiers["speed"]), "tier speed")
			_check(enemy.damage_min == roundi(base["damage_range"].x * modifiers["damage"]) and enemy.damage_max == roundi(base["damage_range"].y * modifiers["damage"]), "tier damage bounds")
			_check(enemy.radius == base["radius"] and enemy._walk_frames.size() == 4, "class body and walk preserved")
			_check((enemy._sprite.material != null) == (applied_tier > 0), "palette matches tier")
			var material := enemy._sprite.material
			enemy.take_damage(1.0)
			_check(enemy._sprite.modulate != Color.WHITE, "tier enemy flashes on hit")
			enemy.tick(Enemy.HIT_FLASH_DURATION + 0.01)
			_check(enemy._sprite.modulate == Color.WHITE and enemy._sprite.material == material, "hit flash clears without losing palette")
			enemy.free()

	arena.rng.seed = 183
	for checkpoint in [[0.0, 1], [59.99, 1], [60.0, 2], [179.99, 2], [180.0, 3], [299.99, 3]]:
		arena.run_time = checkpoint[0]
		var seen := {}
		for sample in 1000:
			var tier := arena.spawner.pick_tier(arena.rng, Enemy.Kind.SCRAPPER, arena.run_time)
			_check(tier < checkpoint[1], "tier never arrives early")
			seen[tier] = true
			_check(arena.spawner.pick_tier(arena.rng, Enemy.Kind.RIFLE, arena.run_time) == 0, "Rifle remains tier 1")
		_check(seen.size() == checkpoint[1], "all scheduled tiers available")
	arena.run_time = 300.0
	arena.spawner.update_rate(0.0, arena.run_time, arena.squad.size())
	_check(is_equal_approx(arena.spawner.spawn_rate, Spawner.BASE_RATE_START + 1.0), "spawn density stretches across five minutes")
	var spawned_tiers := {}
	for sample in 100:
		var enemy := arena.spawner.create_enemy(arena.rng, arena.player, arena.run_time)
		spawned_tiers[enemy.tier] = true
		_check(enemy.damage >= enemy.damage_min and enemy.damage <= enemy.damage_max, "spawn rolls tier contact damage")
		_check(enemy.hp == Enemy.ARCHETYPES[enemy.kind]["hp"] * Enemy.TIERS[enemy.tier]["hp"], "spawn applies tier stats")
		enemy.free()
	_check(spawned_tiers.size() == 3, "live spawns include all tiers")

	for tier in 3:
		arena.rng.seed = 451
		var counts := {}
		var total := 0.0
		for sample in 10000:
			var value := arena.spawner.roll_drop_base(arena.rng, tier, arena.player.luck)
			counts[value] = counts.get(value, 0) + 1
			total += value
		_check(counts.size() == tier + 2 and counts.has(0) and counts.has(1), "drop outcomes include nothing and correct reward grades")
		_check(absf(float(counts[0]) / 10000.0 - [0.35, 0.25, 0.15][tier]) < 0.02, "no-drop probability")
		_check(absf(total / 10000.0 - [0.65, 1.2, 2.38][tier]) < 0.08, "expected tier XP reward")

	var enemy := Enemy.new()
	enemy.setup(arena.player, 1.0, 1.0, Enemy.Kind.SHIELD, 2)
	arena.enemies_root.add_child(enemy)
	var kills := arena.player.kills_tick
	while true:
		var state := arena.rng.state
		if arena.spawner.roll_drop_base(arena.rng, enemy.tier, arena.player.luck) == 0:
			arena.rng.state = state
			break
	arena.combat.kill(enemy)
	_check(arena.player.kills_tick == kills + 1 and enemy.is_queued_for_deletion(), "no-drop kill still counts and removes enemy")
	_check(arena.orbs_root.get_child_count() == 0 and arena.effects_root.get_child_count() == 1, "no-drop kill animates without canister")
	var death := arena.effects_root.get_child(0) as Sprite2D
	var death_material := death.material
	_check(death_material != enemy._sprite.material, "death has independent palette/dissolve state")
	arena.effects.begin_pulverization(death)
	_check(death.material == death_material and death.material.get_shader_parameter("recolor_warm"), "dissolve preserves tier palette")
	for grade in 3:
		arena.combat.enemy_death(enemy, XPOrb.VALUES[grade])
		var orb := arena.orbs_root.get_child(-1) as XPOrb
		_check(orb.grade == grade and is_equal_approx(orb.value, XPOrb.VALUES[grade] * Spawner.xp_multiplier(arena.run_time)), "canister color identifies XP value")
		_check(not orb.visible and not orb.tick(0.0, orb.position), "XP inactive during death")
		arena.player.position = orb.position
		var old_xp := arena.player.xp
		var expected_xp := old_xp + orb.value
		var expected_level := arena.player.level
		while expected_xp >= Player.XP_PER_LEVEL + expected_level - 1:
			expected_xp -= Player.XP_PER_LEVEL + expected_level - 1
			expected_level += 1
		arena._resolve_orbs(orb._spawn_delay + 0.01)
		_check(orb.is_queued_for_deletion(), "revealed canister collected")
		_check(is_equal_approx(arena.player.xp, expected_xp) and arena.player.level == expected_level, "correct XP awarded")
	arena.reset_episode()
	await process_frame
	_check(arena.run_time == 0.0 and arena.enemies_root.get_child_count() == 0 and arena.orbs_root.get_child_count() == 0, "restart clears tiers and rewards")
	_check(arena.spawner.pick_tier(arena.rng, Enemy.Kind.BRUTE, arena.run_time) == 0, "restart resets tier schedule")
	arena.run_time = 299.99
	game._process(0.0)
	_check(arena.alive and not arena.won, "run continues before five minutes")
	arena.run_time = 300.0
	game._process(0.0)
	_check(not arena.alive and arena.won, "extraction at five minutes")
	if not failed:
		print("enemy_tier_test: PASS: stats, palettes, five-minute pacing, random drops, death, collection and restart")
	quit(1 if failed else 0)
