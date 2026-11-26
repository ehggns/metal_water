extends SceneTree
## Squad collision: separation, the outer circle, hostile rounds and contact damage.

var arena: Arena
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	arena = (load("res://scenes/arena.tscn") as PackedScene).instantiate()
	root.add_child(arena)
	arena.set_physics_process(false)
	arena.player.controller.set_physics_process(false)
	var first: Squadmate = arena.squad.specialists[0]
	var second: Squadmate = arena.squad.specialists[1]
	var waiting: Squadmate = arena.squad.specialists[2]
	first.recruit()
	second.recruit()
	second.squad_slot = 1
	arena.squad.update(0.0)
	var enemy := Enemy.new()
	enemy.setup(arena.player, 1.0, 1.0, Enemy.Kind.SHIELD)
	enemy.position = first.position
	arena.enemies_root.add_child(enemy)
	var waiting_position := waiting.position
	var leader_position := arena.player.position
	for step in 30:
		var before := first.position
		Crowd.separate(arena.enemies_root.get_children(), arena.squad.collision_circle())
		_check(first.position.distance_to(before) <= Crowd.MAX_CORRECTION * Crowd.PASSES + 0.001, "bounded correction")
	_check(first.position.distance_to(second.position) >= first.radius + second.radius - 0.01, "allies separate")
	_check(first.position.distance_to(enemy.position) >= first.radius + enemy.radius - 0.01, "enemy and ally separate")
	_check(second.position.distance_to(enemy.position) >= second.radius + enemy.radius - 0.01, "second ally separates from enemy")
	_check(waiting.position == waiting_position, "waiting SOS excluded from separation")
	_check(first.position == first.squad_position(leader_position), "crowd cannot displace first ally")
	_check(second.position == second.squad_position(leader_position), "crowd cannot displace second ally")
	_check(arena.player.position == leader_position, "leader remains under player control")

	first.position = Vector2(100, 0)
	second.position = Vector2(200, 0)
	enemy.position = Vector2(2000, 0)
	var shot := _shot(Vector2(300, 0), Vector2.LEFT, 600.0)
	var hp := arena.player.hp
	arena.combat.resolve_projectiles(0.6)
	_check(arena.player.hp == hp - 9.0, "hostile bullet damages squad once")
	_check(shot.is_queued_for_deletion(), "hostile bullet stops on ally")
	_check(arena.player.sprite.modulate == Color.WHITE, "ally hit does not flash leader")
	_check(second._sprite.modulate == Enemy.HIT_FLASH_COLOR and first._sprite.modulate == Color.WHITE, "first body along path receives hit")
	_check(shot.position.x > second.position.x, "impact appears at ally entry point")
	second.tick(Enemy.HIT_FLASH_DURATION + 0.01, Vector2.ZERO, Vector2.RIGHT)
	_check(second._sprite.modulate == Color.WHITE, "hit flash clears")
	shot = _shot(waiting.position, Vector2.ZERO, 0.0)
	hp = arena.player.hp
	arena.combat.resolve_projectiles(0.0)
	_check(arena.player.hp == hp and not shot.is_queued_for_deletion(), "unrecruited SOS cannot take damage")
	shot.free()

	first.position = Vector2(100, 0)
	second.position = Vector2(200, 0)
	enemy.position = first.position
	hp = arena.player.hp
	arena.combat.resolve_contact(0.1)
	_check(is_equal_approx(arena.player.hp, hp - enemy.damage * 0.1), "enemy contact damages ally through shared HP")
	second.position = first.position
	hp = arena.player.hp
	arena.combat.resolve_contact(0.1)
	_check(is_equal_approx(arena.player.hp, hp - enemy.damage * 0.1), "one contact attack does not multiply on overlapping squad members")
	enemy.position = waiting.position
	hp = arena.player.hp
	arena.combat.resolve_contact(0.1)
	_check(arena.player.hp == hp, "waiting SOS excluded from contact damage")
	enemy.position = arena.player.position
	arena.combat.resolve_contact(0.1)
	_check(arena.player.sprite.modulate == Enemy.HIT_FLASH_COLOR, "leader flashes on contact damage")
	arena.player.tick_movement(Enemy.HIT_FLASH_DURATION + 0.01)
	_check(arena.player.sprite.modulate == Color.WHITE, "leader hit flash clears")
	arena.combat.resolve_contact(0.0)
	_check(arena.player.sprite.modulate == Color.WHITE, "zero contact damage does not flash")
	enemy.free()
	hp = arena.player.hp
	shot = _shot(first.position, Vector2.ZERO, 0.0)
	shot.hostile = false
	arena.combat.resolve_projectiles(0.0)
	_check(arena.player.hp == hp and not shot.is_queued_for_deletion(), "friendly fire remains disabled")
	shot.free()

	_shot(arena.player.position, Vector2.ZERO, 0.0)
	arena.combat.resolve_projectiles(0.0)
	_check(arena.player.sprite.modulate == Enemy.HIT_FLASH_COLOR, "leader flashes on bullet damage")
	arena.player.reset_state(Vector2.ZERO)
	_check(arena.player.sprite.modulate == Color.WHITE, "reset clears active leader flash")
	arena.player.hp = 5.0
	_shot(first.position, Vector2.ZERO, 0.0)
	arena.combat.resolve_projectiles(0.0)
	_check(arena.player.hp == 0.0, "ally can receive lethal squad damage")
	arena._simulate(0.0)
	_check(not arena.alive, "lethal ally hit ends the run")
	_check_no_passive_healing(first)
	_check_no_passive_healing(arena.player)
	_check_blink(arena.player)
	_check_blink(first)
	arena.reset_episode()
	_check(arena.player.hp == Player.MAX_HP and arena.squad.size() == 1, "restart restores health and recruits")
	await process_frame
	arena.free()
	if not failed:
		print("squad_collision_test: PASS: mixed separation, shared damage, bullet ordering, feedback, death and restart")
	quit(1 if failed else 0)


