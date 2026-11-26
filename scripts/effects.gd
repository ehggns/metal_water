class_name Effects
extends RefCounted
## Presentation only: muzzle flashes, hit sparks, damage numbers and the enemy
## death animation. No rule reads them: with `enabled` false the run is the same.

const MUZZLE_FLASH_TEXTURE := preload("res://assets/effects/muzzle_flash.png")
const HIT_IMPACT_TEXTURE := preload("res://assets/effects/hit_impact.png")
const PULVERIZE_SHADER := preload("res://assets/effects/pixel_dissolve.gdshader")
const MUZZLE_FLASH_LIFETIME := 0.05
const HIT_IMPACT_LIFETIME := 0.07
const DAMAGE_NUMBER_LIFETIME := 0.35
const DEATH_FRAME_COUNT := 4
const DEATH_TEXTURES: Array[Texture2D] = [
	preload("res://assets/enemies/enemy_rifle_death.png"),
	preload("res://assets/enemies/enemy_shield_death.png"),
	preload("res://assets/enemies/enemy_brute_explosion.png"),
	preload("res://assets/enemies/enemy_scrapper_death.png"),
]
const DEATH_FRAME_SIZES: Array[Vector2] = [
	Vector2(48, 40),
	Vector2(48, 40),
	Vector2(88, 100),
	Vector2(32, 32),
]
const DEATH_VARIANT_COUNTS: Array[int] = [3, 3, 3, 1]

static var _damage_number_style: LabelSettings

var enabled := true

var _arena: Arena


func _init(arena: Arena) -> void:
	_arena = arena


## A sprite that shows for `lifetime` seconds, then frees itself. Null when effects are off.
func flash(
	texture: Texture2D,
	position_: Vector2,
	rotation_: float,
	color: Color,
	lifetime: float,
	effect_name: StringName,
	scale_multiplier: float = 1.0,
) -> Sprite2D:
	if not enabled:
		return null
	var sprite := Sprite2D.new()
	sprite.name = effect_name
	sprite.texture = texture
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.position = position_
	sprite.rotation = rotation_
	sprite.modulate = color
	sprite.scale = Vector2.ONE * scale_multiplier
	_arena.effects_root.add_child(sprite)
	var tween := sprite.create_tween()
	tween.tween_interval(lifetime)
	tween.tween_callback(sprite.queue_free)
	return sprite


## A muzzle flash just outside a shooter of `radius`, along `direction`.
func muzzle(origin: Vector2, direction: Vector2, radius: float, color: Color, effect_name: StringName) -> void:
	flash(
		MUZZLE_FLASH_TEXTURE,
		origin + direction.normalized() * (radius + 7.0),
		direction.angle(),
		color,
		MUZZLE_FLASH_LIFETIME,
		effect_name,
	)


## A hit spark at `position_`, along the bullet's `rotation_`.
func hit(position_: Vector2, rotation_: float) -> void:
	flash(
		HIT_IMPACT_TEXTURE,
		position_,
		rotation_,
		Color.WHITE,
		HIT_IMPACT_LIFETIME,
		&"HitImpact",
	)


## A rising damage number above a body of `radius`.
func damage_number(amount: float, position_: Vector2, radius: float) -> void:
	if not enabled:
		return
	var label := Label.new()
	label.name = &"DamageNumber"
	label.text = str(roundi(amount))
	label.position = position_ + Vector2(-16.0, -radius - 22.0)
	label.size = Vector2(32.0, 16.0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.z_index = 20
	if _damage_number_style == null:
		_damage_number_style = LabelSettings.new()
		_damage_number_style.font_color = Color("ffd166")
		_damage_number_style.outline_color = Color("242421")
		_damage_number_style.outline_size = 2
		_damage_number_style.font_size = 12
	label.label_settings = _damage_number_style
	_arena.effects_root.add_child(label)
	var tween := label.create_tween()
	tween.tween_property(label, ^"position", label.position + Vector2.UP * 12.0, DAMAGE_NUMBER_LIFETIME)
	tween.parallel().tween_property(label, ^"modulate:a", 0.0, DAMAGE_NUMBER_LIFETIME)
	tween.tween_callback(label.queue_free)


## The death animation of `en`: sheet frames while it drifts to `drop_position`,
## a hold, then a pixel dissolve. Uses the same timing as Combat's drop rule.
func enemy_death(en: Enemy, death_index: int, drop_position: Vector2) -> void:
	var kind := int(en.kind)
	var authored_variant := death_index % DEATH_VARIANT_COUNTS[kind]
	var animation_duration := float(Combat.DEATH_MOTION_VARIANTS[death_index]["duration"])
	var frame_duration := animation_duration / (DEATH_FRAME_COUNT - 1)
	var source_sprite := en.get_child(0) as Sprite2D
	var sprite := flash(
		DEATH_TEXTURES[kind],
		en.position,
		source_sprite.rotation,
		Color.WHITE,
		Combat.death_duration(death_index),
		&"EnemyDeath",
	)
	if sprite == null:
		return
	sprite.material = Enemy.tier_material(en.kind, en.tier, true)
	sprite.flip_h = source_sprite.flip_h
	sprite.region_enabled = true
	sprite.region_filter_clip_enabled = true
	_set_death_frame(sprite, DEATH_FRAME_SIZES[kind], authored_variant, 0)
	var tween := sprite.create_tween()
	for frame in range(1, DEATH_FRAME_COUNT):
		tween.tween_interval(frame_duration)
		tween.tween_callback(
			_set_death_frame.bind(sprite, DEATH_FRAME_SIZES[kind], authored_variant, frame)
		)
	tween.tween_interval(Combat.DEATH_HOLD_DURATION)
	tween.tween_callback(begin_pulverization.bind(sprite))
	tween.tween_interval(Combat.PULVERIZE_DURATION)
	var drift_tween := sprite.create_tween()
	drift_tween.tween_property(sprite, ^"position", drop_position, animation_duration)


## Starts the pixel dissolve of `sprite`.
func begin_pulverization(sprite: Sprite2D) -> void:
	var material := sprite.material as ShaderMaterial
	if material == null:
		material = ShaderMaterial.new()
		material.shader = PULVERIZE_SHADER
		sprite.material = material
	material.set_shader_parameter(&"dissolve", 0.0)
	sprite.create_tween().tween_property(
		material,
		^"shader_parameter/dissolve",
		1.0,
		Combat.PULVERIZE_DURATION,
	)


func _set_death_frame(sprite: Sprite2D, frame_size: Vector2, variant: int, frame: int) -> void:
	sprite.region_rect = Rect2(
		Vector2(frame * frame_size.x, variant * frame_size.y),
		frame_size,
	)
