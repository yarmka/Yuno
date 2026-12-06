shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled, shadows_disabled, vertex_lighting;
#include "res://world/shader_guard.gdshaderinc"
// vertex_lighting: grass is lit per vertex (its normals point up and hardly change over a tuft), so the pixel shader only samples the
// texture and cuts the alpha. Cheaper overdraw on weak GPUs (the grass cards overlap a lot).
// Grass tufts of the Mountain Forest map. Only the grass moves (the trees stay still): the upper part of every tuft
// sways with the wind. `wind` (0..1) is set by world/maps/ForestScatter.gd from WeatherController.wind_strength().

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform bool use_alpha = true;
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.45;
uniform float wind : hint_range(0.0, 1.0) = 0.15;
uniform float sway_height = 2.0;
uniform float shrink_start = 45.0;  // metres: tufts start to get smaller...
uniform float max_luma : hint_range(0.05, 1.0) = 0.30;   // brightest a blade may get (linear): no neon / sparkling green whatever the texture and tint
uniform float sat : hint_range(0.0, 1.0) = 0.8;          // 1 = full colour, lower = calmer
uniform float shrink_end = 85.0;    // ...and are gone here (calm distance, no sparkling blades at 70% resolution)   // height (m, in the tuft's own space) where the sway reaches its full size

void vertex() {
	float cam_d = length((MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz);
	VERTEX *= 1.0 - smoothstep(shrink_start, shrink_end, cam_d);
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = clamp(VERTEX.y / max(sway_height, 0.1), 0.0, 1.0);
	h = h * h;
	float t = TIME * (1.1 + wind * 1.9);
	float ph = wp.x * 0.33 + wp.z * 0.27;
	float s1 = sin(t + ph);
	float s2 = sin(t * 2.3 + ph * 1.7);
	float amp = (0.05 + wind * 0.30) * h * sway_height * 0.35;
	VERTEX.x += (s1 * 0.65 + s2 * 0.35) * amp;
	VERTEX.z += cos(t * 0.9 + ph) * amp * 0.6;
}

void fragment() {
	vec4 a = texture(albedo_tex, UV);
	vec3 c = a.rgb * tint.rgb * COLOR.rgb;
	float lum = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(lum), c, sat);
	c *= min(1.0, max_luma / max(lum, 0.0001));
	ALBEDO = sg_col(c, vec3(0.05), 4.0);   // glitch protection
	ROUGHNESS = 1.0;
	if (use_alpha) {
		ALPHA = a.a;
		ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	}
}
