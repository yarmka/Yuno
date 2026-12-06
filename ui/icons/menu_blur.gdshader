shader_type canvas_item;
#include "res://world/shader_guard.gdshaderinc"
// Blurs everything drawn beneath this rect (the photo + the red/blue police lights), then darkens it a little for readable buttons.
uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float blur_lod : hint_range(0.0, 6.0) = 3.2;
uniform float spread : hint_range(0.0, 0.05) = 0.012;
uniform float darken : hint_range(0.0, 1.0) = 0.28;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 c = textureLod(screen_tex, uv, blur_lod).rgb * 0.2;
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.7853982;
		vec2 o = vec2(cos(a), sin(a)) * spread;
		c += textureLod(screen_tex, uv + o, blur_lod).rgb * 0.1;
	}
	COLOR = vec4(sg_col(c * (1.0 - darken), vec3(0.0), 64.0), 1.0);
}
