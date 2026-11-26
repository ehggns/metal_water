class_name Spawner
extends Node2D
## What spawns, when, and what it drops: the authored spawn curve, enemy roles and
## tiers over the run, XP drops, and the six director levers. It creates enemies;
## Arena adds them to the tree.

const SPAWN_MIN_DIST := 320.0
const SPAWN_MAX_DIST := 460.0
const MAX_ACTIVE_ENEMIES := 256
const BASE_RATE_START := 0.8
const BASE_RATE_CAP := 1.8
const SQUAD_SPAWN_BONUS := 1.0
const SQUAD_SPAWN_RAMP_DURATION := 6.0
const DROP_CHANCE: Array[float] = [0.65, 0.75, 0.85]

const SPAWN_MULT_RANGE := Vector2(0.25, 3.0)
const HP_MULT_RANGE := Vector2(0.5, 2.5)
const SPEED_MULT_RANGE := Vector2(0.6, 1.5)
const XP_SIZE_RANGE := Vector2(0.5, 2.0)
const XP_VAR_RANGE := Vector2(0.0, 1.0)
const JACKPOT_PROB_RANGE := Vector2(0.0, 0.35)
const JACKPOT_MULT := 5.0

## The director's levers, in action order. The action mapping, the observation,
## the logged columns and the reset all read this table.
const LEVERS: Array[Dictionary] = [
	{"prop": &"spawn_mult", "range": SPAWN_MULT_RANGE, "default": 1.0, "info": "spawn_mult"},
	{"prop": &"enemy_hp_mult", "range": HP_MULT_RANGE, "default": 1.0, "info": "hp_mult"},
	{"prop": &"enemy_speed_mult", "range": SPEED_MULT_RANGE, "default": 1.0, "info": "speed_mult"},
	{"prop": &"xp_drop_size", "range": XP_SIZE_RANGE, "default": 1.0, "info": "xp_size"},
	{"prop": &"xp_drop_variance", "range": XP_VAR_RANGE, "default": 0.0, "info": "xp_var"},
	{"prop": &"jackpot_prob", "range": JACKPOT_PROB_RANGE, "default": 0.0, "info": "jackpot_prob"},
]

var spawn_rate := 2.0

var spawn_mult := 1.0
var enemy_hp_mult := 1.0
var enemy_speed_mult := 1.0
var xp_drop_size := 1.0
var xp_drop_variance := 0.0
var jackpot_prob := 0.0

## Jackpot drops in the current interval; the director's reward clears it.
var jackpots_tick := 0

var _accum := 0.0
var _squad_multiplier := 1.0


## Restores the authored game: default levers, no pending spawns, solo pressure.
func reset() -> void:
	for lever in LEVERS:
		set(lever["prop"], lever["default"])
	jackpots_tick = 0
	_accum = 0.0
	_squad_multiplier = 1.0


## Sets `spawn_rate` from the authored curve and the squad bonus, which ramps in.
func update_rate(delta: float, run_time: float, squad_size: int) -> void:
	var base_rate := minf(BASE_RATE_CAP, BASE_RATE_START + run_time / Arena.RUN_DURATION)
	var target_multiplier := 1.0 + SQUAD_SPAWN_BONUS * (squad_size - 1)
	_squad_multiplier = move_toward(
		_squad_multiplier,
		target_multiplier,
		SQUAD_SPAWN_BONUS * delta / SQUAD_SPAWN_RAMP_DURATION,
	)
	spawn_rate = base_rate * _squad_multiplier


## Enemies to spawn this tick. Spawns over MAX_ACTIVE_ENEMIES are dropped, not saved.
func tick(delta: float, active_enemies := 0) -> int:
	_accum += spawn_rate * spawn_mult * delta
	var n := int(_accum)
	_accum -= float(n)
	return mini(n, maxi(0, MAX_ACTIVE_ENEMIES - active_enemies))


