class_name Arena
extends Node2D
## One complete game instance: the run state, the entity containers, the seeded
## random source and the order of one physics tick (`_simulate`).
## The rules are in Spawner, Squad, Combat, Crowd and Upgrades; Effects and
## WorldView only draw. `mode` selects who drives the arena.

const RUN_DURATION := 300.0
## Share of player-training episodes that start between the start point and an SOS spot.
const CURRICULUM_P := 0.5
const ENEMY_DESPAWN_DISTANCE := 1600.0

## HUMAN: keyboard play; waits for a restart. PLAYER_TRAINING: Python drives the
## player agent. DIRECTOR: Python drives the director; the player runs its frozen policy.
enum Mode { HUMAN, PLAYER_TRAINING, DIRECTOR }

## Step limit of an episode (training); large for human play.
@export var episode_steps := 100000
@export var mode := Mode.HUMAN
@export var arena_seed := 1

@onready var player: Player = $Player
@onready var spawner: Spawner = $Spawner
@onready var enemies_root: Node2D = $Enemies
@onready var projectiles_root: Node2D = $Projectiles
@onready var orbs_root: Node2D = $Orbs
@onready var effects_root: Node2D = $Effects
@onready var squad_root: Node2D = $Squad
@onready var agent: PlayerAgent = $Player/Controller

var director: AIController2D = null
var episode_agent: AIController2D

var auto_reset := false
var run_time := 0.0
var alive := true
var pending_upgrades := 0
var upgrade_choices: Array[Dictionary] = []
var won := false
var _ep_steps := 0
var _draw_chunk := Vector2i.ZERO
var squad: Squad
var combat: Combat
var effects: Effects

## The only random source of the run. Every rule draws from it in tick order,
## so one seed gives one run.
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	rng.seed = hash([_cmdline_env_seed(), arena_seed])
	queue_redraw()
	director = get_node_or_null("Director")

	auto_reset = mode != Mode.HUMAN
	if mode == Mode.PLAYER_TRAINING:
		agent.control_mode = AIController2D.ControlModes.TRAINING

	if mode == Mode.DIRECTOR and director != null:
		episode_agent = director
		agent.control_mode = AIController2D.ControlModes.HUMAN
		agent.reset_after = episode_steps * 100
	else:
		episode_agent = agent

	episode_agent.reset_after = episode_steps * 1000
	squad = Squad.new(self)
	combat = Combat.new(self)
	effects = Effects.new(self)
	reset_episode()


## Starts a new run: clears all entities and resets the leader, the spawner and
## the squad. In player training, the run may start near an SOS spot (curriculum).
func reset_episode() -> void:
	for container in [enemies_root, projectiles_root, orbs_root, effects_root, squad_root]:
		for child in container.get_children():
			child.queue_free()
	pending_upgrades = 0
	upgrade_choices.clear()
	process_mode = Node.PROCESS_MODE_INHERIT
	player.reset_state(Vector2.ZERO)
	spawner.reset()
	run_time = 0.0
	_ep_steps = 0
	alive = true
	won = false
	_draw_chunk = Vector2i.ZERO
	combat.death_index = 0
	squad.reset()
	if mode == Mode.PLAYER_TRAINING and rng.randf() < CURRICULUM_P:
		var sos: Vector2 = Squad.SOS_POSITIONS[rng.randi_range(0, Squad.SOS_POSITIONS.size() - 1)]
		player.reset_state(sos * rng.randf())
	queue_redraw()


## Ends the run as an extraction (victory).
func finish_victory() -> void:
	alive = false
	won = true


func _cmdline_env_seed() -> int:
	for arg in OS.get_cmdline_args():
		if arg.begins_with("--env_seed="):
			return arg.get_slice("=", 1).to_int()
	return 0


func _physics_process(delta: float) -> void:
	if episode_agent.needs_reset:
		if episode_agent.heuristic == "model" and episode_agent.done:
			return
		reset_episode()
		episode_agent.reset()
		return
	if not alive:
		return
	_simulate(delta)


func _simulate(delta: float) -> void:
	if not upgrade_choices.is_empty():
		return
	run_time += delta
	_ep_steps += 1
	player.tick_movement(delta)
	squad.update(delta)
	spawner.update_rate(delta, run_time, squad.size())

	for enemy in enemies_root.get_children():
		if enemy.position.distance_squared_to(player.position) > ENEMY_DESPAWN_DISTANCE ** 2:
			enemies_root.remove_child(enemy)
			enemy.queue_free()
	for _i in spawner.tick(delta, enemies_root.get_child_count()):
		enemies_root.add_child(spawner.create_enemy(rng, player, run_time))

	var enemies := enemies_root.get_children()
	for e in enemies:
		var enemy := e as Enemy
		if not enemy.is_queued_for_deletion():
			enemy.tick(delta)
	Crowd.separate(enemies, squad.collision_circle())
	for e in enemies:
		var enemy := e as Enemy
		if not enemy.is_queued_for_deletion() and enemy.weapon_ready():
			combat.fire_enemy(enemy)

	if player.weapon_ready():
		combat.fire_player(player.aim_direction)
		player.consume_weapon()

	for squadmate in squad.specialists:
		combat.fire_squadmate(squadmate)
		squad.heal(squadmate)

	combat.resolve_projectiles(delta)
	combat.resolve_contact(delta)
	_resolve_orbs(delta)

	if not player.is_dead() and run_time >= RUN_DURATION:
		won = true
	if player.is_dead() or won or _ep_steps >= episode_steps:
		alive = false
		episode_agent.done = true
		if auto_reset:
			episode_agent.needs_reset = true
	elif pending_upgrades > 0:
		_offer_upgrades()
		while _agent_picks_upgrades() and not upgrade_choices.is_empty():
			choose_upgrade(rng.randi_range(0, upgrade_choices.size() - 1))


