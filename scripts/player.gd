class_name Player
extends Node2D
## The Assault leader: movement, the shared HP pool, weapon stats, XP and levels.
## The controller supplies the move vector; Combat resolves hits.

const HIT_BLINK_SHADER := preload("res://assets/effects/hit_blink.gdshader")
const HIT_BLINK_STEP := 0.035

const RADIUS := 12.0
const BASE_SPEED := 180.0
const MAX_HP := 80.0
const BURST_RANGE := 360.0
const BURST_SIZE := 3
const BURST_SHOT_INTERVAL := 0.09
const BASE_FIRE_INTERVAL := 0.5
const BASE_DAMAGE_MIN := 14
const BASE_DAMAGE_MAX := 20
const PROJECTILE_SPEED := 480.0
const XP_PER_LEVEL := 5.0
const BASE_PICKUP_RADIUS := 28.0
const HP_BAR_Y := RADIUS + 7.0
const HP_BAR_WIDTH := 28.0

## Squad moves the bar below the squad while specialists follow.
var health_bar_y := HP_BAR_Y
var _health_bar: Node2D

var max_hp := MAX_HP
var hp := MAX_HP
var level := 1
var xp := 0.0
var speed := BASE_SPEED
var fire_interval := BASE_FIRE_INTERVAL
var damage_min := float(BASE_DAMAGE_MIN)
var damage_max := float(BASE_DAMAGE_MAX)
var pickup_radius := BASE_PICKUP_RADIUS
var xp_gain := 100.0
var armor := 0.0
var luck := 0
var burst_size := BURST_SIZE
var burst_shot_interval := BURST_SHOT_INTERVAL
var burst_range := BURST_RANGE
var projectile_speed := PROJECTILE_SPEED
var upgrade_ranks: Dictionary = {}
var aim_direction := Vector2.RIGHT
var _fire_cooldown := 0.0
var _burst_shots := 0
var heal_flash := 0.0
var _hit_flash_time := 0.0
var _hit_blink_elapsed := 0.0

## Per-interval counters, read by rewards and metrics, cleared by clear_tick_events().
var dmg_taken_tick := 0.0
var xp_gained_tick := 0.0
var kills_tick := 0
var min_hp_tick := MAX_HP

@onready var controller: PlayerAgent = $Controller
@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D


func _ready() -> void:
	_health_bar = Node2D.new()
	_health_bar.z_index = 100
	_health_bar.draw.connect(_draw_health_bar)
	add_child(_health_bar)
	controller.init(self)
	sprite.material = ShaderMaterial.new()
	sprite.material.shader = HIT_BLINK_SHADER


## Restores the start stats at `spawn_pos`.
func reset_state(spawn_pos: Vector2) -> void:
	health_bar_y = HP_BAR_Y
	position = spawn_pos
	max_hp = MAX_HP
	hp = max_hp
	level = 1
	xp = 0.0
	speed = BASE_SPEED
	fire_interval = BASE_FIRE_INTERVAL
	damage_min = BASE_DAMAGE_MIN
	damage_max = BASE_DAMAGE_MAX
	pickup_radius = BASE_PICKUP_RADIUS
	xp_gain = 100.0
	armor = 0.0
	luck = 0
	burst_size = BURST_SIZE
	burst_shot_interval = BURST_SHOT_INTERVAL
	burst_range = BURST_RANGE
	projectile_speed = PROJECTILE_SPEED
	upgrade_ranks.clear()
	aim_direction = Vector2.RIGHT
	_fire_cooldown = 0.0
	_burst_shots = 0
	heal_flash = 0.0
	_hit_flash_time = 0.0
	_hit_blink_elapsed = 0.0
	sprite.material.set_shader_parameter(&"white_flash", 0.0)
	sprite.modulate = Color.WHITE
	sprite.play(&"idle")
	sprite.flip_h = false
	clear_tick_events()
	queue_redraw()


