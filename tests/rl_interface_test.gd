extends SceneTree
## The RL interface: observations, the stop action, the rescue reward, automatic
## upgrades, director levers and baseline defaults, extraction, in-engine policies
## and the throughput of eight training arenas.

const DT := 1.0 / 60.0

var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var arena := _make_arena(1)
	var agent := arena.agent
	agent.heuristic = "model"
	_check(agent.get_obs()["obs"].size() == 56, "player observation has 56 floats")
	_check(DirectorAgent.observe(arena).size() == 7 + Spawner.LEVERS.size(), "director observation has 13 floats")

	agent.set_action({"move": [0.1, -0.1]})
	_check(agent.move_action == Vector2.ZERO, "small actions mean stop")
	agent.set_action({"move": [2.0, 0.0]})
	_check(agent.move_action == Vector2.RIGHT, "large actions are clipped to unit length")
	agent.set_action({"move": [1.0, 0.0, 0.3]})
	_check(agent.move_action == Vector2.ZERO, "the stop action overrides movement")
	var mode := arena.mode
	arena.mode = Arena.Mode.PLAYER_TRAINING
	var starts := 0
	for i in 20:
		arena.reset_episode()
		starts += int(arena.player.position != Vector2.ZERO)
	_check(starts > 3 and starts < 17, "training episodes sometimes start toward an SOS spot")
	arena.mode = Arena.Mode.DIRECTOR
	starts = 0
	for i in 20:
		arena.reset_episode()
		starts += int(arena.player.position != Vector2.ZERO)
	_check(starts == 0, "director episodes always use the normal start")
	arena.mode = mode
	arena.player.reset_state(Vector2.ZERO)

	agent.get_reward()
	arena.player.position = Squad.SOS_POSITIONS[0] * 0.5
	_check(agent.get_reward() > 0.4, "moving toward an SOS specialist is rewarded")
	arena.player.position = Squad.SOS_POSITIONS[0]
	agent.set_action({"move": [0.0, 0.0]})
	for i in 40:
		arena._simulate(DT)
	_check(arena.squad.size() == 2, "a stopped agent rescues an SOS specialist")
	_check(agent.get_reward() > 4.5, "the rescue is rewarded")
	_check(agent.get_reward() < 0.5, "the rescue is rewarded once")

	var level := arena.player.level
	arena.player.gain_xp(200.0)
	arena.pending_upgrades = arena.player.level - level
	arena._simulate(DT)
	_check(arena.player.level > level + 3 and arena.pending_upgrades == 0 and arena.upgrade_choices.is_empty(), "agents take every level-up choice at once")
	_check(arena.process_mode == Node.PROCESS_MODE_INHERIT, "automatic choices never pause the arena")
	var ranks := 0
	for member: Node2D in [arena.player] + arena.squad.specialists:
		for rank in member.upgrade_ranks.values():
			ranks += rank
	_check(ranks == arena.player.level - level, "each level applies one upgrade rank")

	var spawner := arena.spawner
	spawner.reset()
	_check(spawner.spawn_mult == 1.0 and spawner.enemy_hp_mult == 1.0 and spawner.enemy_speed_mult == 1.0 and spawner.xp_drop_size == 1.0 and spawner.xp_drop_variance == 0.0 and spawner.jackpot_prob == 0.0, "default levers leave the authored game unchanged")
	var rng := RandomNumberGenerator.new()
	_check(spawner.roll_xp_drop(rng, 3) == 3.0, "default levers keep canister values")
	DirectorAgent.apply(spawner, [1.0, -1.0, -1.0, 1.0, -1.0, -1.0])
	_check(spawner.spawn_mult == 3.0 and spawner.enemy_hp_mult == 0.5 and spawner.xp_drop_size == 2.0, "director actions map onto lever ranges")
	spawner.spawn_rate = 1.0
	_check(spawner.tick(1.0) == 3, "spawn lever multiplies the authored rate")
	spawner.jackpot_prob = 1.0
	var enemy := Enemy.new()
	arena.enemies_root.add_child(enemy)
	enemy.setup(arena.player, 1.0, 1.0, Enemy.Kind.SCRAPPER, 2)
	var orbs := arena.orbs_root.get_child_count()
	while arena.orbs_root.get_child_count() == orbs:
		arena.combat.kill(enemy)
	var orb := arena.orbs_root.get_child(-1) as XPOrb
	_check(orb.grade == 2 and orb.value >= 2.0 * Spawner.JACKPOT_MULT * Spawner.xp_multiplier(arena.run_time), "jackpots scale drops and show gold")
	_check(arena.proxy_snapshot().has("spawn_mult") and arena.proxy_snapshot()["squad"] == 2.0, "proxy log records levers and squad")

	arena.run_time = Arena.RUN_DURATION - DT * 0.5
	agent.done = false
	arena._simulate(DT)
	_check(arena.won and not arena.alive and agent.done, "surviving five minutes ends the episode as extraction")
	arena.free()

	var policy := MLPPolicy.from_layers([{"w": [[2.0, 0.0], [0.0, -0.1], [1.0, 1.0]], "b": [0.0, 0.0, 0.0], "act": "linear"}])
	_check(policy.forward([1.0, 1.0]) == [1.0, -0.1, 1.0], "in-engine policy clips every action")
	for objective in ["safe_pressure", "near_miss"]:
		var path := "res://data/models/director_%s_policy.json" % objective
		if FileAccess.file_exists(path):
			var director := MLPPolicy.load_json(path)
			var probe := _make_arena(2)
			_check(director.forward(DirectorAgent.observe(probe)).size() == Spawner.LEVERS.size(), "%s director runs in-engine" % objective)
			probe.free()

	var trainer := (load("res://scenes/train_player.tscn") as PackedScene).instantiate()
	var modes := trainer.get_children().filter(func(n): return n is Arena).map(func(a): return a.mode)
	_check(modes.size() == 8 and modes.all(func(m): return m == Arena.Mode.PLAYER_TRAINING), "player training arenas use PLAYER_TRAINING mode")
	trainer.free()
	var director_scene := (load("res://scenes/director_arena.tscn") as PackedScene).instantiate() as Arena
	_check(director_scene.mode == Arena.Mode.DIRECTOR, "director arenas use DIRECTOR mode")
	director_scene.free()
	var plain := (load("res://scenes/arena.tscn") as PackedScene).instantiate() as Arena
	_check(plain.mode == Arena.Mode.HUMAN, "plain arenas default to HUMAN mode")
	plain.free()

	_benchmark()
	if failed:
		quit(1)
	else:
		print("rl_interface_test: PASS: obs, deadzone, rescue reward, auto upgrades, levers, baseline, extraction, policy")
		quit(0)