func _agent_picks_upgrades() -> bool:
	return agent.heuristic == "model" or agent.frozen_policy != null


func _resolve_orbs(delta: float) -> void:
	var pickup_dist_sq := player.pickup_radius ** 2.0
	for o in orbs_root.get_children():
		var orb := o as XPOrb
		if orb.is_queued_for_deletion():
			continue
		if not orb.tick(delta, player.position):
			continue
		if player.position.distance_squared_to(orb.position) <= pickup_dist_sq:
			var previous_level := player.level
			player.gain_xp(orb.value * player.xp_gain / 100.0)
			pending_upgrades += player.level - previous_level
			orb.queue_free()


func _offer_upgrades() -> void:
	upgrade_choices = Upgrades.offer(rng, player, squad.following())
	if upgrade_choices.is_empty():
		pending_upgrades = 0
		process_mode = Node.PROCESS_MODE_INHERIT
		return
	process_mode = Node.PROCESS_MODE_DISABLED


## Applies offered choice `index`, then offers the next pending level or resumes
## the run. An invalid index does nothing.
func choose_upgrade(index: int) -> void:
	if not alive or pending_upgrades <= 0 or index < 0 or index >= upgrade_choices.size():
		return
	Upgrades.apply(upgrade_choices[index])
	pending_upgrades -= 1
	upgrade_choices.clear()
	if pending_upgrades > 0:
		_offer_upgrades()
	else:
		process_mode = Node.PROCESS_MODE_INHERIT


## The nearest live enemy, or null.
func nearest_enemy(from: Vector2) -> Enemy:
	return _nearest_child(enemies_root, from) as Enemy


## Up to `k` live enemies, nearest first.
func nearest_enemies(from: Vector2, k: int) -> Array:
	return _nearest_k(enemies_root.get_children().filter(
		func(e): return not e.is_queued_for_deletion()
	), from, k)


## Up to `k` live hostile bullets, nearest first.
func nearest_hostile_bullets(from: Vector2, k: int) -> Array:
	return _nearest_k(projectiles_root.get_children().filter(
		func(b): return b.hostile and not b.is_queued_for_deletion()
	), from, k)


static func _nearest_k(nodes: Array, from: Vector2, k: int) -> Array:
	nodes.sort_custom(
		func(a, b): return from.distance_squared_to(a.position) < from.distance_squared_to(b.position)
	)
	return nodes.slice(0, k)


## The nearest visible XP canister, or null.
func nearest_orb(from: Vector2) -> XPOrb:
	return _nearest_child(orbs_root, from) as XPOrb


func _nearest_child(root: Node, from: Vector2) -> Node2D:
	var best: Node2D = null
	var best_d := INF
	for c in root.get_children():
		if c.is_queued_for_deletion() or (c is CanvasItem and not (c as CanvasItem).visible):
			continue
		var d := from.distance_squared_to((c as Node2D).position)
		if d < best_d:
			best_d = d
			best = c
	return best


## One row of proxies: the metrics.csv schema of evaluation and human play.
## Reads the per-interval counters; does not clear them.
func proxy_snapshot() -> Dictionary:
	var snapshot := {
		"time": run_time,
		"hp_frac": player.hp / player.max_hp,
		"min_hp_frac": player.min_hp_tick / player.max_hp,
		"dmg": player.dmg_taken_tick,
		"kills": float(player.kills_tick),
		"xp": player.xp_gained_tick,
		"level": float(player.level),
		"jackpots": float(spawner.jackpots_tick),
		"dead": 1.0 if player.is_dead() else 0.0,
		"won": 1.0 if won else 0.0,
		"squad": float(squad.size()),
		"enemies": float(enemies_root.get_child_count()),
		"spawn_rate": spawner.spawn_rate * spawner.spawn_mult,
	}
	for lever in Spawner.LEVERS:
		snapshot[lever["info"]] = spawner.get(lever["prop"])
	return snapshot


func _draw() -> void:
	WorldView.draw(self, _draw_chunk, arena_seed)


func _process(_delta: float) -> void:
	var chunk := WorldView.chunk_of(player.position)
	if chunk != _draw_chunk:
		_draw_chunk = chunk
		queue_redraw()
