extends SceneTree
## End to end: the human game from start to victory, defeat and restart.

var game: Node
var arena: Arena
var elapsed := 0.0
var saw_hostile_projectile := false
var saw_movement_directed_shot := false
var saw_player_muzzle_flash := false
var saw_enemy_muzzle_flash := false
var saw_hit_impact := false
var saw_enemy_death := false
var saw_enemy_death_motion := false
var saw_body_dissolve := false
var saw_xp_during_death := false
var saw_xp_after_death := false
var saw_xp_spawn_pop := false
var enemy_death_effect: WeakRef
var enemy_death_initial_region := Rect2()
var failed := false
var setup_done := false
var spawned_kinds := {}
var spawned_enemies := {}
var initial_enemy_textures := {}
var animated_enemy_kinds := {}
var phase := 0
var saw_walk_animation := false
var saw_centered_camera := false


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	var packed: PackedScene = load("res://scenes/game.tscn")
	game = packed.instantiate()
	game.run_duration = 1.5
	root.add_child(game)
	_setup_game()


func _setup_game() -> void:
	arena = game.get_node("Arena") as Arena
	arena.player.position = Vector2(440, 0)
	arena.player.aim_direction = Vector2.UP
	var prop_probe := Rect2(-640, -480, 1280, 960)
	var props := WorldView.props_in(prop_probe, arena.arena_seed)
	if props.is_empty() or props != WorldView.props_in(prop_probe, arena.arena_seed):
		_fail("infinite world props were missing or unstable")
	var prop_kinds := {}
	for prop in props:
		prop_kinds[prop[0]] = true
	if prop_kinds.size() != WorldView.PROP_TEXTURES.size():
		_fail("not every environment prop was present in the deterministic world")
	if Projectile.PLAYER_TEXTURE == null or Projectile.ENEMY_TEXTURE == null or XPOrb.TEXTURE == null:
		_fail("projectile or XP production art is missing")
	if Effects.MUZZLE_FLASH_TEXTURE == null or Effects.HIT_IMPACT_TEXTURE == null:
		_fail("combat feedback art is missing")
	_check_damage_model()
	_check_damage_feedback()
	_check_spawn_schedule()
	if "texture(TEXTURE" in Effects.PULVERIZE_SHADER.code:
		_fail("pixel dissolver resampled and tinted the source sprite")
	_check_death_sheets()
	_check_death_runtime()
	var death_variant_hashes := {}
	for variant in Combat.DEATH_MOTION_VARIANTS:
		death_variant_hashes[hash(variant)] = true
	if death_variant_hashes.size() != 10:
		_fail("enemy-death motion variants are not unique")
	_check_enemy_body_motion()
	_check_rifle_gait()
	var death_probe := Enemy.new()
	death_probe.position = Vector2(520, 0)
	death_probe.setup(arena.player, 1.0, 1.0, Enemy.Kind.RIFLE)
	death_probe.hp = 1.0
	arena.enemies_root.add_child(death_probe)

	for entry in [
		[Enemy.Kind.SCRAPPER, Vector2(90, -100)],
		[Enemy.Kind.RIFLE, Vector2(150, 0)],
		[Enemy.Kind.SHIELD, Vector2(-120, 0)],
		[Enemy.Kind.BRUTE, Vector2(0, 140)],
	]:
		var enemy := Enemy.new()
		enemy.position = entry[1]
		enemy.setup(arena.player, 1.0, 1.0, entry[0])
		if enemy.kind == Enemy.Kind.RIFLE:
			enemy.max_hp = 100.0
			enemy.hp = enemy.max_hp
		arena.enemies_root.add_child(enemy)
		spawned_kinds[enemy.kind] = true
		spawned_enemies[enemy.kind] = enemy
		if enemy.get_child_count() == 0 or (enemy.get_child(0) as Sprite2D).texture == null:
			_fail("enemy production sprite is missing")
		else:
			initial_enemy_textures[enemy.kind] = (enemy.get_child(0) as Sprite2D).texture

	var player_sprite := arena.player.get_node("AnimatedSprite2D") as AnimatedSprite2D
	if player_sprite.sprite_frames.get_frame_count(&"walk") != 4:
		_fail("four-frame player walk animation is missing")
		return
	var upper_body_poses := {}
	for frame in 4:
		var image := player_sprite.sprite_frames.get_frame_texture(&"walk", frame).get_image()
		if image.get_size() != Vector2i(32, 32) or image.get_used_rect().end.y != 30:
			_fail("player walk changed frame size or foot baseline")
		upper_body_poses[hash(image.get_region(Rect2i(0, 0, 32, 20)).get_data())] = true
	if upper_body_poses.size() != 4:
		_fail("player walk repeats a frozen upper-body pose")
	arena.rng.seed = 42
	Input.action_press("move_right")
	setup_done = true


