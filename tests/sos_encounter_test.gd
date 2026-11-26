extends SceneTree
## End to end: the three SOS encounters, the two follower slots and the squad spawn pressure.

var game: Node2D
var arena: Arena
var first_recruit: Node2D
var second_recruit: Node2D
var target: Enemy
var elapsed := 0.0
var phase := 0
var failed := false
var saw_second_shot := false
var saw_squad_flash := false


func _initialize() -> void:
	var packed: PackedScene = load("res://scenes/game.tscn")
	game = packed.instantiate()
	game.run_duration = 30.0
	root.add_child(game)
	arena = game.get_node("Arena") as Arena


func _process(delta: float) -> bool:
	elapsed += delta
	if failed:
		return false

	if phase == 0 and elapsed >= 0.05:
		_check_initial_sos()
		if failed:
			return false
		arena.player.position = Squad.SOS_POSITIONS[0]
		arena.player.aim_direction = Vector2.RIGHT
		phase = 1
		elapsed = 0.0
	elif phase == 1 and arena.squad.size() == 2:
		first_recruit = arena.squad.specialists[0]
		second_recruit = arena.squad.specialists[1]
		_check_second_sos()
		if failed:
			return false
		arena.player.position = Squad.SOS_POSITIONS[1]
		phase = 2
		elapsed = 0.0
	elif phase == 2 and arena.squad.size() == 3:
		second_recruit = arena.squad.specialists[1]
		_clear_children(arena.enemies_root)
		_clear_children(arena.projectiles_root)
		target = Enemy.new()
		target.position = second_recruit.position + Vector2(0, -140)
		target.setup(arena.player, 10.0, 1.0, Enemy.Kind.RIFLE)
		target.speed = 0.0
		arena.enemies_root.add_child(target)
		phase = 3
		elapsed = 0.0
	elif phase == 3:
		_observe_full_squad()
		if elapsed >= 1.4:
			_check_full_squad()
			if failed:
				return false
			arena.reset_episode()
			phase = 4
			elapsed = 0.0
	elif phase == 4 and elapsed >= 0.05:
		_check_restart()
		if not failed:
			print("sos_encounter_test: PASS: rescues, spawn ramp, fixed squad, fire, RL isolation, and restart")
			quit(0)
	return false


func _check_initial_sos() -> void:
	first_recruit = arena.squad.specialists[0]
	if not is_instance_valid(first_recruit):
		_fail("the game did not create its first SOS recruit")
		return
	if arena.squad.specialists.size() != 3 or not first_recruit.is_waiting() or arena.squad.size() != 1:
		_fail("run did not begin solo with three waiting specialists")
	if first_recruit.position != Squad.SOS_POSITIONS[0] or first_recruit.position.length() <= 320.0:
		_fail("first SOS recruit was not at the deterministic offscreen position")
	_check_specialist_sprite(first_recruit)
	game.hud.update_sos_pointers()
	var pointer := game.get_node("CanvasLayer/SOSPointer") as Label
	if not pointer.visible or pointer.position.x < 500.0:
		_fail("first offscreen SOS did not produce a readable edge pointer")


func _check_second_sos() -> void:
	if not first_recruit.is_following() or not is_instance_valid(second_recruit):
		_fail("first rescue did not reveal the second SOS")
		return
	if arena.squad.specialists.size() != 3 or not second_recruit.is_waiting():
		_fail("Engineer SOS was not waiting")
	if second_recruit.position != Squad.SOS_POSITIONS[1]:
		_fail("second recruit did not receive its deterministic position and V slot")
	_check_specialist_sprite(second_recruit)
	game.hud.update_sos_pointers()
	if not game.hud.sos_pointers[1].visible:
		_fail("SOS pointer did not advance to the second recruit")
	_check_spawn_pressure(2.0)


func _observe_full_squad() -> void:
	game.hud.update_sos_pointers()
	for child in arena.projectiles_root.get_children():
		var projectile := child as Projectile
		if (
			not projectile.hostile
			and projectile.position.distance_to(second_recruit.position) < 30.0
			and is_equal_approx(projectile.velocity.length(), Squadmate.WEAPONS[Squadmate.Role.ENGINEER]["speed"])
		):
			saw_second_shot = true
	for child in arena.effects_root.get_children():
		if child.name == &"SquadMuzzleFlash":
			saw_squad_flash = true