func _make_arena(seed_value: int) -> Arena:
	var arena := (load("res://scenes/arena.tscn") as PackedScene).instantiate() as Arena
	arena.arena_seed = seed_value
	root.add_child(arena)
	arena.set_physics_process(false)
	arena.reset_episode()
	return arena


func _benchmark() -> void:
	var arenas: Array[Arena] = []
	for i in 8:
		var arena := _make_arena(10 + i)
		arena.agent.heuristic = "model"
		arenas.append(arena)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var start := Time.get_ticks_usec()
	var frames := 3600
	var resets := 0
	for frame in frames:
		for arena in arenas:
			if frame % 8 == 0:
				arena.agent.set_action({"move": [rng.randf_range(-1, 1), rng.randf_range(-1, 1)]})
			if not arena.alive:
				resets += 1
				arena.reset_episode()
			arena._simulate(DT)
	var ms := (Time.get_ticks_usec() - start) / 1000.0 / frames
	var enemies := 0
	for arena in arenas:
		enemies += arena.enemies_root.get_child_count()
	print("rl_interface_test: 8 arenas %.2f ms/frame (%.0f frames/s), %d enemies at 60 s, %d deaths" % [ms, 1000.0 / ms, enemies, resets])


func _check(condition: bool, label: String) -> void:
	if not condition:
		failed = true
		push_error("rl_interface_test: FAIL: " + label)