func _process(delta: float) -> bool:
	if not setup_done:
		return false
	elapsed += delta
	var player_sprite := arena.player.get_node("AnimatedSprite2D") as AnimatedSprite2D
	if player_sprite.animation == &"walk":
		saw_walk_animation = true
	var camera := game.get_node("Camera2D") as Camera2D
	if (
		not camera.position_smoothing_enabled
		and camera.get_screen_center_position().distance_to(arena.player.position) < 0.01
	):
		saw_centered_camera = true
	for kind in spawned_enemies:
		var enemy = spawned_enemies[kind]
		if (
			is_instance_valid(enemy)
			and not enemy.is_queued_for_deletion()
			and (enemy.get_child(0) as Sprite2D).texture != initial_enemy_textures[kind]
		):
			animated_enemy_kinds[kind] = true
	if phase == 0 and elapsed >= 0.25 and Input.is_action_pressed("move_right"):
		Input.action_release("move_right")
	for projectile in arena.projectiles_root.get_children():
		var shot := projectile as Projectile
		if shot.hostile:
			saw_hostile_projectile = true
		elif shot.position.x > 400.0 and shot.velocity.normalized().dot(Vector2.RIGHT) > 0.99:
			saw_movement_directed_shot = true
	for effect in arena.effects_root.get_children():
		var sprite := effect as Sprite2D
		if (
			effect.name == &"PlayerMuzzleFlash"
			and sprite.texture == Effects.MUZZLE_FLASH_TEXTURE
			and sprite.modulate == Color.WHITE
		):
			saw_player_muzzle_flash = true
		elif (
			effect.name == &"EnemyMuzzleFlash"
			and sprite.texture == Effects.MUZZLE_FLASH_TEXTURE
			and sprite.modulate.r > sprite.modulate.g * 2.0
		):
			saw_enemy_muzzle_flash = true
		elif effect.name == &"HitImpact" and sprite.texture == Effects.HIT_IMPACT_TEXTURE:
			saw_hit_impact = true
		elif effect.name == &"EnemyDeath":
			saw_enemy_death = true
			if (
				sprite.material is ShaderMaterial
				and (sprite.material as ShaderMaterial).get_shader_parameter(&"dissolve") > 0.0
			):
				saw_body_dissolve = true
			if sprite.texture != Effects.DEATH_TEXTURES[Enemy.Kind.RIFLE] or not sprite.region_enabled:
				_fail("rifle enemy did not use its authored defeat sheet")
			if enemy_death_effect == null:
				enemy_death_effect = weakref(effect)
				enemy_death_initial_region = sprite.region_rect
			elif enemy_death_effect.get_ref() == effect and sprite.region_rect != enemy_death_initial_region:
				saw_enemy_death_motion = true
	if enemy_death_effect != null:
		var death_is_visible := enemy_death_effect.get_ref() != null
		for orb in arena.orbs_root.get_children():
			if (orb as XPOrb).visible:
				if death_is_visible:
					saw_xp_during_death = true
				else:
					saw_xp_after_death = true
					if (orb as XPOrb).scale != Vector2.ONE:
						saw_xp_spawn_pop = true
		if not death_is_visible and arena.player.xp > 0.0:
			saw_xp_after_death = true

	if failed:
		return false

	if phase == 0 and elapsed >= 1.8:
		if (
			not spawned_kinds.has(Enemy.Kind.SCRAPPER)
			or not spawned_kinds.has(Enemy.Kind.RIFLE)
			or not spawned_kinds.has(Enemy.Kind.SHIELD)
			or not spawned_kinds.has(Enemy.Kind.BRUTE)
		):
			_fail("production enemy family was not present")
		if not saw_walk_animation or arena.player.position.x <= 0.0:
			_fail("movement input did not drive the player walk animation")
		if player_sprite.animation != &"idle":
			_fail("stopping movement did not restore the player idle pose")
		if not saw_centered_camera:
			_fail("player did not remain at the exact screen center while moving")
		if arena._draw_chunk.x < 1:
			_fail("infinite floor did not advance to the player's world chunk")
		if not saw_movement_directed_shot:
			_fail("player fire did not follow movement direction")
		if animated_enemy_kinds.size() != Enemy.Kind.size():
			_fail("not every enemy family advanced its two-frame movement cycle")
		var brute := spawned_enemies[Enemy.Kind.BRUTE] as Enemy
		if is_instance_valid(brute) and not (brute.get_child(0) as Sprite2D).flip_h:
			_fail("armored brute faced away from its walking direction")
		var scrapper := spawned_enemies[Enemy.Kind.SCRAPPER] as Enemy
		if is_instance_valid(scrapper) and not (scrapper.get_child(0) as Sprite2D).flip_h:
			_fail("scrapper faced away from its walking direction")
		if not saw_hostile_projectile:
			_fail("rifle enemy never fired a hostile projectile")
		if not saw_player_muzzle_flash or not saw_enemy_muzzle_flash or not saw_hit_impact:
			_fail("player flash, enemy flash, or hit impact was not shown")
		if not saw_enemy_death:
			_fail("lethal projectile hit did not show enemy-death feedback")
		elif not saw_enemy_death_motion:
			_fail("enemy-death feedback did not animate")
		elif not saw_body_dissolve:
			_fail("fallen enemy body did not visibly dismantle during pulverization")
		elif enemy_death_effect.get_ref() != null:
			_fail("enemy-death feedback outlived its brief effect window")
		if saw_xp_during_death or not saw_xp_after_death or not saw_xp_spawn_pop:
			_fail("XP did not replace the fallen enemy after its animation")
		if arena.alive or not arena.won:
			_fail("extraction timer did not finish in victory")
		if "MISSION COMPLETE" not in str(game.get_node("CanvasLayer/CenterMessage").text):
			_fail("victory feedback was not shown")
		Input.action_press("restart")
		phase = 1
		elapsed = 0.0
	elif phase == 1 and elapsed >= 0.2:
		Input.action_release("restart")
		if not arena.alive or arena.won:
			_fail("restart input did not begin a fresh run")
		arena.player.take_damage(Player.MAX_HP * 2.0)
		phase = 2
		elapsed = 0.0
	elif phase == 2 and elapsed >= 0.2:
		if arena.alive or arena.won:
			_fail("lethal damage did not finish in defeat")
		if "MISSION FAILED" not in str(game.get_node("CanvasLayer/CenterMessage").text):
			_fail("defeat feedback was not shown")
		if not failed:
			print("human_game_test: PASS: infinite world, directed fire, art, death feedback, facing, combat, and restart")
			quit(0)
	return false


