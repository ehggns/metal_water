extends SceneTree
## Deterministic combat of each role: aim, burst, piercing, pellets, knockback and healing.

var arena: Arena
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	arena = (load("res://scenes/arena.tscn") as PackedScene).instantiate()
	root.add_child(arena)
	arena.set_physics_process(false)
	arena.player.controller.set_physics_process(false)
	_check_assault()
	_check_sniper()
	_check_engineer()
	_check_medic()
	_check_recruitment_orders()
	arena.reset_episode()
	_check(arena.player._burst_shots == 0 and arena.squad.size() == 1, "restart clears burst and squad")
	for member in arena.squad.specialists:
		_check(member.is_waiting() and not member.weapon_ready(), "restart restores waiting specialists")
		var sprite := member.get_node("AnimatedSprite2D") as AnimatedSprite2D
		_check(sprite.sprite_frames.get_frame_count(&"walk") == 4, "four accepted walk frames")
	await process_frame
	arena.free()
	if not failed:
		print("role_combat_test: PASS: bursts, targeting, piercing, spread, random handgun, healing, restart")
	quit(1 if failed else 0)


func _check_assault() -> void:
	var player := arena.player
	player.controller.move_action = Vector2.UP
	player.tick_movement(0.0)
	player.controller.move_action = Vector2.ZERO
	for bullet in Player.BURST_SIZE:
		_check(player.weapon_ready(), "Assault ready for next bullet")
		arena.combat.fire_player(player.aim_direction)
		player.consume_weapon()
		var shot := arena.projectiles_root.get_child(bullet) as Projectile
		_check(shot.velocity.normalized().is_equal_approx(Vector2.UP), "stopped Assault keeps movement aim")
		_check(shot.max_distance == Player.BURST_RANGE, "Assault has shorter reach than Sniper")
		_check(not player.weapon_ready(), "burst bullets are sequential")
		if bullet < Player.BURST_SIZE - 1:
			player.tick_movement(Player.BURST_SHOT_INTERVAL)
	player.tick_movement(Player.BURST_SHOT_INTERVAL)
	_check(not player.weapon_ready(), "longer cooldown after burst")
	player.tick_movement(player.fire_interval * 2.0)
	_check(player.weapon_ready(), "next burst becomes ready")
	_clear_combat()


func _check_sniper() -> void:
	var sniper: Squadmate = arena.squad.specialists[Squadmate.Role.SNIPER]
	arena.combat.fire_squadmate(sniper)
	_check(arena.projectiles_root.get_child_count() == 0, "waiting specialist cannot fire")
	sniper.recruit()
	sniper.position = Vector2.ZERO
	arena.combat.fire_squadmate(sniper)
	_check(sniper.weapon_ready(), "Sniper holds fire without target")
	var beyond := _enemy(Vector2(750, 0))
	arena.combat.fire_squadmate(sniper)
	_check(arena.projectiles_root.get_child_count() == 0, "Sniper ignores out-of-range target")
	beyond.free()
	var far := _enemy(Vector2(300, 0))
	var third := _enemy(Vector2(220, 0))
	var second := _enemy(Vector2(140, 0))
	var nearest := _enemy(Vector2(60, 0))
	arena.combat.fire_squadmate(sniper)
	var shot := arena.projectiles_root.get_child(0) as Projectile
	_check(shot.velocity.normalized().is_equal_approx(Vector2.RIGHT), "Sniper aims at closest enemy")
	var damage := shot.damage
	arena.combat.resolve_projectiles(0.07)
	_check(nearest.hp == 1000.0 - damage, "fast projectile hits crossed enemy")
	arena.combat.resolve_projectiles(0.0)
	_check(nearest.hp == 1000.0 - damage, "piercing cannot hit same enemy twice")
	arena.combat.resolve_projectiles(0.4)
	_check(second.hp == 1000.0 - damage and third.hp == 1000.0 - damage, "pierces next two enemies")
	_check(far.hp == 1000.0 and shot.is_queued_for_deletion(), "pierce limit follows path order")
	_clear_combat()
	var boundary := _enemy(Vector2(700, 0))
	var outside := _enemy(Vector2(740, 0))
	sniper.consume_weapon(0.0)
	arena.combat.fire_squadmate(sniper)
	arena.combat.resolve_projectiles(1.0)
	_check(boundary.hp < 1000.0 and outside.hp == 1000.0, "range endpoint collision without overshoot")
	_clear_combat()


