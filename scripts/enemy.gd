class_name Enemy
extends Node2D
## One enemy: an archetype (Kind) with a tier, chase or kite movement, Rifle fire
## and the walk animation. Combat resolves its hits.

const MAX_SPEED := 160.0
const RIFLE_RANGE := 165.0
const RIFLE_RETREAT_FRACTION := 0.72
const RIFLE_FIRE_INTERVAL := 2.2
const RIFLE_PROJECTILE_SPEED := 240.0
const HIT_FLASH_DURATION := 0.14
const HIT_FLASH_COLOR := Color("ff5544")

enum Kind { RIFLE, SHIELD, BRUTE, SCRAPPER }

const PALETTE := preload("res://scripts/tier_palette.gd")
## Tier 0 original, 1 violet, 2 crimson: multipliers of speed, damage and HP.
const TIERS := [
	{"hue": 0.0, "speed": 1.0, "damage": 1.0, "hp": 1.0},
	{"hue": 0.75, "speed": 1.05, "damage": 1.10, "hp": 1.15},
	{"hue": 0.985, "speed": 1.10, "damage": 1.20, "hp": 1.30},
]

const TIER_ARMOR_COLORS := [
	[],
	["4c443b", "423c32", "635b52", "3c352c", "433a2e", "cd642e", "9b2e09", "642f0f", "322017", "281810"],
	["453c2c", "e15b04", "aa4a0d", "2e1302", "8d3302", "534838", "645844", "5b2505", "685339", "fbbb1b", "a53c01", "cb2d00"],
	["d79c16", "ce7a02", "6e522a", "352917", "4e2d09", "916425", "ffd166", "261a0f", "514734", "443c2b", "393324"],
]

const ARCHETYPES: Array[Dictionary] = [
	{
		"walk_frames": [
			preload("res://assets/enemies/enemy_rifle_wholebody_01.png"),
			preload("res://assets/enemies/enemy_rifle_wholebody_02.png"),
			preload("res://assets/enemies/enemy_rifle_wholebody_03.png"),
			preload("res://assets/enemies/enemy_rifle_wholebody_04.png"),
		],
		"walk_fps": 10.0,
		"radius": 10.0, "hp": 24.0, "speed": 72.0,
		"damage_range": Vector2i(3, 5),
	},
	{
		"walk_frames": [
			preload("res://assets/enemies/enemy_shield_wholebody_01.png"),
			preload("res://assets/enemies/enemy_shield_wholebody_02.png"),
			preload("res://assets/enemies/enemy_shield_wholebody_03.png"),
			preload("res://assets/enemies/enemy_shield_wholebody_04.png"),
		],
		"walk_fps": 8.0,
		"radius": 14.0, "hp": 70.0, "speed": 56.0,
		"damage_range": Vector2i(15, 21),
	},
	{
		"walk_frames": [
			preload("res://assets/enemies/enemy_brute_wholebody_01.png"),
			preload("res://assets/enemies/enemy_brute_wholebody_02.png"),
			preload("res://assets/enemies/enemy_brute_wholebody_03.png"),
			preload("res://assets/enemies/enemy_brute_wholebody_04.png"),
		],
		"walk_fps": 6.0,
		"radius": 24.0, "hp": 200.0, "speed": 38.0,
		"damage_range": Vector2i(24, 32),
	},
	{
		"walk_frames": [
			preload("res://assets/enemies/enemy_scrapper_wholebody_01.png"),
			preload("res://assets/enemies/enemy_scrapper_wholebody_02.png"),
			preload("res://assets/enemies/enemy_scrapper_wholebody_03.png"),
			preload("res://assets/enemies/enemy_scrapper_wholebody_04.png"),
		],
		"walk_fps": 12.0,
		"radius": 8.0, "hp": 18.0, "speed": 96.0,
		"damage_range": Vector2i(8, 10),
	},
]

var tier := 0
var hp := 0.0
var max_hp := 0.0
var speed := 0.0
## Contact damage per second.
var damage := 0.0
var damage_min := 0
var damage_max := 0
var radius := 10.0
var kind := Kind.RIFLE
var velocity := Vector2.ZERO

var _target: Player
var _sprite: Sprite2D
var _walk_frames: Array[Texture2D] = []
var _walk_fps := 1.0
var _walk_time := 0.0
var _shot_cooldown := 0.0
var _hit_flash_time := 0.0