func _fail(message: String) -> void:
	failed = true
	push_error("human_game_test: %s" % message)
	quit(1)


func _check_damage_model() -> void:
	if (
		arena.player.damage_min != Player.BASE_DAMAGE_MIN
		or arena.player.damage_max != Player.BASE_DAMAGE_MAX
		or Player.HP_BAR_Y <= Player.RADIUS
	):
		_fail("player damage range or lower health-bar position is incorrect")
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	var rolls := {}
	for _roll in 32:
		var amount := arena.player.roll_damage(rng)
		if amount < arena.player.damage_min or amount > arena.player.damage_max:
			_fail("player damage escaped its declared range")
		rolls[amount] = true
	if rolls.size() < 2:
		_fail("player damage did not vary inside its range")

	var expected_enemy_ranges := [
		Vector2i(3, 5),
		Vector2i(15, 21),
		Vector2i(24, 32),
		Vector2i(8, 10),
	]
	for kind in Enemy.Kind.size():
		if Enemy.ARCHETYPES[kind]["damage_range"] != expected_enemy_ranges[kind]:
			_fail("authored enemy damage range is missing")
	var scrapper := Enemy.ARCHETYPES[Enemy.Kind.SCRAPPER]
	if (
		float(scrapper["hp"]) != 18.0
		or float(scrapper["speed"]) != 96.0
		or float(scrapper["radius"]) != 8.0
	):
		_fail("scrapper fodder profile is incorrect")


