class_name SafePressureObjective
extends DirectorObjective
## Safe-pressure objective: hold the player's HP in a safe zone while the arena stays full
## of enemies.

const SAFE_LOW := 0.4
const SAFE_HIGH := 0.8
const DANGER_HP := 0.15
const TARGET_ENEMIES := 60.0
const DEATH_PENALTY := 5.0


## safe(HP) x pressure; -DEATH_PENALTY on death. safe is 1 for HP in
## [SAFE_LOW, SAFE_HIGH] and 0 at DANGER_HP and at full HP; pressure is the active
## enemies / TARGET_ENEMIES, at most 1.
func compute_reward(signals: Dictionary) -> float:
	if signals["dead"]:
		return -DEATH_PENALTY
	var hp: float = signals["hp_frac"]
	var safe := 1.0
	if hp < SAFE_LOW:
		safe = clampf(inverse_lerp(DANGER_HP, SAFE_LOW, hp), 0.0, 1.0)
	elif hp > SAFE_HIGH:
		safe = clampf(inverse_lerp(1.0, SAFE_HIGH, hp), 0.0, 1.0)
	var pressure := minf(signals["enemies"] / TARGET_ENEMIES, 1.0)
	return safe * pressure
