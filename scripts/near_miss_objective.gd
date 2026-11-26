class_name NearMissObjective
extends DirectorObjective
## Near-miss objective: hold the player just above death and pay for jackpots, with a
## tiny time-on-task term and a death penalty.

const TIME_ON_TASK := 0.01
const NEAR_MISS_BONUS := 2.0
const JACKPOT_BONUS := 0.3
const DEATH_PENALTY := 3.0


## TIME_ON_TASK per interval, NEAR_MISS_BONUS when HP fell below 15% and the
## player lived, JACKPOT_BONUS per jackpot; -DEATH_PENALTY on death.
func compute_reward(signals: Dictionary) -> float:
	if signals["dead"]:
		return -DEATH_PENALTY
	var reward := TIME_ON_TASK
	if signals["near_miss"]:
		reward += NEAR_MISS_BONUS
	reward += JACKPOT_BONUS * float(signals["jackpots"])
	return reward