func _check_damage_feedback() -> void:
	var enemy := Enemy.new()
	enemy.position = Vector2(60.0, 0.0)
	enemy.setup(arena.player, 1.0, 1.0, Enemy.Kind.RIFLE)
	enemy.max_hp = 100.0
	enemy.hp = enemy.max_hp
	arena.enemies_root.add_child(enemy)
	var shot := Projectile.new()
	shot.position = enemy.position
	shot.setup(Vector2.RIGHT, 0.0, 23.0)
	arena.projectiles_root.add_child(shot)
	arena.combat.resolve_projectiles(0.0)
	if enemy.hp != 77.0 or (enemy.get_child(0) as Sprite2D).modulate == Color.WHITE:
		_fail("nonlethal hit did not apply damage and flash the enemy")
	var found_number := false
	for effect in arena.effects_root.get_children():
		if effect.name == &"DamageNumber" and (effect as Label).text == "23":
			found_number = true
	if not found_number:
		_fail("hit did not display its rolled damage")
	enemy.tick(Enemy.HIT_FLASH_DURATION + 0.01)
	if (enemy.get_child(0) as Sprite2D).modulate != Color.WHITE:
		_fail("enemy hit flash did not clear")
	enemy.free()


func _check_spawn_schedule() -> void:
	var saved_time := arena.run_time
	var saved_rng_state := arena.rng.state
	for checkpoint in [
		[0.0, [Enemy.Kind.SCRAPPER]],
		[29.99, [Enemy.Kind.SCRAPPER]],
		[30.0, [Enemy.Kind.SCRAPPER, Enemy.Kind.RIFLE]],
		[74.99, [Enemy.Kind.SCRAPPER, Enemy.Kind.RIFLE]],
		[75.0, [Enemy.Kind.SCRAPPER, Enemy.Kind.RIFLE, Enemy.Kind.SHIELD]],
		[149.99, [Enemy.Kind.SCRAPPER, Enemy.Kind.RIFLE, Enemy.Kind.SHIELD]],
		[150.0, [Enemy.Kind.SCRAPPER, Enemy.Kind.RIFLE, Enemy.Kind.SHIELD, Enemy.Kind.BRUTE]],
	]:
		arena.run_time = checkpoint[0]
		var seen := {}
		for _sample in 300:
			seen[arena.spawner.pick_kind(arena.rng, arena.run_time)] = true
		for kind in seen:
			if kind not in checkpoint[1]:
				_fail("enemy role appeared before its scheduled introduction")
		if seen.size() != checkpoint[1].size():
			_fail("enemy role did not appear at its scheduled introduction")
	arena.run_time = saved_time
	arena.rng.state = saved_rng_state


