extends SceneTree
## Crowd separation under load: no overlaps, bounded corrections, and the tick cost.
## Add `-- --rendered-profile` without `--headless` to record draw calls.

const POPULATIONS := [100, 250, 500]
const STEPS := 180
const DELTA := 1.0 / 60.0

var failed := false
var started := false
var rendered_arena: Arena


func _process(_delta: float) -> bool:
	if OS.get_cmdline_user_args().has("--rendered-profile"):
		return _rendered_profile()
	if started:
		return false
	started = true
	_check_pair_symmetry_and_player_rule()
	for population in POPULATIONS:
		var first := _run_population(population)
		var second := _run_population(population)
		if first.checksum != second.checksum:
			_fail("%d-enemy fixed-seed runs diverged" % population)
		if first.worst_overlap_ratio > 0.5:
			_fail(
				"%d-enemy crowd retained %.0f%% overlap" % [
					population, first.worst_overlap_ratio * 100.0
				]
			)
		if first.late_correction > 4.0:
			_fail("%d-enemy crowd made a violent %.2f px correction" % [
				population, first.late_correction
			])
		if first.flip_streak > 2 or first.flip_size > 2.0:
			_fail("%d-enemy crowd retained visible correction jitter" % population)
		print(
			"crowd_stress_test: enemies=%d projectiles=%d avg_physics=%.3fms max_physics=%.3fms budget=%s nodes=%d draw_calls=%d worst_overlap=%.2fpx/%.0f%% late_correction=%.2fpx flip_streak=%d flip_size=%.2fpx checksum=%s" % [
				population,
				first.projectiles,
				first.average_usec / 1000.0,
				first.max_usec / 1000.0,
				"PASS" if first.average_usec <= 1_000_000.0 / 60.0 else "PROFILE",
				first.nodes,
				first.draw_calls,
				first.worst_overlap,
				first.worst_overlap_ratio * 100.0,
				first.late_correction,
				first.flip_streak,
				first.flip_size,
				str(first.checksum),
			]
		)

	if failed:
		quit(1)
	else:
		print("crowd_stress_test: PASS: stable separation through 500 enemies")
		quit(0)
	return false


func _rendered_profile() -> bool:
	if rendered_arena == null:
		rendered_arena = _make_arena(500)
		rendered_arena.position = Vector2(320, 180)
		for _step in STEPS:
			for child in rendered_arena.enemies_root.get_children():
				(child as Enemy).tick(DELTA)
			Crowd.separate(rendered_arena.enemies_root.get_children(), rendered_arena.squad.collision_circle())
		return false

	var capture_path := "/tmp/bullet_heaven_crowd_500.png"
	root.get_texture().get_image().save_png(capture_path)
	print(
		"crowd_stress_test: rendered enemies=%d projectiles=%d nodes=%d draw_calls=%d capture=%s" % [
			rendered_arena.enemies_root.get_child_count(),
			rendered_arena.projectiles_root.get_child_count(),
			get_node_count(),
			RenderingServer.get_rendering_info(
				RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME
			),
			capture_path,
		]
	)
	quit(0)
	return false


func _check_pair_symmetry_and_player_rule() -> void:
	var arena := _make_arena(0)
	var rifle := _add_enemy(arena, Vector2(1007, 1000), Enemy.Kind.RIFLE)
	var brute := _add_enemy(arena, Vector2(1010, 1000), Enemy.Kind.BRUTE)
	var midpoint := (rifle.position + brute.position) * 0.5
	for _step in 8:
		Crowd.separate(arena.enemies_root.get_children(), arena.squad.collision_circle())
	if rifle.position.distance_to(brute.position) < rifle.radius + brute.radius - 0.01:
		_fail("neighboring grid cells did not separate a rifle and brute")
	if midpoint.distance_to((rifle.position + brute.position) * 0.5) > 0.001:
		_fail("pair separation introduced directional drift")

	var player_position := arena.player.position
	rifle.position = player_position
	Crowd.separate(arena.enemies_root.get_children(), arena.squad.collision_circle())
	if arena.player.position != player_position:
		_fail("crowd separation displaced the player")
	if rifle.position.distance_to(player_position) < Player.RADIUS + rifle.radius - 0.01:
		_fail("enemy remained merged with the player")

	var kiter := _add_enemy(arena, player_position + Vector2(100, 0), Enemy.Kind.RIFLE)
	var kiter_start := kiter.position
	kiter.tick(DELTA)
	Crowd.separate(arena.enemies_root.get_children(), arena.squad.collision_circle())
	if kiter.position.distance_to(player_position) <= kiter_start.distance_to(player_position):
		_fail("rifle crowd movement no longer preserved retreat intent")

	for index in 16:
		_add_enemy(
			arena,
			player_position + Vector2.from_angle(float(index) / 16.0 * TAU) * 18.0,
			Enemy.Kind.SHIELD,
		)
	var expected_player_position := player_position
	for _step in 60:
		expected_player_position += Vector2.RIGHT * Player.BASE_SPEED * DELTA
		arena.player.position = expected_player_position
		for child in arena.enemies_root.get_children():
			(child as Enemy).tick(DELTA)
		Crowd.separate(arena.enemies_root.get_children(), arena.squad.collision_circle())
	if arena.player.position.distance_to(expected_player_position) > 0.001:
		_fail("player could not move freely through the crowd")
	arena.free()


