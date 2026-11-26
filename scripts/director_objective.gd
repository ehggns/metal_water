class_name DirectorObjective
extends RefCounted
## The reward of a director. A subclass maps one interval's signals to a number;
## the director's code is the same for every objective.

## The reward for one interval. `signals`: hp_frac, min_hp_frac, dmg, kills, xp,
## jackpots, near_miss, enemies, dead.
func compute_reward(_signals: Dictionary) -> float:
	push_error("DirectorObjective.compute_reward must be overridden")
	return 0.0
