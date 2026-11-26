class_name DirectorAgent
extends AIController2D
## The difficulty director. Every 0.5 s it observes the run and sets the six
## Spawner levers. Its reward comes from the objective that `--objective` selects;
## "baseline" keeps the default levers (the authored game).

const NEAR_MISS_HP := 0.15

const DMG_NORM := 40.0
const KILL_NORM := 20.0
const LEVEL_NORM := 20.0

const OBJECTIVES := ["safe_pressure", "near_miss", "baseline"]

@export_enum("safe_pressure", "near_miss", "baseline") var objective_name := "safe_pressure"

var _objective: DirectorObjective
var _arena: Arena
var _spawner: Spawner


func _ready() -> void:
	super()
	objective_name = _resolve_objective(objective_name)
	_objective = NearMissObjective.new() if objective_name == "near_miss" else SafePressureObjective.new()


func _resolve_objective(default_name: String) -> String:
	for arg in OS.get_cmdline_args():
		if arg.begins_with("--objective="):
			var value := arg.get_slice("=", 1)
			if value not in OBJECTIVES:
				push_error("DirectorAgent: unknown --objective '%s' (want safe_pressure|near_miss|baseline)" % value)
				get_tree().quit(1)
			return value
	if DisplayServer.get_name() == "headless":
		push_error("DirectorAgent: --objective missing in headless run (want safe_pressure|near_miss|baseline)")
		get_tree().quit(1)
	else:
		push_warning("DirectorAgent: no --objective given; defaulting to '%s'" % default_name)
	return default_name


func _ensure_refs() -> void:
	if _arena == null:
		_arena = get_parent() as Arena
		_spawner = _arena.spawner
		_player = _arena.player


func get_obs() -> Dictionary:
	_ensure_refs()
	return {"obs": observe(_arena)}


## The 13-number observation: HP, damage, kills, enemies, time, squad and level,
## then the position of each lever in its range, all in [0, 1]. Static, so the
## human game uses the same observation.
static func observe(arena: Arena) -> Array[float]:
	var p := arena.player
	var obs: Array[float] = [
		p.hp / p.max_hp,
		clampf(p.dmg_taken_tick / DMG_NORM, 0.0, 1.0),
		clampf(float(p.kills_tick) / KILL_NORM, 0.0, 1.0),
		clampf(float(arena.enemies_root.get_child_count()) / Spawner.MAX_ACTIVE_ENEMIES, 0.0, 1.0),
		clampf(arena.run_time / Arena.RUN_DURATION, 0.0, 1.0),
		float(arena.squad.size()) / 3.0,
		clampf(float(p.level) / LEVEL_NORM, 0.0, 1.0),
	]
	for lever in Spawner.LEVERS:
		obs.append(_lever_obs(arena.spawner.get(lever["prop"]), lever["range"]))
	return obs


## The objective's reward for the last interval. Clears the per-interval counters.
func get_reward() -> float:
	_ensure_refs()
	var p := _player as Player
	var dead := p.is_dead()
	var signals := {
		"hp_frac": p.hp / p.max_hp,
		"dmg": p.dmg_taken_tick,
		"kills": p.kills_tick,
		"xp": p.xp_gained_tick,
		"jackpots": _spawner.jackpots_tick,
		"near_miss": (p.min_hp_tick / p.max_hp) < NEAR_MISS_HP and not dead,
		"min_hp_frac": p.min_hp_tick / p.max_hp,
		"enemies": float(_arena.enemies_root.get_child_count()),
		"dead": dead,
	}
	var r := _objective.compute_reward(signals)
	p.clear_tick_events()
	_spawner.jackpots_tick = 0
	return r


func get_info() -> Dictionary:
	_ensure_refs()
	return _arena.proxy_snapshot()


func get_action_space() -> Dictionary:
	return {
		"levers": {"size": Spawner.LEVERS.size(), "action_type": "continuous"},
	}


func set_action(action) -> void:
	_ensure_refs()
	if objective_name != "baseline":
		apply(_spawner, action["levers"])


## Maps each action value in [-1, 1] to its lever's range and sets it on `spawner`.
static func apply(spawner: Spawner, action: Array) -> void:
	for i in Spawner.LEVERS.size():
		var lever: Dictionary = Spawner.LEVERS[i]
		spawner.set(lever["prop"], _lever_value(action[i], lever["range"]))


static func _lever_value(action_component: float, range_: Vector2) -> float:
	return remap(clampf(action_component, -1.0, 1.0), -1.0, 1.0, range_.x, range_.y)


static func _lever_obs(value: float, range_: Vector2) -> float:
	return clampf(inverse_lerp(range_.x, range_.y, value), 0.0, 1.0)
