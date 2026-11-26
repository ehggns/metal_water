class_name PlayerAgent
extends AIController2D
## The player agent: the leader's observation, action and reward. The leader moves
## by the keyboard, by the frozen policy (`policy_path`), or by Python in training.

const OBS_RANGE := 600.0
const N_ENEMY_OBS := 8
const N_BULLET_OBS := 4
const BULLET_SPEED_NORM := 300.0
const LEVEL_NORM := 20.0

## A move shorter than this means stop (a rescue needs the leader to stand still).
const STOP_DEADZONE := 0.25

## The frozen policy decides every 8 frames, as Sync did in training.
const FROZEN_ACTION_REPEAT := 8

const SURVIVE_PER_STEP := 0.01
const W_XP := 0.1
const W_KILL := 0.10
const W_DMG := 0.02
const DEATH_PENALTY := 1.0
const W_RESCUE := 5.0
const EXTRACTION_BONUS := 5.0
const W_SOS_PULL := 1.0
const SOS_PULL_NORM := 520.0
const W_ORB_PULL := 0.05
const ORB_PULL_NORM := 100.0

var move_action := Vector2.ZERO
var frozen_policy: MLPPolicy = null

## An exported policy for the frozen player; empty means keyboard control.
@export_file("*.json") var policy_path: String = ""

var _arena: Arena
var _rewarded_squad := 1
var _paid_extraction := false
var _pull_ids: Array[int] = [0, 0]
var _pull_dists: Array[float] = [0.0, 0.0]


## Connects to `player` and loads the frozen policy when `policy_path` is set.
func init(player: Node2D) -> void:
	super(player)
	_arena = player.get_parent() as Arena
	if not policy_path.is_empty():
		frozen_policy = MLPPolicy.load_json(policy_path)


func _physics_process(delta: float) -> void:
	super(delta)
	if heuristic == "human":
		if frozen_policy != null:
			if n_steps % FROZEN_ACTION_REPEAT == 0:
				move_action = _to_move(frozen_policy.forward(get_obs()["obs"]))
		else:
			move_action = Input.get_vector("move_left", "move_right", "move_up", "move_down")


## 56 numbers in [-1, 1]: HP, level, squad, time; the 8 nearest enemies and 4
## nearest hostile bullets (relative position, velocity); the nearest canister and
## nearest waiting SOS (relative position).
func get_obs() -> Dictionary:
	var p := _player as Player
	var obs: Array[float] = [
		p.hp / p.max_hp,
		clampf(float(p.level) / LEVEL_NORM, 0.0, 1.0),
		float(_arena.squad.size()) / 3.0,
		clampf(_arena.run_time / Arena.RUN_DURATION, 0.0, 1.0),
	]
	for e in _arena.nearest_enemies(p.position, N_ENEMY_OBS):
		_append_body(obs, e.position - p.position, e.velocity / Enemy.MAX_SPEED)
	_pad(obs, 4 + N_ENEMY_OBS * 4)
	for b in _arena.nearest_hostile_bullets(p.position, N_BULLET_OBS):
		_append_body(obs, b.position - p.position, b.velocity / BULLET_SPEED_NORM)
	_pad(obs, 4 + (N_ENEMY_OBS + N_BULLET_OBS) * 4)
	for target: Node2D in [_arena.nearest_orb(p.position), _arena.squad.nearest_waiting(p.position)]:
		if target != null:
			_append_body(obs, target.position - p.position, Vector2.ZERO, false)
		else:
			obs.append_array([0.0, 0.0])
	return {"obs": obs}


func _pull(slot: int, target: Node2D, norm: float) -> float:
	var id := 0
	var dist := 0.0
	if target != null:
		id = target.get_instance_id()
		dist = target.position.distance_to(_player.position)
	var gain := 0.0
	if id != 0 and id == _pull_ids[slot]:
		gain = (_pull_dists[slot] - dist) / norm
	_pull_ids[slot] = id
	_pull_dists[slot] = dist
	return gain


func _append_body(obs: Array[float], rel: Vector2, velocity: Vector2, with_velocity := true) -> void:
	rel /= OBS_RANGE
	obs.append_array([clampf(rel.x, -1.0, 1.0), clampf(rel.y, -1.0, 1.0)])
	if with_velocity:
		obs.append_array([clampf(velocity.x, -1.0, 1.0), clampf(velocity.y, -1.0, 1.0)])


func _pad(obs: Array[float], size: int) -> void:
	while obs.size() < size:
		obs.append(0.0)


## Survival, XP, kills, rescues and extraction minus damage and death, plus small
## pulls toward the nearest SOS and canister. Clears the leader's per-interval counters.
func get_reward() -> float:
	var p := _player as Player
	var r := SURVIVE_PER_STEP
	r += W_XP * p.xp_gained_tick
	r += W_KILL * float(p.kills_tick)
	r -= W_DMG * p.dmg_taken_tick
	r += W_SOS_PULL * _pull(0, _arena.squad.nearest_waiting(p.position), SOS_PULL_NORM)
	r += W_ORB_PULL * _pull(1, _arena.nearest_orb(p.position), ORB_PULL_NORM)
	var squad := _arena.squad.size()
	if squad > _rewarded_squad:
		r += W_RESCUE * (squad - _rewarded_squad)
	_rewarded_squad = squad
	if _arena.won and not _paid_extraction:
		r += EXTRACTION_BONUS
	_paid_extraction = _arena.won
	if p.is_dead():
		r -= DEATH_PENALTY
	p.clear_tick_events()
	return r


func get_action_space() -> Dictionary:
	return {
		"move": {"size": 3, "action_type": "continuous"},
	}


## Sets `move_action` from [x, y, stop]; stop > 0 or a short move means stand still.
func set_action(action) -> void:
	move_action = _to_move(action["move"])


func _to_move(action: Array) -> Vector2:
	if action.size() > 2 and action[2] > 0.0:
		return Vector2.ZERO
	var move := Vector2(action[0], action[1]).limit_length(1.0)
	return Vector2.ZERO if move.length() < STOP_DEADZONE else move
