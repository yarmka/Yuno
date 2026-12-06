shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled, shadows_disabled, vertex_lighting;
#include "res://world/shader_guard.gdshaderinc"
// Leaf cards of the Mountain Forest (trees + bushes), see world/maps/ForestEnv.gd.
// Why a shader and not a StandardMaterial3D: a leaf card is seen from both sides. With normal lighting the side facing the sun
// came out neon and the other side dull. Here the light on a leaf comes mostly from the sky direction (up), the same on BOTH sides,
// so a tree has one even colour all around. Alpha-scissor (no blending).
// Performance (Mali-G57 test: the forest was the biggest GPU cost): the leaves do not receive shadows (shadows_disabled: no shadow-map
// lookups per pixel) and are lit per VERTEX (vertex_lighting: the sky-up normal is almost the same everywhere on a card, so the look
// is the same but the pixel shader only samples the texture and cuts the alpha). The normal is therefore set in vertex().
//   green_mix  0 = the texture colour, 1 = every leaf turned green (used on the old oak / birch trees whose leaves had almost no green)

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.42;
uniform float green_mix : hint_range(0.0, 1.0) = 0.0;
uniform float sky_k : hint_range(0.0, 1.0) = 0.8;
uniform float max_luma : hint_range(0.02, 0.5) = 0.10;   // brightest a leaf may get (linear): no neon whatever the texture / tint
uniform float sat : hint_range(0.0, 1.0) = 0.7;          // 1 = full colour, lower = calmer colour
// Sway (vertex shader only: no pixel cost). `wind` (0..1) is the same value the grass gets (ForestScatter sets it from the weather).
// Only the upper part of a tree moves (the trunk base and small bushes stay still), by a few centimetres in calm air.
uniform float wind : hint_range(0.0, 1.0) = 0.15;
uniform float sway_height = 7.0;   // height (model units) where the sway reaches its full size

void vertex() {
	// trees are only turned around Y and scaled evenly, so world "up" is model-space (0,1,0): lean every leaf normal towards the sky
	NORMAL = sg_dir(mix(NORMAL, vec3(0.0, 1.0, 0.0), sky_k), vec3(0.0, 1.0, 0.0));   // a card facing straight down + sky_k 0.5 = zero vector = NaN
	float h = smoothstep(1.5, max(sway_height, 2.0), VERTEX.y);
	if (h > 0.0) {
		vec3 o = MODEL_MATRIX[3].xyz;                       // every tree starts its sway at its own moment
		float t = TIME * (0.9 + wind * 1.6);
		float ph = o.x * 0.21 + o.z * 0.17;
		float amp = (0.025 + wind * 0.10) * h;
		float gust = sin(t + ph) * 0.65 + sin(t * 2.1 + ph * 1.7) * 0.35;
		float flut = sin(TIME * (3.0 + wind * 3.0) + VERTEX.x * 1.9 + VERTEX.z * 1.3 + VERTEX.y * 0.7) * 0.012 * h;   // leaves flutter a little
		VERTEX.x += gust * amp + flut;
		VERTEX.z += cos(t * 0.8 + ph) * amp * 0.6 + flut;
	}
}

void fragment() {
	vec4 a = texture(albedo_tex, UV);
	float l = dot(a.rgb, vec3(0.299, 0.587, 0.114));
	vec3 c = a.rgb;
	if (green_mix > 0.001) {
		vec3 green = vec3(l) * vec3(0.55, 1.2, 0.32) + vec3(0.0, 0.02, 0.0);
		c = mix(c, green, green_mix);
	}
	c *= tint.rgb;
	float lum = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(lum), c, sat);
	c *= min(1.0, max_luma / max(lum, 0.0001));
	ALBEDO = sg_col(c, vec3(0.05), 4.0);   // glitch protection
	ALPHA = a.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	ROUGHNESS = 1.0;
}
