extends "res://tests/upgrade_test.gd"
## Rescue timing and cancelation, the walk into the squad, and the shared health bar.


func _run() -> void:
	game = (load("res://scenes/game.tscn") as PackedScene).instantiate()
	root.add_child(game)
	game.set_process(false)
	arena = game.arena
	arena.set_physics_process(false)
	var p := arena.player
	p.controller.set_physics_process(false)
	var recruit: Squadmate = arena.squad.specialists[0]
	p.position = recruit.position + Vector2(40, 0)
	var start := recruit.position
	p.controller.move_action = Vector2.RIGHT
	arena.squad.update(1.0)
	_check(recruit.is_waiting() and recruit.rescue_time == 0.0, "walking past does not rescue")
	p.controller.move_action = Vector2.ZERO
	arena.squad.update(0.3)
	_check(recruit.is_waiting() and recruit.rescue_time > 0.0, "short stop shows progress")
	p.position += Vector2(100, 0)
	arena.squad.update(0.1)
	_check(recruit.rescue_time == 0.0, "leaving range cancels progress")
	p.position -= Vector2(100, 0)
	arena.squad.update(0.3)
	p.controller.move_action = Vector2.LEFT
	arena.squad.update(0.01)
	_check(recruit.rescue_time == 0.0, "moving cancels progress")
	p.controller.move_action = Vector2.ZERO
	arena.squad.update(Squadmate.RESCUE_DURATION)
	_check(recruit.is_following() and recruit.joining and recruit.position == start, "completed rescue does not teleport")
	arena.squad.update(0.01)
	_check(recruit.position != start and recruit.position.distance_to(start) <= Squadmate.JOIN_SPEED * 0.01 + 0.001, "rescue begins a bounded walk")
	_check(recruit._sprite.animation == &"walk", "joining plays walk animation")
	arena.squad.update(0.2)
	_check(not recruit.joining and recruit.position == recruit.squad_position(p.position), "rescue walk reaches slot")
	_check(p.health_bar_y > 24 + Player.RADIUS, "shared health bar moves below the squad")
	_check(p._health_bar.z_index > 0, "health bar renders above combat sprites")
	var second: Squadmate = arena.squad.specialists[1]
	second.squad_slot = 1
	second.recruit()
	arena.squad.update(0.0)
	for enemy in arena.enemies_root.get_children():
		enemy.free()
	var enemy := Enemy.new()
	enemy.setup(p, 1.0, 1.0, Enemy.Kind.SCRAPPER)
	arena.enemies_root.add_child(enemy)
	for origin in [Vector2.ZERO, Vector2(10000, -10000)]:
		p.position = origin
		arena.squad.update(0.0)
		for angle in range(0, 360, 10):
			var circle := arena.squad.collision_circle()
			var center := Vector2(circle.x, circle.y)
			enemy.position = center + Vector2.from_angle(deg_to_rad(angle)) * 10.0
			Crowd.separate(arena.enemies_root.get_children(), arena.squad.collision_circle())
			_check(enemy.position.distance_to(center) >= circle.z + enemy.radius - 0.01, "enemy exits whole squad boundary")
			p.hp = 80.0
			arena.combat.resolve_contact(0.1)
			_check(is_equal_approx(p.hp, 80.0 - enemy.damage * 0.1), "outer boundary deals contact damage exactly once")
	arena.reset_episode()
	_check(p.health_bar_y == Player.HP_BAR_Y, "restart restores the solo bar")
	await process_frame
	game.free()
	if not failed:
		print("rescue_group_test: PASS: rescue interruption, walk-in, shared bar, solid boundary and contact")
	quit(1 if failed else 0)
