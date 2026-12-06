shader_type spatial;
render_mode ambient_light_disabled, specular_disabled;
#include "res://world/shader_guard.gdshaderinc"
// Rock inside the mining caves (world/maps/MineBuilder.gd).
//  * the sky / ambient light is switched off: inside it is dark, only lamps (the miner's helmet lamp) light the rock
//  * the sun and the moon only reach the first metres behind the mouth (they fade out over `sun_fade_end` metres)
//  * a very faint glow (`glow`) keeps the shapes barely visible so it is never pure black

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_tex = true;
uniform vec3 tint : source_color = vec3(0.45, 0.43, 0.40);
uniform vec3 mouth_pos = vec3(0.0);   // world position of the cave mouth
uniform vec3 mouth_dir = vec3(0.0, 0.0, 1.0);   // world direction into the mountain
uniform float sun_fade_end = 9.0;
uniform float glow = 0.04;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 c = use_tex ? texture(albedo_tex, UV).rgb : tint;
	c = sg_col(c, vec3(0.0), 4.0);   // glitch protection
	ALBEDO = c;
	ROUGHNESS = 0.95;
	EMISSION = sg_col(c * glow, vec3(0.0), 8.0);
}

void light() {
	float k = 1.0;
	if (LIGHT_IS_DIRECTIONAL) {
		float t = dot(wpos - mouth_pos, mouth_dir);
		k = 1.0 - smoothstep(-1.0, sun_fade_end, t);
	}
	DIFFUSE_LIGHT += clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION * LIGHT_COLOR * k / PI;
}