## A new enemy SPAWN_MIN_DIST to SPAWN_MAX_DIST px from `target`, with the role and
## tier for `run_time` and the current levers. The caller adds it to the tree.
func create_enemy(rng: RandomNumberGenerator, target: Player, run_time: float) -> Enemy:
	var enemy := Enemy.new()
	var angle := rng.randf() * TAU
	var distance := rng.randf_range(SPAWN_MIN_DIST, SPAWN_MAX_DIST)
	enemy.position = target.position + Vector2.from_angle(angle) * distance
	var kind := pick_kind(rng, run_time)
	enemy.setup(target, enemy_hp_mult, enemy_speed_mult, kind, pick_tier(rng, kind, run_time))
	enemy.damage = enemy.roll_damage(rng)
	return enemy


## The authored role: Scrappers, then Rifles (0:30), Shields (1:15) and Brutes (2:30).
func pick_kind(rng: RandomNumberGenerator, run_time: float) -> int:
	if run_time < 30.0:
		return Enemy.Kind.SCRAPPER
	var roll := rng.randf()
	if run_time < 75.0:
		return Enemy.Kind.RIFLE if roll < 0.30 else Enemy.Kind.SCRAPPER
	if run_time < 150.0:
		if roll < 0.20:
			return Enemy.Kind.SHIELD
		return Enemy.Kind.RIFLE if roll < 0.45 else Enemy.Kind.SCRAPPER
	if roll < 0.10:
		return Enemy.Kind.BRUTE
	if roll < 0.30:
		return Enemy.Kind.SHIELD
	return Enemy.Kind.RIFLE if roll < 0.55 else Enemy.Kind.SCRAPPER


## The authored tier: 1 (violet) from 1:00, 2 (crimson) from 3:00. Rifles stay 0.
func pick_tier(rng: RandomNumberGenerator, kind: int, run_time: float) -> int:
	if kind == Enemy.Kind.RIFLE or run_time < 60.0:
		return 0
	var roll := rng.randf()
	if run_time < 180.0:
		return 1 if roll < 0.25 else 0
	if roll < 0.15:
		return 2
	return 1 if roll < 0.45 else 0


## XP multiplier of a drop at `run_time`: 2x at the start, 8x at RUN_DURATION.
static func xp_multiplier(run_time: float) -> float:
	return pow(2.0, 1.0 + clampf(run_time / Arena.RUN_DURATION, 0.0, 1.0) * 2.0)


## Base canister value of a kill (1, 3 or 6), or 0 for no drop.
func roll_drop_base(rng: RandomNumberGenerator, tier: int, luck: int) -> int:
	if rng.randf() >= minf(1.0, DROP_CHANCE[tier] + luck * 0.025):
		return 0
	var roll := rng.randf()
	if tier == 2:
		if roll < 0.2:
			return XPOrb.VALUES[2]
		return XPOrb.VALUES[1] if roll < 0.6 else XPOrb.VALUES[0]
	if tier == 1 and roll < 0.3:
		return XPOrb.VALUES[1]
	return XPOrb.VALUES[0]


## The drop of a kill after the levers: {"value", "grade"}. A jackpot is gold.
func roll_drop(rng: RandomNumberGenerator, tier: int, luck: int) -> Dictionary:
	var base := roll_drop_base(rng, tier, luck)
	var drop := {"value": 0.0, "grade": maxi(0, XPOrb.VALUES.find(base))}
	if base > 0:
		var jackpots := jackpots_tick
		drop["value"] = roll_xp_drop(rng, base)
		if jackpots_tick > jackpots:
			drop["grade"] = 2
	return drop


## A drop value after the levers: a jackpot (x JACKPOT_MULT) or `base` x size with variance.
func roll_xp_drop(rng: RandomNumberGenerator, base := 1.0) -> float:
	if jackpot_prob > 0.0 and rng.randf() < jackpot_prob:
		jackpots_tick += 1
		return base * xp_drop_size * JACKPOT_MULT
	var jitter := 1.0 + rng.randf_range(-xp_drop_variance, xp_drop_variance)
	return maxf(0.1, base * xp_drop_size * jitter)
