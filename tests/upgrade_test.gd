extends SceneTree
## The level-up flow: choices, the menu, the pause and the effect on stats.

var game: Node2D
var arena: Arena
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	game = (load("res://scenes/game.tscn") as PackedScene).instantiate()
	root.add_child(game)
	game.set_process(false)
	arena = game.arena
	arena.set_physics_process(false)
	_check(arena.player.hp == 80.0 and arena.player.max_hp == 80.0, "playable starting health")
	_award(5.0)
	_check(arena.player.level == 2 and arena.pending_upgrades == 1, "XP earns one choice")
	_check(arena.player.damage_min == 14 and arena.player.damage_max == 20 and arena.player.speed == 180.0, "no automatic playable stat bumps")
	_check(arena.upgrade_choices.size() == 3, "three choices offered while solo")
	var seen := {}
	for choice in arena.upgrade_choices:
		_check(choice["owner"] == arena.player and not seen.has(choice["stat"]), "solo choices are unique and eligible")
		seen[choice["stat"]] = true
	game.hud.refresh_upgrade_menu()
	_check(game.hud.upgrade_panel.visible, "level up opens menu")
	var before := arena.run_time
	var position_before := arena.player.position
	arena._simulate(1.0)
	_check(arena.run_time == before and arena.player.position == position_before, "choice pauses simulation")
	_check(arena.process_mode == Node.PROCESS_MODE_DISABLED, "animations and effects pause with arena")
	_press(KEY_S)
	_check(game.hud.upgrade_buttons[1].has_focus(), "movement keys navigate choices")
	_press(KEY_SPACE)
	_check(arena.pending_upgrades == 0 and not game.hud.upgrade_panel.visible, "one-hand confirmation resumes game")
	_check(arena.process_mode == Node.PROCESS_MODE_INHERIT, "world resumes after selection")

	arena.reset_episode()
	_award(12.0)
	_check(arena.pending_upgrades == 2 and arena.player.level == 3 and arena.player.xp == 1.0, "multiple thresholds preserve XP and queue choices")
	arena.choose_upgrade(-1)
	_check(arena.pending_upgrades == 2, "invalid selection cannot consume choice")
	arena.choose_upgrade(0)
	_check(arena.pending_upgrades == 1 and arena.upgrade_choices.size() == 3, "second level gets its own choice")
	arena.choose_upgrade(0)
	_check(arena.pending_upgrades == 0, "all earned levels resolved")

	arena.reset_episode()
	var sniper: Squadmate = arena.squad.specialists[0]
	var engineer: Squadmate = arena.squad.specialists[1]
	var medic: Squadmate = arena.squad.specialists[2]
	sniper.recruit()
	medic.recruit()
	for choice in Upgrades.available(arena.player, arena.squad.following()):
		_check(choice["owner"] != engineer, "unrecruited specialists excluded")
	_apply(sniper, "damage")
	_check(is_equal_approx(sniper.weapon["damage_min"], 55 + 85.0 / 9) and is_equal_approx(sniper.weapon["damage_max"], 70 + 107.0 / 9), "Sniper damage upgrade")
	_check(arena.player.damage_min == 14 and medic.weapon["damage_min"] == 8, "weapon upgrade affects only owner")
	_check(Squadmate.WEAPONS[0]["damage_min"] == 55, "upgrade does not mutate base stats")
	_apply(sniper, "interval")
	_check(is_equal_approx(sniper.weapon["interval"], (1.5 - 0.75 / 9)), "independent attack cooldown upgrade")
	arena.player.hp = 50.0
	_apply(arena.player, "max_hp")
	_check(arena.player.max_hp == 100.0 and arena.player.hp == 50.0, "maximum HP is capacity, not healing")
	game.hud.debug_text.visible = true
	game._update_hud()
	_check("HP 50.0 / 100" in game.hud.debug_text.text, "HUD uses upgraded maximum")
	_check(is_equal_approx(arena.proxy_snapshot()["hp_frac"], 50.0 / 100.0), "metrics use upgraded maximum")
	_apply(medic, "heal_amount")
	_apply(medic, "heal_interval")
	medic.heal_cooldown = 0.0
	arena.squad.heal(medic)
	_check(is_equal_approx(arena.player.hp, 50 + 12 + 16.0 / 9) and is_equal_approx(medic.heal_cooldown, 6 - 3.0 / 9), "Medic upgrade changes actual healing")
	arena.player.hp = arena.player.max_hp - 1.0
	medic.heal_cooldown = 0.0
	arena.squad.heal(medic)
	_check(arena.player.hp == arena.player.max_hp, "Medic clamps to upgraded maximum")
	var enemy := Enemy.new()
	enemy.setup(arena.player, 1.0, 1.0, Enemy.Kind.RIFLE)
	enemy.position = sniper.position + Vector2(100, 0)
	arena.enemies_root.add_child(enemy)
	for shot in arena.projectiles_root.get_children():
		shot.free()
	arena.combat.fire_squadmate(sniper)
	var projectile := arena.projectiles_root.get_child(0) as Projectile
	_check(projectile.damage >= 64 and projectile.damage <= 82 and is_equal_approx(sniper._fire_cooldown, (1.5 - 0.75 / 9)), "weapon firing reads upgraded stats")

	arena.reset_episode()
	_check(arena.player.max_hp == 80 and arena.player.hp == 80, "restart restores starting health")
	_check(arena.player.speed == 180 and arena.player.damage_min == 14 and arena.player.damage_max == 20, "restart restores starting movement and damage")
	_check(arena.pending_upgrades == 0 and arena.upgrade_choices.is_empty(), "restart clears progression")
	_check(arena.squad.specialists[0].weapon["damage_min"] == 55 and arena.squad.specialists[2].heal_amount == 12, "restart restores specialist stats")
	arena.player.hp = 0.0
	_award(5.0)
	_check(not arena.alive and arena.upgrade_choices.is_empty(), "death takes precedence over level-up")
	await process_frame
	game.free()
	if not failed:
		print("upgrade_test: PASS: XP, pause, keyboard choices, ownership, runtime stats, Medic and restart")
	quit(1 if failed else 0)


func _award(amount: float) -> void:
	var orb := XPOrb.new()
	orb.position = arena.player.position
	orb.setup(amount)
	arena.orbs_root.add_child(orb)
	arena._simulate(0.0)


func _apply(owner: Node2D, stat: String) -> void:
	for choice in Upgrades.available(arena.player, arena.squad.following()):
		if choice["owner"] == owner and choice["stat"] == stat:
			arena.pending_upgrades = 1
			arena.upgrade_choices.assign([choice])
			arena.choose_upgrade(0)
			return
	_check(false, "missing upgrade " + stat)


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = true
	game.hud._input(event)


func _check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error("upgrade_test: " + message)
