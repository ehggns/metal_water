extends SceneTree
## The safe-pressure reward pays only for a safe HP zone under pressure.

var failed := false


func _initialize() -> void:
	var objective := SafePressureObjective.new()
	for hp in [0.4, 0.6, 0.8]:
		_check(is_equal_approx(objective.compute_reward(_signals(hp, 60.0)), 1.0), "safe_pressure: safe zone and pressure pay 1")
	_check(objective.compute_reward(_signals(0.6, 15.0)) <= 0.25 + 1e-6, "safe_pressure: a quiet game pays little")
	_check(is_equal_approx(objective.compute_reward(_signals(1.0, 200.0)), 0.0), "safe_pressure: full HP pays 0")
	_check(is_equal_approx(objective.compute_reward(_signals(0.15, 200.0)), 0.0), "safe_pressure: danger HP pays 0")
	_check(objective.compute_reward(_signals(0.6, 60.0, true)) == -5.0, "safe_pressure: death costs 5")

	quit(1 if failed else 0)


func _signals(hp: float, enemies: float, dead := false, near_miss := false) -> Dictionary:
	return {
		"hp_frac": hp, "min_hp_frac": hp, "dmg": 1.0, "kills": 0, "xp": 0.0,
		"jackpots": 0, "near_miss": near_miss, "enemies": enemies, "dead": dead,
	}


func _check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error("safe_pressure_objective_test: " + message)
