class_name Combat
extends RefCounted
## Firing, bullet hits, contact damage, kills and the XP drop rule. Damage to the
## squad goes through Squad.damage (one shared HP pool).

const PROJECTILE_CELL_SIZE := 128.0
const CONTACT_TOLERANCE := 0.01
## The drop rule: each kill takes the next entry. The canister lands at the enemy
## position + drift and appears after death_duration() + DEATH_XP_REVEAL_GAP.
const DEATH_MOTION_VARIANTS: Array[Dictionary] = [
	{"drift": Vector2(-2, 4), "duration": 0.24},
	{"drift": Vector2(2, 4), "duration": 0.24},
	{"drift": Vector2(0, 7), "duration": 0.20},
	{"drift": Vector2(-4, 5), "duration": 0.18},
	{"drift": Vector2(4, 5), "duration": 0.18},
	{"drift": Vector2(-10, 2), "duration": 0.26},
	{"drift": Vector2(10, 2), "duration": 0.26},
	{"drift": Vector2(-3, 3), "duration": 0.28},
	{"drift": Vector2(3, 3), "duration": 0.28},
	{"drift": Vector2(0, 8), "duration": 0.22},
]
const DEATH_HOLD_DURATION := 0.06
const PULVERIZE_DURATION := 0.30
const DEATH_XP_REVEAL_GAP := 0.02
const DRIFT_REFERENCE_RADIUS := 14.0

var death_index := 0

var _arena: Arena


func _init(arena: Arena) -> void:
	_arena = arena


## Fires one leader bullet along `direction`.
func fire_player(direction: Vector2) -> void:
	if absf(direction.x) > 0.01:
		_arena.player.sprite.flip_h = direction.x < 0.0
	var shot := _fire_friendly(
		_arena.player.position,
		direction,
		_arena.player.roll_damage(_arena.rng),
		&"PlayerMuzzleFlash", _arena.player.projectile_speed,
	)
	shot.max_distance = _arena.player.burst_range


## Fires `squadmate` when its weapon is ready: the Sniper at the nearest enemy in
## range, the others in a random direction (the Engineer as a pellet cone).
func fire_squadmate(squadmate: Squadmate) -> void:
	if not squadmate.weapon_ready():
		return
	var weapon: Dictionary = squadmate.weapon
	var direction: Vector2
	if squadmate.role == Squadmate.Role.SNIPER:
		var target := _arena.nearest_enemy(squadmate.position)
		if target == null or squadmate.position.distance_to(target.position) > weapon["range"]:
			return
		direction = (target.position - squadmate.position).normalized()
	else:
		direction = Vector2.from_angle(_arena.rng.randf() * TAU)
	squadmate.face_direction(direction)
	var blast_hits := {}
	for pellet in int(weapon["pellets"]):
		var angle := 0.0
		if squadmate.role == Squadmate.Role.ENGINEER:
			angle = deg_to_rad(weapon["spread"]) * (float(pellet) / (weapon["pellets"] - 1) - 0.5)
		var shot := _fire_friendly(
			squadmate.position, direction.rotated(angle),
			_arena.rng.randi_range(roundi(weapon["damage_min"]), roundi(weapon["damage_max"])),
			&"SquadMuzzleFlash", weapon["speed"], pellet == int(weapon["pellets"]) / 2,
		)
		shot.max_distance = weapon["range"]
		shot.remaining_hits = weapon["hits"]
		shot.knockback = weapon["knockback"]
		shot.knockback_direction = direction
		shot.blast_hits = blast_hits
	squadmate.consume_weapon(weapon["interval"])


func _fire_friendly(
	origin: Vector2,
	direction: Vector2,
	damage: float,
	effect_name: StringName,
	projectile_speed := Player.PROJECTILE_SPEED,
	show_flash := true,
) -> Projectile:
	var shot := _spawn_projectile(origin, direction, projectile_speed, damage, false)
	if show_flash:
		_arena.effects.muzzle(origin, direction, Player.RADIUS, Color.WHITE, effect_name)
	return shot


## Fires one Rifle round from `enemy` at the leader.
func fire_enemy(enemy: Enemy) -> void:
	var direction := _arena.player.position - enemy.position
	_spawn_projectile(
		enemy.position, direction, Enemy.RIFLE_PROJECTILE_SPEED, enemy.roll_damage(_arena.rng), true
	)
	_arena.effects.muzzle(enemy.position, direction, enemy.radius, Color("ff5349"), &"EnemyMuzzleFlash")
	enemy.consume_weapon()


func _spawn_projectile(
	origin: Vector2, direction: Vector2, speed: float, damage: float, hostile: bool
) -> Projectile:
	var projectile := Projectile.new()
	projectile.position = origin
	projectile.setup(direction, speed, damage, hostile)
	_arena.projectiles_root.add_child(projectile)
	return projectile


## Moves every bullet by `delta` seconds and resolves its hits with a swept check.
## Hostile rounds stop on the first squad member; friendly bullets pierce enemies in path order.
func resolve_projectiles(delta: float) -> void:
	var grid := {}
	var padding := Projectile.RADIUS
	for enemy: Enemy in _arena.enemies_root.get_children():
		_grid_add(grid, enemy)
		padding = maxf(padding, enemy.radius + Projectile.RADIUS)
	var squad_targets := _arena.squad.damage_targets()
	for p in _arena.projectiles_root.get_children():
		var proj := p as Projectile
		if proj.is_queued_for_deletion():
			continue
		var expired := proj.tick(delta)
		if proj.hostile:
			_resolve_hostile(proj, squad_targets)
		else:
			_resolve_friendly(proj, grid, padding)
		if expired:
			proj.queue_free()