func _check_no_passive_healing(member: Node2D) -> void:
	arena.player.reset_state(Vector2.ZERO)
	arena.player.hp = 80.0
	for step in 60:
		arena.player.tick_movement(1.0 / 60.0)
		arena.squad.damage(member, 4.0 / 60.0)
	_check(is_equal_approx(arena.player.hp, 76.0), "all contact damage remains in shared HP")
	arena.player.tick_movement(10.0)
	_check(is_equal_approx(arena.player.hp, 76.0), "health does not recover while idle")
	arena.player.controller.move_action = Vector2.RIGHT
	arena.player.tick_movement(10.0)
	_check(is_equal_approx(arena.player.hp, 76.0), "movement does not heal")
	arena.player.controller.move_action = Vector2.ZERO
	arena.player.reset_state(Vector2.ZERO)


func _check_blink(member: Node2D) -> void:
	var sprite: AnimatedSprite2D = member.get_node("AnimatedSprite2D")
	_tick_member(member, 1.0)
	member.flash_hit()
	_check(sprite.modulate == Enemy.HIT_FLASH_COLOR, "blink starts red")
	var saw_red := false
	var saw_white := false
	for step in 24:
		_tick_member(member, 1.0 / 60.0)
		member.flash_hit()
		if sprite.modulate == Enemy.HIT_FLASH_COLOR:
			saw_red = true
		if float(sprite.material.get_shader_parameter(&"white_flash")) > 0.0:
			saw_white = true
	_check(saw_red and saw_white, "continuous damage still alternates red and bright white")
	_tick_member(member, Enemy.HIT_FLASH_DURATION + 0.01)
	_check(sprite.modulate == Color.WHITE and float(sprite.material.get_shader_parameter(&"white_flash")) == 0.0, "blink returns to authored colors")


func _tick_member(member: Node2D, delta: float) -> void:
	if member is Player:
		member.tick_movement(delta)
	else:
		member.tick(delta, arena.player.position, arena.player.aim_direction)


func _shot(at: Vector2, direction: Vector2, speed: float) -> Projectile:
	var shot := Projectile.new()
	shot.position = at
	shot.setup(direction, speed, 9.0, true)
	arena.projectiles_root.add_child(shot)
	return shot


func _check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error("squad_collision_test: " + message)