func _run_population(population: int) -> Dictionary:
	var arena := _make_arena(population)
	var total_usec := 0
	var max_usec := 0
	for _step in STEPS:
		var started := Time.get_ticks_usec()
		for child in arena.enemies_root.get_children():
			(child as Enemy).tick(DELTA)
		Crowd.separate(arena.enemies_root.get_children(), arena.squad.collision_circle())
		var elapsed := Time.get_ticks_usec() - started
		total_usec += elapsed
		max_usec = maxi(max_usec, elapsed)

	var settled_motion := _measure_settled_motion(arena)
	var overlap := _worst_overlap(arena.enemies_root.get_children())
	var result := {
		"average_usec": float(total_usec) / STEPS,
		"max_usec": max_usec,
		"projectiles": arena.projectiles_root.get_child_count(),
		"nodes": get_node_count(),
		"draw_calls": RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME
		),
		"worst_overlap": overlap.x,
		"worst_overlap_ratio": overlap.y,
		"late_correction": settled_motion.x,
		"flip_streak": int(settled_motion.y),
		"flip_size": settled_motion.z,
		"checksum": _position_checksum(arena.enemies_root.get_children()),
	}
	arena.free()
	return result


func _measure_settled_motion(arena: Arena) -> Vector3:
	var largest := 0.0
	var longest_flip_streak := 0
	var largest_flip := 0.0
	var previous := PackedVector2Array()
	previous.resize(arena.enemies_root.get_child_count())
	var streaks := PackedInt32Array()
	streaks.resize(previous.size())
	for _step in 60:
		var intended_positions := PackedVector2Array()
		for child in arena.enemies_root.get_children():
			var enemy := child as Enemy
			enemy.tick(DELTA)
			intended_positions.append(enemy.position)
		Crowd.separate(arena.enemies_root.get_children(), arena.squad.collision_circle())
		for index in intended_positions.size():
			var correction := (
				(arena.enemies_root.get_child(index) as Enemy).position - intended_positions[index]
			)
			largest = maxf(largest, correction.length())
			if (
				correction.length() > 1.0
				and previous[index].length() > 1.0
				and correction.dot(previous[index]) < 0.0
			):
				streaks[index] += 1
				longest_flip_streak = maxi(longest_flip_streak, streaks[index])
				largest_flip = maxf(largest_flip, correction.length())
			else:
				streaks[index] = 0
			previous[index] = correction
	return Vector3(largest, longest_flip_streak, largest_flip)


func _make_arena(population: int) -> Arena:
	var packed: PackedScene = load("res://scenes/arena.tscn")
	var arena := packed.instantiate() as Arena
	root.add_child(arena)
	arena.process_mode = Node.PROCESS_MODE_DISABLED
	var rng := RandomNumberGenerator.new()
	rng.seed = 99173
	for index in population:
		var angle := rng.randf() * TAU
		var distance := sqrt(rng.randf()) * 280.0 + 60.0
		var kind := Enemy.Kind.BRUTE if index % 10 == 0 else (
			Enemy.Kind.SHIELD if index % 10 < 4 else Enemy.Kind.RIFLE
		)
		_add_enemy(arena, Vector2.from_angle(angle) * distance, kind)
	return arena


func _add_enemy(arena: Arena, position_: Vector2, kind: int) -> Enemy:
	var enemy := Enemy.new()
	enemy.position = position_
	enemy.setup(arena.player, 1.0, 1.0, kind)
	arena.enemies_root.add_child(enemy)
	return enemy


func _worst_overlap(enemies: Array[Node]) -> Vector2:
	var worst := 0.0
	var worst_ratio := 0.0
	for index in enemies.size():
		var enemy := enemies[index] as Enemy
		for other_index in range(index + 1, enemies.size()):
			var other := enemies[other_index] as Enemy
			var overlap := enemy.radius + other.radius - enemy.position.distance_to(other.position)
			worst = maxf(worst, overlap)
			worst_ratio = maxf(worst_ratio, overlap / (enemy.radius + other.radius))
	return Vector2(worst, worst_ratio)


func _position_checksum(enemies: Array[Node]) -> int:
	var checksum := 17
	for child in enemies:
		var position_: Vector2 = (child as Enemy).position
		checksum = hash([checksum, roundi(position_.x * 1000.0), roundi(position_.y * 1000.0)])
	return checksum


func _fail(message: String) -> void:
	failed = true
	push_error("crowd_stress_test: %s" % message)
