shader_type canvas_item;
#include "res://world/shader_guard.gdshaderinc"
// Radial speed streaks near the screen edge (driving fast). Drawn by Player.gd (_update_speed_lines) under the touch HUD.
// intensity: 0..1. No screen texture is read, so it is cheap on mobile.

uniform float intensity : hint_range(0.0, 1.0) = 0.0;

float hash11(float n) {
	return fract(sin(n * 91.3458) * 47453.5453);
}

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	float a = atan(p.y, p.x) / 6.2831853 + 0.5;
	float cells = 96.0;
	float cell = floor(a * cells);
	float f = fract(a * cells);
	float h = hash11(cell);
	float h2 = hash11(cell + 17.0);
	// each streak flickers on / off a few times a second, with its own phase
	float on = step(0.45 + (1.0 - intensity) * 0.35, hash11(cell + floor(TIME * 9.0 + h * 5.0) * 3.0));
	float w = mix(0.05, 0.16, h2);
	float line = smoothstep(0.5 - w, 0.5, f) * (1.0 - smoothstep(0.5, 0.5 + w, f));
	// streaks live in the outer ring; longer ones for some cells
	float inner = mix(0.62, 0.86, h) - 0.12 * intensity;
	float ring = smoothstep(inner, inner + 0.35, r);
	float alpha = line * on * ring * intensity * 0.42;
	COLOR = vec4(1.0, 1.0, 1.0, clamp(sg_f(alpha, 0.0), 0.0, 0.5));
}