## Resets the per-interval counters: damage, XP, kills and lowest HP.
func clear_tick_events() -> void:
	dmg_taken_tick = 0.0
	xp_gained_tick = 0.0
	kills_tick = 0
	min_hp_tick = hp


## Moves along the controller's `move_action` and advances the cooldowns and the hit blink.
func tick_movement(delta: float) -> void:
	_hit_flash_time = maxf(0.0, _hit_flash_time - delta)
	_hit_blink_elapsed += delta
	show_hit_blink(sprite, _hit_flash_time, _hit_blink_elapsed)
	if heal_flash > 0.0:
		heal_flash = maxf(0.0, heal_flash - delta)
		queue_redraw()
	var dir := controller.move_action.limit_length(1.0)
	var next_animation := &"idle" if dir.is_zero_approx() else &"walk"
	if sprite.animation != next_animation:
		sprite.play(next_animation)
	if not dir.is_zero_approx():
		aim_direction = dir.normalized()
	position += dir * speed * delta
	_fire_cooldown = maxf(0.0, _fire_cooldown - delta)


## The red/white blink of a hit sprite.
static func show_hit_blink(target: CanvasItem, flash_time: float, elapsed: float) -> void:
	var blinking := flash_time > 0.0
	var white_phase := int(elapsed / HIT_BLINK_STEP) % 2 == 1
	target.modulate = Enemy.HIT_FLASH_COLOR if blinking and not white_phase else Color.WHITE
	target.material.set_shader_parameter(&"white_flash", 0.85 if blinking and white_phase else 0.0)


## True when the next bullet of the burst can fire.
func weapon_ready() -> bool:
	return _fire_cooldown <= 0.0


## Spends one burst bullet; the burst cooldown starts after the last one.
func consume_weapon() -> void:
	_burst_shots += 1
	if _burst_shots < burst_size:
		_fire_cooldown = burst_shot_interval
		return
	_burst_shots = 0
	_fire_cooldown = fire_interval * 2.0


## One bullet's damage, a whole number in [damage_min, damage_max].
func roll_damage(rng: RandomNumberGenerator) -> float:
	return float(rng.randi_range(roundi(damage_min), roundi(damage_max)))


## Starts the hit blink, or extends it without restarting its phase.
func flash_hit() -> void:
	if _hit_flash_time <= 0.0:
		_hit_blink_elapsed = 0.0
		sprite.modulate = Enemy.HIT_FLASH_COLOR
		sprite.material.set_shader_parameter(&"white_flash", 0.0)
	_hit_flash_time = Enemy.HIT_FLASH_DURATION


## Removes `amount` HP after armor and updates the per-interval counters.
func take_damage(amount: float) -> void:
	amount *= 1.0 - armor / 100.0
	hp = maxf(0.0, hp - amount)
	dmg_taken_tick += amount
	min_hp_tick = minf(min_hp_tick, hp)
	queue_redraw()


func is_dead() -> bool:
	return hp <= 0.0


## Adds XP and levels up while enough XP remains.
func gain_xp(amount: float) -> void:
	xp += amount
	xp_gained_tick += amount
	while xp >= xp_to_next_level():
		xp -= xp_to_next_level()
		level += 1


## XP for the next level: 5, 6, 7, ...
func xp_to_next_level() -> float:
	return XP_PER_LEVEL + level - 1


func _draw() -> void:
	if is_instance_valid(_health_bar):
		_health_bar.queue_redraw()


func _draw_health_bar() -> void:
	var w := HP_BAR_WIDTH
	var frac := hp / max_hp
	_health_bar.draw_rect(Rect2(-w / 2.0, health_bar_y, w, 4.0), Color(0.15, 0.15, 0.15))
	var color := Color("72d6c9") if heal_flash > 0.0 else Color(0.9, 0.25, 0.25)
	_health_bar.draw_rect(Rect2(-w / 2.0, health_bar_y, w * frac, 4.0), color)
