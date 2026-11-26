class_name XPOrb
extends Node2D
## An XP canister (blue, silver or gold). It appears after the death animation,
## then moves to the leader when close.

const PALETTE := preload("res://scripts/tier_palette.gd")
const VALUES := [1, 3, 6]
const PALETTE_COLORS := ["abf6f6", "01f0f8", "00d1ed", "37d0e0", "0e4e5b", "0e3f48", "10738e", "33cad7"]

const RADIUS := 5.0
const MAGNET_RADIUS := 70.0
const MAGNET_SPEED := 260.0
const SPAWN_POP_DURATION := 0.08
const SPAWN_POP_SCALE := 0.55
const TEXTURE := preload("res://assets/effects/xp_pickup.png")

var grade := 0
var value := 1.0
var _spawn_delay := 0.0


## Sets the value, the delay in seconds before it appears, and the color grade (0-2).
func setup(xp_value: float, spawn_delay: float = 0.0, canister_grade := 0) -> void:
	value = xp_value
	grade = clampi(canister_grade, 0, 2)
	material = grade_material(grade)
	_spawn_delay = maxf(0.0, spawn_delay)
	visible = _spawn_delay <= 0.0


## Counts down the delay, then moves toward `player_pos` inside MAGNET_RADIUS.
## Returns false while it is hidden.
func tick(delta: float, player_pos: Vector2) -> bool:
	if _spawn_delay > 0.0:
		_spawn_delay = maxf(0.0, _spawn_delay - delta)
		visible = _spawn_delay <= 0.0
		if not visible:
			return false
		scale = Vector2.ONE * SPAWN_POP_SCALE
		create_tween().tween_property(self, ^"scale", Vector2.ONE, SPAWN_POP_DURATION)
	var to_player := player_pos - position
	if to_player.length() < MAGNET_RADIUS:
		position += to_player.normalized() * MAGNET_SPEED * delta
	return true


func _draw() -> void:
	draw_texture(TEXTURE, -TEXTURE.get_size() * 0.5)


static var _grade_materials := {}


## The shared recolor material of `canister_grade`, or null for blue.
static func grade_material(canister_grade: int) -> ShaderMaterial:
	if canister_grade == 0:
		return null
	if not _grade_materials.has(canister_grade):
		_grade_materials[canister_grade] = PALETTE.create(
			PALETTE_COLORS, 0.58 if canister_grade == 1 else 0.12, 0.0, 0.06 if canister_grade == 1 else 1.0
		)
	return _grade_materials[canister_grade]
