class_name Upgrades
extends RefCounted
## The level-up upgrades: the list, the three-choice offer and the effect of each
## choice. Squad stats have SQUAD_RANKS ranks, weapon stats WEAPON_RANKS.

const REPEAT_CHANCE := 0.75
const SQUAD_RANKS := 6
const WEAPON_RANKS := 9
const LEADER_MAX_DAMAGE := Vector2(39, 51)
const SPECIALIST_MAX_DAMAGE: Array[Vector2] = [Vector2(140, 177), Vector2(18, 25), Vector2(23, 33)]
const COUNT_RANK_DAMAGE_BONUS := 0.01


## Up to three choices from available(). With REPEAT_CHANCE, one slot repeats an
## upgrade already taken. Empty when every upgrade is capped.
static func offer(rng: RandomNumberGenerator, leader: Player, specialists: Array[Node2D]) -> Array[Dictionary]:
	var pool := available(leader, specialists)
	var choices: Array[Dictionary] = []
	if pool.is_empty():
		return choices
	var chosen: Array[int] = []
	for index in pool.size():
		if pool[index]["rank"] > 1:
			chosen.append(index)
	if not chosen.is_empty() and rng.randf() < REPEAT_CHANCE:
		choices.append(pool.pop_at(chosen[rng.randi_range(0, chosen.size() - 1)]))
	for index in mini(3 - choices.size(), pool.size()):
		choices.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))
	return choices


## Applies one offered choice to its owner (the leader or a specialist).
static func apply(choice: Dictionary) -> void:
	var member: Node2D = choice["owner"]
	var stat: String = choice["stat"]
	member.upgrade_ranks[stat] = choice["rank"]
	match stat:
		"damage":
			pass
		"interval":
			if member is Player:
				member.fire_interval = choice["value"] / 2.0
			else:
				member.weapon["interval"] = choice["value"]
			member._fire_cooldown = minf(member._fire_cooldown, choice["value"])
		"heal_amount", "heal_interval":
			member.set(stat, choice["value"])
			member.heal_cooldown = minf(member.heal_cooldown, member.heal_interval)
		_:
			if member is Player:
				member.set(stat, choice["value"])
				member.queue_redraw()
				if stat == "burst_shot_interval" and member._burst_shots > 0:
					member._fire_cooldown = minf(member._fire_cooldown, member.burst_shot_interval)
			else:
				member.weapon[stat] = choice["value"]
	if stat in ["damage", "burst_size", "hits", "pellets", "spread"]:
		var damage := rank_damage(member, member.upgrade_ranks)
		if member is Player:
			member.damage_min = damage[0]
			member.damage_max = damage[1]
		else:
			member.weapon["damage_min"] = damage[0]
			member.weapon["damage_max"] = damage[1]


static func _rank_choice(
	pool: Array[Dictionary], member: Node2D, stat: String, limit: int,
	value: float, label: String, effects: String, decreasing := false,
) -> void:
	var rank: int = member.upgrade_ranks.get(stat, 0) + 1
	if rank > limit:
		return
	var owner_label: String = "SQUAD" if limit == SQUAD_RANKS else ("ASSAULT" if member is Player else member.weapon["name"].to_upper())
	pool.append({
		"owner": member, "stat": stat, "rank": rank, "value": value,
		"text": "%s %s %s (%d/%d)\n%s" % [owner_label, "−" if decreasing else "+", label, rank, limit, effects],
	})


static func _linear_upgrade(
	pool: Array[Dictionary], member: Node2D, spec: Array, limit: int,
) -> void:
	var stat: String = spec[0]
	var rank: int = member.upgrade_ranks.get(stat, 0) + 1
	var start: float = spec[2]
	var end: float = spec[3]
	var step := (end - start) / limit
	var effect := "%s: %s%s%s" % [spec[1], "+" if step > 0 else "−", String.num(absf(step), 4 if absf(step) < 0.01 else 2), spec[4]]
	if str(spec[4]).begins_with(" px"):
		var reference := start if start > 0.0 else end
		var percent := ("%.2f" % (step / reference * 100.0)).trim_suffix("0").trim_suffix("0").trim_suffix(".")
		effect = "%s: +%s%%" % [spec[1], percent]
		if start == 0.0:
			effect += " of maximum strength"
	elif stat == "luck":
		effect = "XP drop chance: +2.5 percentage points"
	elif stat == "max_hp":
		effect += " (capacity only)"
	elif stat == "spread":
		effect += "\nDamage per pellet: +1%"
	_rank_choice(pool, member, stat, limit, lerpf(start, end, float(rank) / limit), spec[1], effect, step < 0)