## Sets the archetype, tier and stats, scaled by the director's `hp_mult` and
## `speed_mult`. Rifles are always tier 0.
func setup(
	target: Player,
	hp_mult: float,
	speed_mult: float,
	enemy_kind := Kind.RIFLE,
	enemy_tier := 0,
) -> void:
	_target = target
	kind = enemy_kind
	tier = clampi(enemy_tier, 0, 2) if kind != Kind.RIFLE else 0
	var modifiers: Dictionary = TIERS[tier]
	var archetype := ARCHETYPES[kind]
	radius = archetype["radius"]
	max_hp = archetype["hp"] * hp_mult * modifiers["hp"]
	hp = max_hp
	speed = clampf(archetype["speed"] * speed_mult * modifiers["speed"], 10.0, MAX_SPEED)
	var damage_range: Vector2i = archetype["damage_range"]
	damage_min = roundi(damage_range.x * modifiers["damage"])
	damage_max = roundi(damage_range.y * modifiers["damage"])
	damage = (damage_min + damage_max) * 0.5
	_shot_cooldown = 0.8 if kind == Kind.RIFLE else 0.0
	_walk_frames.assign(archetype["walk_frames"])
	_walk_fps = archetype["walk_fps"]
	_walk_time = 0.0
	_hit_flash_time = 0.0
	_sprite = Sprite2D.new()
	_sprite.texture = _walk_frames[0]
	_sprite.material = tier_material(kind, tier)
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_sprite)


## Moves toward the leader (Rifles keep their distance) and animates the walk.
func tick(delta: float) -> void:
	if _target == null:
		return
	_hit_flash_time = maxf(0.0, _hit_flash_time - delta)
	_sprite.modulate = HIT_FLASH_COLOR if _hit_flash_time > 0.0 else Color.WHITE
	_shot_cooldown = maxf(0.0, _shot_cooldown - delta)
	var to_target := _target.position - position
	var direction := to_target.normalized()
	if absf(to_target.x) > 0.05:
		var source_faces_left := kind == Kind.BRUTE or kind == Kind.SCRAPPER
		_sprite.flip_h = (to_target.x < 0.0) != source_faces_left
	if kind == Kind.RIFLE:
		var distance := to_target.length()
		if distance < RIFLE_RANGE * RIFLE_RETREAT_FRACTION:
			direction = -direction
		elif distance <= RIFLE_RANGE:
			direction = Vector2.ZERO
	velocity = direction * speed
	position += velocity * delta
	_update_walk(delta)


func _update_walk(delta: float) -> void:
	if velocity.is_zero_approx():
		_walk_time = 0.0
		_sprite.texture = _walk_frames[0]
		return
	_walk_time += delta
	_sprite.texture = _walk_frames[int(_walk_time * _walk_fps) % _walk_frames.size()]


## True when a Rifle can fire.
func weapon_ready() -> bool:
	return kind == Kind.RIFLE and _shot_cooldown <= 0.0


## Starts the Rifle cooldown.
func consume_weapon() -> void:
	_shot_cooldown = RIFLE_FIRE_INTERVAL


## One damage roll in [damage_min, damage_max].
func roll_damage(rng: RandomNumberGenerator) -> float:
	return float(rng.randi_range(damage_min, damage_max))


## Removes `amount` HP. Returns true when the hit kills.
func take_damage(amount: float) -> bool:
	hp -= amount
	if hp > 0.0:
		_hit_flash_time = HIT_FLASH_DURATION
		_sprite.modulate = HIT_FLASH_COLOR
	return hp <= 0.0


static var _walk_materials := {}


## The recolor material of `enemy_kind` at `enemy_tier`; null for tier 0 and Rifles.
## Walk materials are shared; `death` materials are new, because the dissolve changes them.
static func tier_material(enemy_kind: int, enemy_tier: int, death := false) -> ShaderMaterial:
	if enemy_tier == 0 or enemy_kind == Kind.RIFLE:
		return null
	var key := Vector2i(enemy_kind, enemy_tier)
	if not death and _walk_materials.has(key):
		return _walk_materials[key]
	var material := PALETTE.create(TIER_ARMOR_COLORS[enemy_kind], TIERS[enemy_tier]["hue"], 0.5)
	if not death:
		_walk_materials[key] = material
	else:
		material.set_shader_parameter(&"recolor_warm", true)
		material.set_shader_parameter(&"tier_hue", TIERS[enemy_tier]["hue"])
	return material
