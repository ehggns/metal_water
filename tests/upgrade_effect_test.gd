extends "res://tests/upgrade_test.gd"
## Squad and weapon upgrades change the real game: travel, pickup, armor, range and stats.


func _run() -> void:
	game = (load("res://scenes/game.tscn") as PackedScene).instantiate()
	root.add_child(game)
	game.set_process(false)
	arena = game.arena
	arena.set_physics_process(false)
	var p := arena.player
	var sniper: Squadmate = arena.squad.specialists[0]
	var engineer: Squadmate = arena.squad.specialists[1]
	var medic: Squadmate = arena.squad.specialists[2]
	for member in arena.squad.specialists:
		member.recruit()
	_apply(p, "speed")
	p.controller.move_action = Vector2.RIGHT
	p.tick_movement(1.0)
	_check(p.position.is_equal_approx(Vector2(192.6, 0)), "movement upgrade changes actual travel")
	p.controller.move_action = Vector2.ZERO
	p.position = Vector2.ZERO
	_apply(p, "pickup_radius")
	_apply(p, "xp_gain")
	var orb := XPOrb.new()
	orb.setup(3.0, 1.0, 1)
	orb.position = Vector2(33, 0)
	arena.orbs_root.add_child(orb)
	arena._resolve_orbs(0.0)
	_check(p.xp == 0.0 and not orb.is_queued_for_deletion(), "upgraded pickup cannot collect hidden XP")
	orb._spawn_delay = 0.0
	arena._resolve_orbs(0.0)
	_check(is_equal_approx(p.xp, 3.25) and orb.is_queued_for_deletion(), "pickup radius and fractional XP multiplier apply")
	orb = XPOrb.new()
	orb.setup(1.0)
	orb.position = Vector2(35, 0)
	arena.orbs_root.add_child(orb)
	arena._resolve_orbs(0.0)
	_check(not orb.is_queued_for_deletion(), "outside pickup radius stays uncollected")
	orb.position = Vector2(71, 0)
	orb.tick(0.01, Vector2.ZERO)
	_check(orb.position.x == 71.0, "attraction remains fixed")
	orb.free()
	_apply(p, "armor")
	p.hp = 80
	arena.squad.damage(sniper, 10.0)
	_check(is_equal_approx(p.hp, 70.4166667), "armor protects shared HP through ally hits")
	arena.squad.damage(p, 0.1)
	_check(is_equal_approx(p.hp, 70.3208333), "armor preserves fractional damage")
	var hostile := Projectile.new()
	hostile.position = p.position
	hostile.setup(Vector2.RIGHT, 0, 10, true)
	arena.projectiles_root.add_child(hostile)
	arena.combat.resolve_projectiles(0.0)
	_check(is_equal_approx(p.hp, 60.7375), "armor reduces real hostile projectile damage")
	var touch := Enemy.new()
	touch.setup(p, 1, 1, Enemy.Kind.SCRAPPER)
	touch.position = Vector2.ZERO
	touch.damage = 10
	arena.enemies_root.add_child(touch)
	arena.combat.resolve_contact(0.1)
	_check(is_equal_approx(p.hp, 59.7791667), "armor reduces real contact damage once")
	touch.free()

	for rank in 6:
		_apply(p, "luck")
	for tier in 3:
		arena.rng.seed = 473
		var drops := 0
		var rewards := {}
		for sample in 10000:
			var value := arena.spawner.roll_drop_base(arena.rng, tier, arena.player.luck)
			if value > 0:
				drops += 1
				rewards[value] = rewards.get(value, 0) + 1
		_check(absf(drops / 10000.0 - [0.8, 0.9, 1.0][tier]) < 0.02, "Luck raises tier drop chance")
		_check(rewards.size() == tier + 1, "Luck preserves eligible reward grades")
		if tier == 2:
			_check(absf(float(rewards[6]) / drops - 0.2) < 0.02, "Luck does not increase gold weight")

	_apply(engineer, "spread")
	_apply(engineer, "knockback")
	for shot in arena.projectiles_root.get_children():
		shot.free()
	engineer.position = Vector2.ZERO
	arena.combat.fire_squadmate(engineer)
	var pellets := arena.projectiles_root.get_children()
	_check(pellets.size() == 7 and is_equal_approx(engineer.weapon["spread"], 60 + 30.0 / 9), "spread upgrade leaves pellet count independent")
	var first := pellets[0] as Projectile
	var last := pellets[-1] as Projectile
	_check(is_equal_approx(rad_to_deg(first.velocity.angle_to(last.velocity)), 60 + 30.0 / 9), "live blast uses upgraded spread")
	var victim := Enemy.new()
	victim.setup(p, 100, 1, Enemy.Kind.BRUTE)
	victim.position = Vector2.ZERO
	arena.enemies_root.add_child(victim)
	arena.combat.resolve_projectiles(0.0)
	_check(is_equal_approx(victim.position.length(), 12.0 / 9), "all pellets knock back an enemy only once per blast")
	_check(victim.hp < victim.max_hp - 7 * 5, "multiple pellets still deal damage")
	victim.free()
	for shot in arena.projectiles_root.get_children():
		shot.free()

	var applied := 0
	while not Upgrades.available(arena.player, arena.squad.following()).is_empty() and applied < 300:
		var choice: Dictionary = Upgrades.available(arena.player, arena.squad.following())[0]
		arena.pending_upgrades = 1
		arena.upgrade_choices.assign([choice])
		arena.choose_upgrade(0)
		applied += 1
	_check(applied < 300 and Upgrades.available(arena.player, arena.squad.following()).is_empty(), "all capped upgrades leave the pool")
	_check(p.max_hp == 200 and is_equal_approx(p.speed, 255.6) and p.pickup_radius == 58 and p.xp_gain == 150 and p.armor == 25 and p.luck == 6, "all squad caps")
	_check(p.burst_size == 6 and is_equal_approx(p.burst_shot_interval, 0.05) and p.burst_range == 600 and p.projectile_speed == 720 and p.fire_interval == 0.25, "Assault caps")
	_check(sniper.weapon["hits"] == 6 and sniper.weapon["range"] == 1000 and sniper.weapon["speed"] == 1800 and sniper.weapon["interval"] == 0.75, "Sniper caps")
	_check(engineer.weapon["pellets"] == 11 and engineer.weapon["range"] == 300 and engineer.weapon["knockback"] == 12 and engineer.weapon["interval"] == 0.6, "Engineer caps")
	_check(medic.weapon["range"] == 400 and medic.weapon["speed"] == 960 and medic.weapon["interval"] == 0.35 and medic.heal_amount == 28 and medic.heal_interval == 3, "Medic caps")
	_check(p.upgrade_ranks["damage"] == 9 and sniper.upgrade_ranks["damage"] == 9 and engineer.upgrade_ranks["damage"] == 9 and medic.upgrade_ranks["damage"] == 9, "nine damage choices per weapon")
	sniper.position = Vector2.ZERO
	sniper._fire_cooldown = 0.0
	var targets: Array[Enemy] = []
	for index in 7:
		var target := Enemy.new()
		target.setup(p, 100, 1, Enemy.Kind.RIFLE)
		target.position = Vector2(100 + index * 100, 0)
		arena.enemies_root.add_child(target)
		targets.append(target)
	arena.combat.fire_squadmate(sniper)
	var sniper_shot := arena.projectiles_root.get_child(-1) as Projectile
	_check(sniper_shot.max_distance == 1000 and sniper_shot.velocity.length() == 1800, "Sniper firing uses upgraded range and speed")
	arena.combat.resolve_projectiles(0.6)
	for index in 7:
		_check((targets[index].hp < targets[index].max_hp) == (index < 6), "upgraded Sniper pierces exactly six enemies")
		targets[index].free()
	for projectile in arena.projectiles_root.get_children():
		projectile.free()
	medic._fire_cooldown = 0
	arena.combat.fire_squadmate(medic)
	var medic_shot := arena.projectiles_root.get_child(-1) as Projectile
	_check(medic_shot.max_distance == 400 and is_equal_approx(medic_shot.velocity.length(), 960) and medic._fire_cooldown == 0.35, "Medics fire upgraded handguns")
	medic_shot.free()
	p._burst_shots = 0
	for bullet in 6:
		p.consume_weapon()
		_check(is_equal_approx(p._fire_cooldown, 0.05 if bullet < 5 else 0.5), "upgraded burst timing")
	arena.combat.fire_player(Vector2.RIGHT)
	var shot := arena.projectiles_root.get_child(-1) as Projectile
	_check(shot.max_distance == 600 and shot.velocity.length() == 720, "Assault runtime range and speed")
	shot.free()
	shot = Projectile.new()
	shot.setup(Vector2.RIGHT, 100, 1)
	shot.max_distance = 300
	_check(not shot.tick(2.0) and shot.position.x == 200, "range can outlive default projectile lifetime")
	_check(shot.tick(2.0) and shot.position.x == 300, "extended lifetime still stops at exact range")
	shot.free()

	p.controller.move_action = Vector2.RIGHT
	p.position = Vector2.ZERO
	sniper.position = sniper.squad_position(p.position)
	for step in 120:
		p.tick_movement(1.0 / 60)
		sniper.tick(1.0 / 60, p.position, Vector2.RIGHT)
	_check(sniper.position.distance_to(sniper.squad_position(p.position)) < 0.01, "followers keep up with capped movement speed")
	p.controller.move_action = Vector2.ZERO
	game.hud.debug_text.visible = true
	game._update_hud()
	_check("Pickup radius 58" in game.hud.debug_text.text and "XP gain 150.00%" in game.hud.debug_text.text and "Armor 25.00%" in game.hud.debug_text.text and "Burst 6" in game.hud.debug_text.text, "HUD shows current squad and Assault stats")
	_check("Piercing: 6" in game.hud.specialist_stats.text and "Knockback 12" in game.hud.specialist_stats.text, "HUD shows specialist runtime stats")

	p.upgrade_ranks["luck"] = 5
	p.upgrade_ranks["armor"] = 5
	arena.pending_upgrades = 1
	arena._offer_upgrades()
	game.hud.refresh_upgrade_menu()
	_check(arena.upgrade_choices.size() == 2 and not game.hud.upgrade_buttons[2].visible, "two-choice menu hides unused button")
	_press(KEY_W)
	_check(game.hud.selected_upgrade == 1, "two-choice navigation wraps")
	_press(KEY_SPACE)
	arena.pending_upgrades = 2
	arena._offer_upgrades()
	game.hud.refresh_upgrade_menu()
	_check(arena.upgrade_choices.size() == 1 and not game.hud.upgrade_buttons[1].visible, "one-choice menu")
	_press(KEY_S)
	_check(game.hud.selected_upgrade == 0, "one-choice navigation wraps")
	_press(KEY_SPACE)
	_check(arena.pending_upgrades == 0 and arena.upgrade_choices.is_empty() and not game.hud.upgrade_panel.visible and arena.process_mode == Node.PROCESS_MODE_INHERIT, "exhausted pool clears pending choices and resumes")

	arena.reset_episode()
	_check(p.pickup_radius == 28 and p.xp_gain == 100 and p.armor == 0 and p.luck == 0 and p.upgrade_ranks.is_empty(), "restart resets squad upgrade values")
	_check(p.burst_size == 3 and p.burst_range == 360 and p.projectile_speed == 480 and is_equal_approx(p.burst_shot_interval, 0.09), "restart resets Assault weapon")
	_check(arena.squad.specialists[1].weapon["spread"] == 60 and arena.squad.specialists[1].weapon["knockback"] == 0 and arena.squad.specialists[1].weapon["pellets"] == 7, "restart resets Engineer weapon")
	engineer = arena.squad.specialists[1]
	engineer.recruit()
	for rank in 9:
		_apply(engineer, "spread")
	_check(engineer.weapon["spread"] == 90 and engineer.weapon["pellets"] == 7, "spread reaches cap without adding pellets")
	for rank in 9:
		_apply(engineer, "pellets")
	_check(engineer.weapon["pellets"] == 11, "pellets keep all ranks after max spread")
	for choice in Upgrades.available(arena.player, arena.squad.following()):
		_check(choice["owner"] != engineer or choice["stat"] not in ["pellets", "spread"], "both options disappear at rank nine")
	await process_frame
	game.free()
	if not failed:
		print("upgrade_effect_test: PASS: squad effects, weapon behavior, caps, menu exhaustion, HUD and restart")
	quit(1 if failed else 0)
