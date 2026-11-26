shader_type canvas_item;

uniform int color_count = 0;
uniform vec4 source_colors[32];
uniform vec4 target_colors[32];
uniform bool recolor_warm = false;
uniform float tier_hue = 0.0;

uniform float dissolve : hint_range(0.0, 1.0) = 0.0;

float pixel_noise(vec2 cell) {
	return fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
}

vec3 rgb_to_hsv(vec3 c) {
	vec4 k = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, k.wz), vec4(c.gb, k.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 0.00001)), d / (q.x + 0.00001), q.x);
}

vec3 hsv_to_rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

void fragment() {
	if (recolor_warm) {
		vec3 hsv = rgb_to_hsv(COLOR.rgb);
		if (hsv.x < 0.18 && hsv.y > 0.25 && hsv.z > 0.1) {
			COLOR.rgb = hsv_to_rgb(vec3(tier_hue, max(hsv.y, 0.5), hsv.z));
		}
	} else {
		for (int i = 0; i < color_count; i++) {
			if (distance(COLOR.rgb, source_colors[i].rgb) < 0.002) {
				COLOR.rgb = target_colors[i].rgb;
				break;
			}
		}
	}
	vec2 cell = floor(UV / TEXTURE_PIXEL_SIZE / 2.0);
	if (COLOR.a > 0.0 && pixel_noise(cell) < dissolve) {
		discard;
	}
}
