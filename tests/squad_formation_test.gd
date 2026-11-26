extends "res://tests/upgrade_test.gd"
## Followers join their slots and stay attached to the leader at every speed and direction.


func _run() -> void:
	game = (load("res://scenes/game.tscn") as PackedScene).instantiate()
	root.add_child(game)
	game.set_process(false)
	arena = game.arena
	arena.set_physics_process(false)
	var p := arena.player
	p.controller.set_physics_process(false)
	var sniper: Squadmate = arena.squad.specialists[0]
	var engineer: Squadmate = arena.squad.specialists[1]
	var waiting: Squadmate = arena.squad.specialists[2]
	var waiting_position := waiting.position
	p.position = sniper.position
	arena.squad.update(Squadmate.RESCUE_DURATION)
	arena.squad.update(0.1)
	_check(sniper.is_following() and sniper.position == p.position + Vector2(-20, 24), "first rescue walks into its slot")
	p.position = engineer.position
	arena.squad.update(Squadmate.RESCUE_DURATION)
	arena.squad.update(0.1)
	for speed in [180.0, 255.6]:
		p.speed = speed
		for direction in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN, Vector2.ONE.normalized(), Vector2.ZERO]:
			p.controller.move_action = direction
			for step in 30:
				p.tick_movement(1.0 / 60)
				arena.squad.update(1.0 / 60)
				_check(sniper.position == p.position + Vector2(-20, 24), "first member stays attached")
				_check(engineer.position == p.position + Vector2(20, 24), "second member stays attached")
			_check(sniper._sprite.animation == (&"idle" if direction.is_zero_approx() else &"walk"), "animation follows group movement")
	_check(waiting.position == waiting_position and waiting.is_waiting(), "unrecruited specialist stays at SOS")
	for enemy in arena.enemies_root.get_children():
		enemy.free()
	var target := Enemy.new()
	target.setup(p, 1.0, 1.0, Enemy.Kind.RIFLE)
	arena.enemies_root.add_child(target)
	for direction in [Vector2.LEFT, Vector2.RIGHT]:
		target.position = sniper.position + direction * 100
		sniper.consume_weapon(0.0)
		arena.combat.fire_squadmate(sniper)
		arena.combat.fire_player(direction)
		_check(sniper._sprite.flip_h == (direction.x < 0), "sniper faces actual target")
		_check(p.sprite.flip_h == (direction.x < 0), "leader faces shot")
		p.controller.move_action = -direction
		p.tick_movement(0.1)
		arena.squad.update(0.1)
		_check(sniper._sprite.flip_h == (direction.x < 0) and p.sprite.flip_h == (direction.x < 0), "movement cannot overwrite shot facing")
		sniper.face_direction(Vector2.UP)
		arena.combat.fire_player(Vector2.UP)
		_check(sniper._sprite.flip_h == (direction.x < 0) and p.sprite.flip_h == (direction.x < 0), "vertical shots preserve facing")
	for shot_index in 20:
		for shot in arena.projectiles_root.get_children():
			shot.free()
		engineer.consume_weapon(0.0)
		arena.combat.fire_squadmate(engineer)
		var center: Projectile = arena.projectiles_root.get_child(3)
		_check(engineer._sprite.flip_h == (center.velocity.x < 0), "engineer faces center of random shotgun cone")
	arena.reset_episode()
	_check(arena.squad.size() == 1, "restart restores solo squad")
	_check(not game.has_node("CanvasLayer/FormationMessage"), "formation HUD removed")
	await process_frame
	game.free()
	if not failed:
		print("squad_formation_test: PASS: fixed group, movement, shot facing, rescue and restart")
	quit(1 if failed else 0)
