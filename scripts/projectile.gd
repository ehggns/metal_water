class_name Projectile
extends Node2D
## A straight bullet, friendly or hostile. Combat resolves its hits.

const RADIUS := 4.0
const LIFETIME := 1.5
const PLAYER_TEXTURE := preload("res://assets/effects/player_bullet.png")
const ENEMY_TEXTURE := preload("res://assets/effects/enemy_bullet.png")

var velocity := Vector2.ZERO
var damage := 25.0
var hostile := false
var _age := 0.0
var max_distance := INF
var distance_travelled := 0.0
var remaining_hits := 1
var hit_enemies := {}
var knockback := 0.0
var knockback_direction := Vector2.ZERO
var blast_hits := {}
var previous_position := Vector2.ZERO


## Aims along `direction` at `projectile_speed` px/s.
func setup(direction: Vector2, projectile_speed: float, dmg: float, is_hostile := false) -> void:
	velocity = direction.normalized() * projectile_speed
	damage = dmg
	hostile = is_hostile
	rotation = velocity.angle()
	queue_redraw()


## Moves one step. Returns true when the lifetime or `max_distance` is reached.
func tick(delta: float) -> bool:
	previous_position = position
	var lifetime := LIFETIME
	if is_finite(max_distance) and not velocity.is_zero_approx():
		lifetime = maxf(lifetime, max_distance / velocity.length())
	var step := velocity * minf(delta, maxf(0.0, lifetime - _age))
	step = step.limit_length(maxf(0.0, max_distance - distance_travelled))
	position += step
	distance_travelled += step.length()
	_age += delta
	return _age >= lifetime or distance_travelled >= max_distance


## Where on this tick's step the bullet first touches a circle (0 = start,
## 1 = end), or INF when it does not.
func hit_fraction(center: Vector2, radius: float) -> float:
	var offset := previous_position - center
	var movement := position - previous_position
	var c := offset.length_squared() - radius * radius
	if c <= 0.0:
		return 0.0
	var a := movement.length_squared()
	if is_zero_approx(a):
		return INF
	var b := offset.dot(movement)
	var discriminant := b * b - a * c
	if discriminant < 0.0:
		return INF
	var fraction := (-b - sqrt(discriminant)) / a
	return fraction if fraction >= 0.0 and fraction <= 1.0 else INF


func _draw() -> void:
	var texture := ENEMY_TEXTURE if hostile else PLAYER_TEXTURE
	draw_texture(texture, -texture.get_size() * 0.5)
