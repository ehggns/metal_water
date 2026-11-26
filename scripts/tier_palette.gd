extends RefCounted
## Builds recolor materials that map a sprite's palette to a new hue (enemy tiers, canister grades).

const SHADER := preload("res://assets/effects/pixel_dissolve.gdshader")


## A material that maps each hex color in `colors` to `hue` with the same value;
## saturation is at least `minimum_saturation`, times `saturation_scale`.
static func create(colors: Array, hue: float, minimum_saturation: float, saturation_scale := 1.0) -> ShaderMaterial:
	var source: Array[Vector4] = []
	var target: Array[Vector4] = []
	for hex: String in colors:
		var color := Color(hex)
		var replacement := Color.from_hsv(hue, maxf(color.s, minimum_saturation) * saturation_scale, color.v)
		source.append(Vector4(color.r, color.g, color.b, 1.0))
		target.append(Vector4(replacement.r, replacement.g, replacement.b, 1.0))
	source.resize(32)
	target.resize(32)
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter(&"color_count", colors.size())
	material.set_shader_parameter(&"source_colors", source)
	material.set_shader_parameter(&"target_colors", target)
	return material