func _check_full_squad() -> void:
	if arena.squad.size() != 3 or arena.squad.specialists.size() != 3:
		_fail("second proximity rescue did not complete the trio")
	if not first_recruit.is_following() or not second_recruit.is_following():
		_fail("both rescued characters did not remain in the squad")
	if game.hud.sos_pointers.any(func(pointer): return pointer.visible):
		_fail("SOS remained after reaching the three-character maximum")
	if not saw_second_shot or not saw_squad_flash:
		_fail("second recruit did not independently fire its shotgun")
	_check_spawn_pressure(3.0)

	_check_fixed_squad()

	var saved_position := arena.player.position
	arena.player.position = Squad.SOS_POSITIONS[2]
	arena.squad.update(0.0)
	if arena.squad.size() != 3 or not arena.squad.specialists[2].is_waiting():
		_fail("third rescue exceeded the squad cap")
	arena.player.position = saved_position

	first_recruit.consume_weapon(0.5)
	second_recruit.consume_weapon(1.0)
	arena.player.tick_movement(1.0)
	first_recruit.tick(0.6, arena.player.position, arena.player.aim_direction)
	if not arena.player.weapon_ready() or not first_recruit.weapon_ready() or second_recruit.weapon_ready():
		_fail("the three squad members did not keep independent weapon cooldowns")

	_clear_children(arena.projectiles_root)
	target.position = arena.player.position + Vector2(130, 90)
	arena.combat.fire_enemy(target)
	var hostile := arena.projectiles_root.get_child(0) as Projectile
	var expected_direction := (arena.player.position - target.position).normalized()
	if hostile.velocity.normalized().dot(expected_direction) < 0.999:
		_fail("enemy fire targeted a follower instead of the leader")

	var hp_before := arena.player.hp
	var follower_hit := Projectile.new()
	follower_hit.position = second_recruit.position
	follower_hit.setup(Vector2.ZERO, 0.0, 9.0, true)
	arena.projectiles_root.add_child(follower_hit)
	arena.combat.resolve_projectiles(0.0)
	if arena.player.hp != hp_before - 9.0 or not follower_hit.is_queued_for_deletion():
		_fail("hostile projectile did not damage shared HP through the follower")


func _check_fixed_squad() -> void:
	for direction in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN, Vector2.ZERO]:
		arena.player.controller.move_action = direction
		arena.player.tick_movement(0.1)
		arena.squad.update(0.1)
		for member in [first_recruit, second_recruit]:
			if member.position != member.squad_position(arena.player.position):
				_fail("squad separated during movement or stop")
			var expected := &"idle" if direction.is_zero_approx() else &"walk"
			if member._sprite.animation != expected:
				_fail("squad animation did not match movement")


func _check_spawn_pressure(target_multiplier: float) -> void:
	var base_rate := minf(
		Spawner.BASE_RATE_CAP,
		Spawner.BASE_RATE_START + arena.run_time / Arena.RUN_DURATION,
	)
	var starting_rate := arena.spawner.spawn_rate
	arena.spawner.update_rate(Spawner.SQUAD_SPAWN_RAMP_DURATION * 0.5, arena.run_time, arena.squad.size())
	if (
		arena.spawner.spawn_rate <= starting_rate
		or arena.spawner.spawn_rate >= base_rate * target_multiplier
	):
		_fail("recruit spawn pressure did not ramp smoothly")
	arena.spawner.update_rate(Spawner.SQUAD_SPAWN_RAMP_DURATION, arena.run_time, arena.squad.size())
	if not is_equal_approx(arena.spawner.spawn_rate, base_rate * target_multiplier):
		_fail("recruit spawn pressure did not reach its 100% step")


func _check_restart() -> void:
	game.hud.update_sos_pointers()
	if arena.squad.size() != 1 or arena.squad.specialists.size() != 3:
		_fail("restart did not restore the solo squad and first encounter")
	elif not arena.squad.specialists[0].is_waiting():
		_fail("restart did not restore the first waiting SOS")
	elif arena.squad.specialists[0].position != Squad.SOS_POSITIONS[0]:
		_fail("first SOS position changed across restart")
	elif not (game.get_node("CanvasLayer/SOSPointer") as Label).visible:
		_fail("first SOS pointer did not return after restart")
	else:
		var solo_base_rate := minf(
			Spawner.BASE_RATE_CAP,
			Spawner.BASE_RATE_START + arena.run_time / Arena.RUN_DURATION,
		)
		if not is_equal_approx(arena.spawner.spawn_rate, solo_base_rate):
			_fail("restart did not restore solo spawn pressure")


func _check_specialist_sprite(squadmate: Node2D) -> void:
	var sprite := squadmate.get_node("AnimatedSprite2D") as AnimatedSprite2D
	var role_name: String = Squadmate.WEAPONS[squadmate.role]["name"].to_lower()
	if sprite.sprite_frames.get_frame_texture(&"idle", 0).resource_path != "res://assets/characters/%s_idle.png" % role_name:
		_fail("recruit did not use its accepted specialist sprite")
	if sprite.sprite_frames.get_frame_count(&"walk") != 4 or sprite.modulate != Color.WHITE:
		_fail("specialist walk or authored palette changed")
	if not squadmate.find_children("*", "CollisionObject2D", true, false).is_empty():
		_fail("recruit unexpectedly owns physics nodes instead of centralized separation")


func _clear_children(container: Node) -> void:
	for child in container.get_children():
		child.free()


func _fail(message: String) -> void:
	failed = true
	push_error("sos_encounter_test: %s" % message)
	quit(1)