func _check_death_sheets() -> void:
	if (
		Effects.DEATH_TEXTURES.size() != Enemy.Kind.size()
		or Effects.DEATH_FRAME_SIZES.size() != Enemy.Kind.size()
		or Effects.DEATH_VARIANT_COUNTS != [3, 3, 3, 1]
	):
		_fail("authored enemy-death sheet mapping is incomplete")
		return
	for kind in Enemy.Kind.size():
		var texture := Effects.DEATH_TEXTURES[kind]
		var frame_size := Effects.DEATH_FRAME_SIZES[kind]
		var variant_count := Effects.DEATH_VARIANT_COUNTS[kind]
		if texture.get_size() != frame_size * Vector2(Effects.DEATH_FRAME_COUNT, variant_count):
			_fail("enemy-death sheet has an invalid frame grid")
			return
		var image := texture.get_image()
		var settled_pose_hashes := {}
		for variant in variant_count:
			for frame in Effects.DEATH_FRAME_COUNT:
				var frame_image := image.get_region(Rect2i(
					Vector2i(frame * int(frame_size.x), variant * int(frame_size.y)),
					Vector2i(frame_size),
				))
				if frame_image.get_used_rect().position.y < 4:
					_fail("enemy-death frame contains pixels from the preceding sheet row")
					return
			var settled_pose := image.get_region(Rect2i(
				Vector2i((Effects.DEATH_FRAME_COUNT - 1) * int(frame_size.x), variant * int(frame_size.y)),
				Vector2i(frame_size),
			))
			settled_pose_hashes[hash(settled_pose.get_data())] = true
		if settled_pose_hashes.size() != variant_count:
			_fail("enemy-death variants do not end in distinct poses")
			return
		var live_bounds := (
			(Enemy.ARCHETYPES[kind]["walk_frames"][0] as Texture2D).get_image().get_used_rect()
		)
		var first_frame := image.get_region(Rect2i(Vector2i.ZERO, Vector2i(frame_size)))
		var death_bounds := first_frame.get_used_rect()
		var live_area := live_bounds.size.x * live_bounds.size.y
		var death_area := death_bounds.size.x * death_bounds.size.y
		if absf(float(death_area - live_area)) / live_area > 0.1:
			_fail("enemy-death animation changes scale on its first frame: kind %d" % kind)
			return


func _check_death_runtime() -> void:
	for kind in Enemy.Kind.size():
		var enemy := Enemy.new()
		enemy.setup(arena.player, 1.0, 1.0, kind)
		arena.combat.enemy_death(enemy, 1.0)
		var effect := arena.effects_root.get_child(arena.effects_root.get_child_count() - 1) as Sprite2D
		var orb := arena.orbs_root.get_child(arena.orbs_root.get_child_count() - 1) as XPOrb
		if (
			effect.texture != Effects.DEATH_TEXTURES[kind]
			or effect.region_rect.size != Effects.DEATH_FRAME_SIZES[kind]
			or effect.modulate != Color.WHITE
		):
			_fail("enemy kind did not select its authored death sheet")
		effect.free()
		orb.free()
		enemy.free()
	arena.combat.death_index = 0


func _check_rifle_gait() -> void:
	var frames: Array = Enemy.ARCHETYPES[Enemy.Kind.RIFLE]["walk_frames"]
	var frame_step: float = 1.0 / Enemy.ARCHETYPES[Enemy.Kind.RIFLE]["walk_fps"] + 0.001
	var enemy := Enemy.new()
	enemy.setup(arena.player, 1.0, 1.0, Enemy.Kind.RIFLE)
	var sprite := enemy.get_child(0) as Sprite2D
	var resting_texture := sprite.texture
	var poses := {}
	for frame in frames.size():
		enemy.position = arena.player.position + Vector2(-300, 0)
		enemy.tick(frame_step)
		poses[sprite.texture] = true
	if poses.size() != frames.size():
		_fail("rifle enemy did not cycle through its walk poses")
	enemy.position = arena.player.position + Vector2(-140, 0)
	enemy.tick(frame_step)
	if not enemy.velocity.is_zero_approx() or sprite.texture != resting_texture:
		_fail("rifle enemy did not settle while holding firing range")
	enemy.position = arena.player.position + Vector2(-20, 0)
	enemy.tick(frame_step)
	if enemy.velocity.x >= 0.0 or sprite.texture == resting_texture or sprite.flip_h:
		_fail("rifle enemy did not animate its retreat while facing the target")
	enemy.free()


func _check_enemy_body_motion() -> void:
	for archetype in Enemy.ARCHETYPES:
		var upper_poses := {}
		var lower_poses := {}
		for texture: Texture2D in archetype["walk_frames"]:
			var image := texture.get_image()
			var split := image.get_height() * 2 / 3
			upper_poses[hash(image.get_region(Rect2i(0, 0, image.get_width(), split)).get_data())] = true
			lower_poses[hash(image.get_region(Rect2i(0, split, image.get_width(), image.get_height() - split)).get_data())] = true
		if upper_poses.size() != 4 or lower_poses.size() != 4:
			_fail("enemy walk must have four distinct upper-body and leg poses")
