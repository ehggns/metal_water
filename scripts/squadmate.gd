class_name Squadmate
extends Node2D
## One SOS specialist: its role weapon, rescue progress, following the leader and
## Medic healing. Squad owns the rescue rules.

enum Role { SNIPER, ENGINEER, MEDIC }
enum State { WAITING, FOLLOWING }

const RECRUIT_RADIUS := 34.0
const RESCUE_DURATION := 0.6
const JOIN_SPEED := 600.0
const FRIENDLY_COLOR := Color("72d6c9")

const WEAPONS := [
	{
		"name": "Sniper", "damage_min": 55, "damage_max": 70, "interval": 1.5,
		"range": 700.0, "speed": 900.0, "hits": 3, "pellets": 1,
	},
	{
		"name": "Engineer", "damage_min": 6, "damage_max": 9, "interval": 1.2,
		"range": 180.0, "speed": 430.0, "hits": 1, "pellets": 7,
	},
	{
		"name": "Medic", "damage_min": 8, "damage_max": 12, "interval": 0.7,
		"range": 240.0, "speed": 480.0, "hits": 1, "pellets": 1,
	},
]
const SHOTGUN_SPREAD := PI / 3.0
const HEAL_INTERVAL := 6.0
const HEAL_AMOUNT := 12.0
const HEAL_FLASH_DURATION := 0.5

var radius := Player.RADIUS
var _hit_flash_time := 0.0
var _hit_blink_elapsed := 0.0
var upgrade_ranks: Dictionary = {}
var weapon: Dictionary
var heal_amount := HEAL_AMOUNT
var heal_interval := HEAL_INTERVAL
var role := Role.SNIPER
var heal_cooldown := HEAL_INTERVAL
var heal_flash := 0.0
var state := State.WAITING
var squad_slot := 0
var rescue_time := 0.0
var joining := false
var _fire_cooldown := 0.0
var _sprite: AnimatedSprite2D


## Places the specialist at `waiting_position` with the weapon and sprites of `specialist_role`.
func setup(waiting_position: Vector2, specialist_role: Role) -> void:
	position = waiting_position
	role = specialist_role
	upgrade_ranks.clear()
	weapon = WEAPONS[role].duplicate()
	weapon["spread"] = 60.0
	weapon["knockback"] = 0.0
	var prefix: String = WEAPONS[role]["name"].to_lower()
	var frames := SpriteFrames.new()
	frames.remove_animation(&"default")
	for animation in [&"idle", &"walk"]:
		frames.add_animation(animation)
		frames.set_animation_speed(animation, 10.0)
		var count := 1 if animation == &"idle" else 4
		for frame in count:
			var suffix := "idle" if animation == &"idle" else "walk_%02d" % (frame + 1)
			frames.add_frame(animation, load("res://assets/characters/%s_%s.png" % [prefix, suffix]))
	_sprite = AnimatedSprite2D.new()
	_sprite.name = &"AnimatedSprite2D"
	_sprite.material = ShaderMaterial.new()
	_sprite.material.shader = Player.HIT_BLINK_SHADER
	_sprite.sprite_frames = frames
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_sprite.play(&"idle")
	add_child(_sprite)
	queue_redraw()


## Joins the squad: starts following and resets the cooldowns.
func recruit() -> void:
	state = State.FOLLOWING
	heal_cooldown = heal_interval
	_fire_cooldown = 0.0
	queue_redraw()


## Follows the leader (walking into its slot after a rescue), advances the cooldowns and animates.
func tick(
	delta: float,
	leader_position: Vector2,
	movement: Vector2,
) -> void:
	_fire_cooldown = maxf(0.0, _fire_cooldown - delta)
	if state != State.FOLLOWING:
		return

	_hit_flash_time = maxf(0.0, _hit_flash_time - delta)
	_hit_blink_elapsed += delta
	Player.show_hit_blink(_sprite, _hit_flash_time, _hit_blink_elapsed)
	heal_cooldown = maxf(0.0, heal_cooldown - delta)
	if heal_flash > 0.0:
		heal_flash = maxf(0.0, heal_flash - delta)
		queue_redraw()
	var target := squad_position(leader_position)
	if joining:
		var previous := position
		position = position.move_toward(target, JOIN_SPEED * delta)
		movement = position - previous
		face_direction(movement)
		joining = position != target
	else:
		position = target
	var animation := &"idle" if movement.is_zero_approx() else &"walk"
	if _sprite.animation != animation:
		_sprite.play(animation)


## This member's slot next to `leader_position`.
func squad_position(leader_position: Vector2) -> Vector2:
	return leader_position + Vector2(-20.0 if squad_slot == 0 else 20.0, 24.0)


func is_waiting() -> bool:
	return state == State.WAITING


func is_following() -> bool:
	return state == State.FOLLOWING


## True when following and the cooldown is over.
func weapon_ready() -> bool:
	return is_following() and _fire_cooldown <= 0.0


## Starts the attack cooldown of `interval` seconds.
func consume_weapon(interval: float) -> void:
	_fire_cooldown = interval


## Starts the hit blink, or extends it without restarting its phase.
func flash_hit() -> void:
	if _hit_flash_time <= 0.0:
		_hit_blink_elapsed = 0.0
		_sprite.modulate = Enemy.HIT_FLASH_COLOR
		_sprite.material.set_shader_parameter(&"white_flash", 0.0)
	_hit_flash_time = Enemy.HIT_FLASH_DURATION


## Turns the sprite toward the horizontal part of `direction`.
func face_direction(direction: Vector2) -> void:
	if absf(direction.x) > 0.01:
		_sprite.flip_h = direction.x < 0.0


func _draw() -> void:
	if heal_flash > 0.0:
		draw_arc(
			Vector2.ZERO, 18.0 + (1.0 - heal_flash / HEAL_FLASH_DURATION) * 12.0,
			0.0, TAU, 32, Color(FRIENDLY_COLOR, heal_flash * 2.0), 2.0,
		)
	if state == State.WAITING and rescue_time > 0.0:
		draw_rect(Rect2(-12, -24, 24, 3), Color("292a28"))
		draw_rect(Rect2(-12, -24, 24 * rescue_time / RESCUE_DURATION, 3), Color("d9bd82"))