func _check_engineer() -> void:
	var engineer: Squadmate = arena.squad.specialists[Squadmate.Role.ENGINEER]
	engineer.recruit()
	engineer.position = Vector2.ZERO
	arena.rng.seed = 42
	arena.combat.fire_squadmate(engineer)
	var pellets := arena.projectiles_root.get_children()
	_check(pellets.size() == 7, "Engineer emits seven pellets without a target")
	var center := (pellets[3] as Projectile).velocity.normalized()
	for index in pellets.size():
		var pellet := pellets[index] as Projectile
		var expected_angle := Squadmate.SHOTGUN_SPREAD * (float(index) / 6.0 - 0.5)
		_check(is_equal_approx(center.angle_to(pellet.velocity.normalized()), expected_angle), "pellets share one cone center")
		_check(pellet.damage >= 6.0 and pellet.damage <= 9.0, "independent shotgun damage")
		_check(pellet.max_distance == 180.0, "short shotgun reach")
	arena.combat.fire_squadmate(engineer)
	_check(arena.projectiles_root.get_child_count() == 7, "shotgun cooldown prevents duplicate blast")
	_clear_combat()
	engineer.consume_weapon(0.0)
	arena.combat.fire_squadmate(engineer)
	var next_center := (arena.projectiles_root.get_child(3) as Projectile).velocity.normalized()
	_check(not center.is_equal_approx(next_center), "new blast chooses a new direction")
	_clear_combat()


func _check_medic() -> void:
	var medic: Squadmate = arena.squad.specialists[Squadmate.Role.MEDIC]
	arena.player.hp = 50.0
	medic.heal_cooldown = 0.0
	arena.squad.heal(medic)
	_check(arena.player.hp == 50.0, "waiting Medic cannot heal")
	medic.recruit()
	arena.squad.heal(medic)
	_check(arena.player.hp == 50.0, "recruitment starts healing on cooldown")
	medic.tick(Squadmate.HEAL_INTERVAL, Vector2.ZERO, Vector2.RIGHT)
	arena.squad.heal(medic)
	_check(arena.player.hp == 62.0 and arena.player.heal_flash > 0.0 and medic.heal_flash > 0.0, "heal and both visual cues")
	arena.squad.heal(medic)
	_check(arena.player.hp == 62.0, "healing respects its own cooldown")
	medic.tick(Squadmate.HEAL_INTERVAL, Vector2.ZERO, Vector2.RIGHT)
	arena.player.hp = arena.player.max_hp
	arena.squad.heal(medic)
	_check(medic.heal_cooldown == 0.0, "full HP retains heal readiness")
	arena.player.hp = arena.player.max_hp - 1.0
	arena.squad.heal(medic)
	_check(arena.player.hp == arena.player.max_hp, "no overheal")
	medic.heal_cooldown = 0.0
	arena.player.hp = 0.0
	arena.squad.heal(medic)
	_check(arena.player.hp == 0.0, "no revival")
	arena.player.hp = 50.0
	arena.alive = false
	arena.squad.heal(medic)
	_check(arena.player.hp == 50.0, "no healing after run ends")
	arena.alive = true
	arena.player.damage_min = 200
	arena.player.damage_max = 300
	arena.combat.fire_squadmate(medic)
	_check(arena.projectiles_root.get_child_count() == 1, "Medic fires one handgun bullet without target")
	var shot := arena.projectiles_root.get_child(0) as Projectile
	_check(shot.damage >= 8.0 and shot.damage <= 12.0, "handgun does not inherit Assault damage")
	var direction := shot.velocity.normalized()
	_clear_combat()
	medic.consume_weapon(0.0)
	arena.combat.fire_squadmate(medic)
	_check(not direction.is_equal_approx((arena.projectiles_root.get_child(0) as Projectile).velocity.normalized()), "handgun chooses a fresh random direction")
	_check(medic.heal_cooldown == 0.0, "weapon does not consume healing readiness")
	_clear_combat()


func _check_recruitment_orders() -> void:
	for first in Squadmate.Role.size():
		for second in Squadmate.Role.size():
			if first == second:
				continue
			arena.reset_episode()
			arena.player.controller.move_action = Vector2.ZERO
			arena.player.position = Squad.SOS_POSITIONS[first]
			arena.squad.update(Squadmate.RESCUE_DURATION)
			arena.player.position = Squad.SOS_POSITIONS[second]
			arena.squad.update(Squadmate.RESCUE_DURATION)
			_check(arena.squad.size() == 3, "every specialist pair is recruitable")
			_check(arena.squad.specialists[first].squad_slot == 0 and arena.squad.specialists[second].squad_slot == 1, "slots follow recruitment order")
			var remaining := 3 - first - second
			arena.player.position = Squad.SOS_POSITIONS[remaining]
			arena.squad.update(Squadmate.RESCUE_DURATION)
			_check(arena.squad.specialists[remaining].is_waiting(), "every combination respects cap")


func _enemy(at: Vector2) -> Enemy:
	var enemy := Enemy.new()
	enemy.setup(arena.player, 1.0, 1.0, Enemy.Kind.RIFLE)
	enemy.position = at
	enemy.hp = 1000.0
	enemy.max_hp = 1000.0
	arena.enemies_root.add_child(enemy)
	return enemy


func _clear_combat() -> void:
	for container in [arena.enemies_root, arena.projectiles_root, arena.effects_root, arena.orbs_root]:
		for child in container.get_children():
			child.free()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error("role_combat_test: " + message)