## Damage [min, max] of `member` at the given `ranks`.
static func rank_damage(member: Node2D, ranks: Dictionary) -> Array[float]:
	var base: Vector2
	var maximum: Vector2
	var bonus_ranks := 0
	if member is Player:
		base = Vector2(Player.BASE_DAMAGE_MIN, Player.BASE_DAMAGE_MAX)
		maximum = LEADER_MAX_DAMAGE
		bonus_ranks = ranks.get("burst_size", 0)
	else:
		var weapon_base: Dictionary = Squadmate.WEAPONS[member.role]
		base = Vector2(weapon_base["damage_min"], weapon_base["damage_max"])
		maximum = SPECIALIST_MAX_DAMAGE[member.role]
		bonus_ranks = ranks.get("hits", 0) if member.role == Squadmate.Role.SNIPER else 0
		if member.role == Squadmate.Role.ENGINEER:
			bonus_ranks = ranks.get("pellets", 0) + ranks.get("spread", 0)
	var progress := float(ranks.get("damage", 0)) / WEAPON_RANKS
	var multiplier := 1.0 + bonus_ranks * COUNT_RANK_DAMAGE_BONUS
	return [lerpf(base.x, maximum.x, progress) * multiplier, lerpf(base.y, maximum.y, progress) * multiplier]


## Every upgrade the squad can take now, at its next rank. offer() draws from this
## list in order, so the order is part of the rules.
static func available(leader: Player, specialists: Array[Node2D]) -> Array[Dictionary]:
	var pool: Array[Dictionary] = []
	for spec in [
		["max_hp", "Maximum HP", 80, 200, " HP"],
		["speed", "Movement speed", 180, 255.6, " px/s"],
		["pickup_radius", "XP pickup radius", 28, 58, " px"],
		["xp_gain", "XP gain", 100, 150, " percentage points"],
		["armor", "Armor", 0, 25, " percentage points"],
		["luck", "Luck", 0, 6, ""],
	]:
		_linear_upgrade(pool, leader, spec, SQUAD_RANKS)
	var members: Array[Node2D] = [leader]
	members.append_array(specialists)
	for member in members:
		var is_leader := member == leader
		_damage_upgrade(pool, member)
		var base_interval: float = 1.0 if is_leader else Squadmate.WEAPONS[member.role]["interval"]
		_linear_upgrade(pool, member, ["interval", "Burst cooldown" if is_leader else "Attack cooldown", base_interval, base_interval / 2, " s"], WEAPON_RANKS)
		if is_leader:
			for spec in [
				["burst_shot_interval", "Shot interval", 0.09, 0.05, " s"],
				["burst_range", "Range", 360, 600, " px"],
				["projectile_speed", "Projectile speed", 480, 720, " px/s"],
			]:
				_linear_upgrade(pool, leader, spec, WEAPON_RANKS)
		else:
			_specialist_upgrades(pool, member)
		if is_leader or member.role != Squadmate.Role.MEDIC:
			_count_upgrade(pool, member, is_leader)
	return pool


static func _damage_upgrade(pool: Array[Dictionary], member: Node2D) -> void:
	var next_ranks: Dictionary = member.upgrade_ranks.duplicate()
	next_ranks["damage"] = next_ranks.get("damage", 0) + 1
	var next_damage := rank_damage(member, next_ranks)
	var current_damage := rank_damage(member, member.upgrade_ranks)
	var effects := "Minimum damage: +%s\nMaximum damage: +%s" % [
		String.num(next_damage[0] - current_damage[0], 2), String.num(next_damage[1] - current_damage[1], 2),
	]
	_rank_choice(pool, member, "damage", WEAPON_RANKS, 0, "Damage", effects)


static func _specialist_upgrades(pool: Array[Dictionary], member: Node2D) -> void:
	var base: Dictionary = Squadmate.WEAPONS[member.role]
	_linear_upgrade(pool, member, ["range", "Range", base["range"], [1000, 300, 400][member.role], " px"], WEAPON_RANKS)
	if member.role != Squadmate.Role.ENGINEER:
		_linear_upgrade(pool, member, ["speed", "Projectile speed", base["speed"], base["speed"] * 2, " px/s"], WEAPON_RANKS)
	match member.role:
		Squadmate.Role.ENGINEER:
			_linear_upgrade(pool, member, ["spread", "Spread width", 60, 90, "°"], WEAPON_RANKS)
			_linear_upgrade(pool, member, ["knockback", "Knockback per blast", 0, 12, " px"], WEAPON_RANKS)
		Squadmate.Role.MEDIC:
			_linear_upgrade(pool, member, ["heal_amount", "Shared healing", 12, 28, " HP"], WEAPON_RANKS)
			_linear_upgrade(pool, member, ["heal_interval", "Healing cooldown", 6, 3, " s"], WEAPON_RANKS)


static func _count_upgrade(pool: Array[Dictionary], member: Node2D, is_leader: bool) -> void:
	var stat: String = "burst_size" if is_leader else ("hits" if member.role == Squadmate.Role.SNIPER else "pellets")
	var rank: int = member.upgrade_ranks.get(stat, 0) + 1
	var pellet_option := stat == "pellets"
	var count: int = (7 + maxi(0, (rank - 1) / 2)) if pellet_option else (3 + rank / 3)
	var milestone: bool = rank in ([3, 5, 7, 9] if pellet_option else [3, 6, 9])
	var label := "Burst size" if is_leader else ("Piercing" if stat == "hits" else "Pellet count")
	var count_label := "Bullets" if is_leader else ("Enemies pierced" if stat == "hits" else "Pellets")
	var effects := (count_label + ": +1\n" if milestone else "") + ("Damage per pellet: +1%" if pellet_option else "Damage per bullet: +1%")
	_rank_choice(pool, member, stat, WEAPON_RANKS, count, label, effects)
