shader_type canvas_item;
#include "res://world/shader_guard.gdshaderinc"
// Smooth red gradient at the screen edges (damage hit + low-health warning). Drawn by DeathScreen.gd.
// intensity: 0..1 strength of the hit flash, low: 0..1 how low the health is (slow heartbeat pulse).

uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float low : hint_range(0.0, 1.0) = 0.0;
uniform float pulse : hint_range(0.0, 1.0) = 0.0;
uniform vec3 edge_color : source_color = vec3(0.62, 0.02, 0.03);
uniform vec3 core_color : source_color = vec3(0.95, 0.10, 0.08);

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	p.x *= 0.92;
	float d = length(p);
	float edge = smoothstep(0.50, 1.38, d);
	edge = edge * edge;
	float strength = intensity * 0.95 + low * (0.18 + 0.22 * pulse);
	float a = clamp(edge * strength, 0.0, 0.92);
	vec3 col = mix(edge_color, core_color, smoothstep(0.7, 1.4, d) * 0.55);
	COLOR = vec4(sg_col(col, vec3(0.0), 64.0), clamp(sg_f(a, 0.0), 0.0, 1.0));
}