func _resolve_hostile(proj: Projectile, squad_targets: Array[Node2D]) -> void:
	var first_target: Node2D = null
	var first_fraction := INF
	for member in squad_targets:
		var fraction := proj.hit_fraction(member.position, Projectile.RADIUS + Player.RADIUS)
		if fraction < first_fraction:
			first_fraction = fraction
			first_target = member
	if first_target == null:
		return
	_arena.squad.damage(first_target, proj.damage)
	proj.position = _point_on_step(proj, first_fraction)
	_arena.effects.hit(proj.position, proj.rotation)
	proj.queue_free()


func _resolve_friendly(proj: Projectile, grid: Dictionary, padding: float) -> void:
	var hits: Array = []
	for en: Enemy in projectile_candidates(proj, grid, padding):
		if en.is_queued_for_deletion() or proj.hit_enemies.has(en.get_instance_id()):
			continue
		var fraction := proj.hit_fraction(en.position, Projectile.RADIUS + en.radius)
		if fraction != INF:
			hits.append([fraction, en])
	hits.sort_custom(func(a, b): return a[0] < b[0])
	for hit in hits:
		var en: Enemy = hit[1]
		proj.hit_enemies[en.get_instance_id()] = true
		var killed := en.take_damage(proj.damage)
		_arena.effects.hit(_point_on_step(proj, hit[0]), proj.rotation)
		_arena.effects.damage_number(proj.damage, en.position, en.radius)
		if killed:
			kill(en)
		elif proj.knockback > 0.0 and not proj.blast_hits.has(en.get_instance_id()):
			proj.blast_hits[en.get_instance_id()] = true
			var old_cell := _grid_cell(en.position)
			en.position += proj.knockback_direction * proj.knockback
			if _grid_cell(en.position) != old_cell:
				grid[old_cell].erase(en)
				_grid_add(grid, en)
		proj.remaining_hits -= 1
		if proj.remaining_hits <= 0:
			proj.queue_free()
			break


static func _point_on_step(proj: Projectile, fraction: float) -> Vector2:
	return proj.previous_position.lerp(proj.position, fraction)


static func _grid_cell(position: Vector2) -> Vector2i:
	return Vector2i((position / PROJECTILE_CELL_SIZE).floor())


static func _grid_add(grid: Dictionary, enemy: Enemy) -> void:
	var cell := _grid_cell(enemy.position)
	if not grid.has(cell):
		grid[cell] = []
	grid[cell].append(enemy)


## Enemies in the grid cells that `projectile` swept this tick, with `padding` px.
func projectile_candidates(projectile: Projectile, grid: Dictionary, padding: float) -> Array:
	var sweep := Rect2(projectile.previous_position, Vector2.ZERO).expand(projectile.position).grow(padding)
	var first := _grid_cell(sweep.position)
	var last := _grid_cell(sweep.end)
	var candidates := []
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			candidates.append_array(grid.get(Vector2i(x, y), []))
	return candidates


## Counts the kill, rolls the drop and starts the death of `en`.
func kill(en: Enemy) -> void:
	_arena.player.kills_tick += 1
	var drop := _arena.spawner.roll_drop(_arena.rng, en.tier, _arena.player.luck)
	enemy_death(en, drop["value"], drop["grade"])
	en.queue_free()


## Seconds from a kill with death index `index` until the corpse is gone.
static func death_duration(index: int) -> float:
	return float(DEATH_MOTION_VARIANTS[index]["duration"]) + DEATH_HOLD_DURATION + PULVERIZE_DURATION


## Plays the death of `en` and drops a canister worth `xp_value` XP before the time
## multiplier (0 = no canister). A `grade` of -1 derives the color from the value.
func enemy_death(en: Enemy, xp_value: float, grade := -1) -> void:
	var index := death_index
	death_index = (death_index + 1) % DEATH_MOTION_VARIANTS.size()
	var drift: Vector2 = DEATH_MOTION_VARIANTS[index]["drift"]
	var drop_position := en.position + drift * (en.radius / DRIFT_REFERENCE_RADIUS)
	_arena.effects.enemy_death(en, index, drop_position)
	if xp_value > 0.0:
		var orb := XPOrb.new()
		orb.position = drop_position
		if grade < 0:
			grade = maxi(0, XPOrb.VALUES.find(int(xp_value)))
		orb.setup(xp_value * Spawner.xp_multiplier(_arena.run_time), death_duration(index) + DEATH_XP_REVEAL_GAP, grade)
		_arena.orbs_root.add_child(orb)


## Applies contact damage per second from enemies that touch the squad circle or a
## member. Each enemy damages the shared HP once per tick.
func resolve_contact(delta: float) -> void:
	var targets := _arena.squad.damage_targets()
	var circle := _arena.squad.collision_circle()
	var center := Vector2(circle.x, circle.y)
	for e in _arena.enemies_root.get_children():
		var en := e as Enemy
		if en.is_queued_for_deletion():
			continue
		if center.distance_to(en.position) <= circle.z + en.radius + CONTACT_TOLERANCE:
			var nearest: Node2D = _arena.player
			for member in targets:
				if member.position.distance_squared_to(en.position) < nearest.position.distance_squared_to(en.position):
					nearest = member
			_arena.squad.damage(nearest, en.damage * delta)
			continue
		var contact_dist_sq := (Player.RADIUS + en.radius + CONTACT_TOLERANCE) ** 2.0
		for member in targets:
			if member.position.distance_squared_to(en.position) <= contact_dist_sq:
				_arena.squad.damage(member, en.damage * delta)
				break
