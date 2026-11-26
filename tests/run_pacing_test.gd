extends "res://tests/upgrade_test.gd"
## Run pacing: XP growth, level costs, the grid bullet queries and the enemy cap.


func _run() -> void:
	game = (load("res://scenes/game.tscn") as PackedScene).instantiate()
	root.add_child(game)
	game.set_process(false)
	arena = game.arena
	arena.set_physics_process(false)
	var p := arena.player
	p.controller.set_physics_process(false)
	for time in [0.0, 150.0, 300.0]:
		arena.run_time = time
		_check(is_equal_approx(Spawner.xp_multiplier(arena.run_time), pow(2, 1 + time / 150)), "XP rewards accelerate over run")
	p.gain_xp(11)
	_check(p.level == 3 and p.xp == 0 and p.xp_to_next_level() == 7, "gentle level costs preserve overflow")
	game._update_hud()
	_check(game.hud.xp_bar.max_value == 7, "XP bar uses new threshold")
	arena.reset_episode()
	await process_frame
	arena.process_mode = Node.PROCESS_MODE_DISABLED
	var rng := RandomNumberGenerator.new()
	rng.seed = 4831
	var grid := {}
	for index in Spawner.MAX_ACTIVE_ENEMIES:
		var enemy := Enemy.new()
		enemy.setup(p, 1.0, 1.0, Enemy.Kind.BRUTE if index % 4 == 0 else Enemy.Kind.SCRAPPER)
		enemy.position = Vector2(rng.randf_range(-600, 600), rng.randf_range(-600, 600))
		arena.enemies_root.add_child(enemy)
		var cell := Vector2i((enemy.position / Combat.PROJECTILE_CELL_SIZE).floor())
		if not grid.has(cell):
			grid[cell] = []
		grid[cell].append(enemy)
	var shots: Array[Projectile] = []
	for index in 200:
		var shot := Projectile.new()
		shot.previous_position = Vector2(rng.randf_range(-700, 700), rng.randf_range(-700, 700))
		shot.position = shot.previous_position + Vector2.from_angle(rng.randf() * TAU) * (1200 if index % 10 == 0 else 30)
		shots.append(shot)
	var enemies := arena.enemies_root.get_children()
	var brute_hits := 0
	var started := Time.get_ticks_usec()
	for repeat in 10:
		for shot in shots:
			for enemy in enemies:
				if shot.hit_fraction(enemy.position, enemy.radius + Projectile.RADIUS) != INF:
					brute_hits += 1
	var brute_usec := Time.get_ticks_usec() - started
	var grid_hits := 0
	started = Time.get_ticks_usec()
	for repeat in 10:
		for shot in shots:
			for enemy in arena.combat.projectile_candidates(shot, grid, 24 + Projectile.RADIUS):
				if shot.hit_fraction(enemy.position, enemy.radius + Projectile.RADIUS) != INF:
					grid_hits += 1
	var grid_usec := Time.get_ticks_usec() - started
	_check(brute_hits == grid_hits and grid_hits > 0, "spatial queries preserve exact swept hits across cells and radii")
	for shot in shots:
		shot.free()
	arena.spawner._accum = 100.0
	arena._simulate(0.0)
	_check(arena.enemies_root.get_child_count() == Spawner.MAX_ACTIVE_ENEMIES, "full crowd skips excess spawns")
	_check(arena.spawner._accum < 1.0, "skipped spawns do not accumulate a later burst")
	var far_enemy: Enemy = arena.enemies_root.get_child(0)
	far_enemy.position = p.position + Vector2(Arena.ENEMY_DESPAWN_DISTANCE + 1, 0)
	var kills := p.kills_tick
	arena._simulate(0.0)
	_check(far_enemy.is_queued_for_deletion() and arena.enemies_root.get_child_count() == Spawner.MAX_ACTIVE_ENEMIES - 1, "far enemies removed from simulation")
	_check(p.kills_tick == kills and arena.orbs_root.get_child_count() == 0, "distance cleanup grants no kills or XP")
	for enemy in arena.enemies_root.get_children():
		enemy.free()
	for shot in arena.projectiles_root.get_children():
		shot.free()
	var target := Enemy.new()
	target.setup(p, 1.0, 1.0, Enemy.Kind.BRUTE)
	target.position = Vector2(127, 0)
	arena.enemies_root.add_child(target)
	for at in [127.0, 167.0]:
		var shot := Projectile.new()
		shot.setup(Vector2.RIGHT, 0.0, 1.0)
		shot.position = Vector2(at, 0)
		if at == 127.0:
			shot.knockback = 12.0
			shot.knockback_direction = Vector2.RIGHT
		arena.projectiles_root.add_child(shot)
	var target_hp := target.hp
	arena.combat.resolve_projectiles(0.0)
	_check(target.hp == target_hp - 2, "later bullets find enemies knocked across a grid boundary")
	arena.run_time = 0
	arena.combat.enemy_death(target, 1)
	var early: XPOrb = arena.orbs_root.get_child(-1)
	arena.run_time = Arena.RUN_DURATION
	arena.combat.enemy_death(target, 1)
	var late: XPOrb = arena.orbs_root.get_child(-1)
	_check(early.value == 2 and late.value == 8 and early.grade == late.grade, "drop-time XP grows without changing grades or inflating old drops")
	print("run_pacing_test: projectile queries brute=%.2fms grid=%.2fms hits=%d" % [brute_usec / 1000.0, grid_usec / 1000.0, grid_hits])
	await process_frame
	game.free()
	if not failed:
		print("run_pacing_test: PASS: XP curve, HUD, swept collision queries, crowd cap and distance cleanup")
	quit(1 if failed else 0)
