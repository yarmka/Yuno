shader_type canvas_item;
#include "res://world/shader_guard.gdshaderinc"

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float blur_amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 pixel = SCREEN_PIXEL_SIZE * mix(0.0, 5.0, blur_amount);
	vec4 center = texture(screen_texture, SCREEN_UV);
	vec4 blurred = center * 0.24;
	blurred += texture(screen_texture, SCREEN_UV + vec2(pixel.x, 0.0)) * 0.12;
	blurred += texture(screen_texture, SCREEN_UV - vec2(pixel.x, 0.0)) * 0.12;
	blurred += texture(screen_texture, SCREEN_UV + vec2(0.0, pixel.y)) * 0.12;
	blurred += texture(screen_texture, SCREEN_UV - vec2(0.0, pixel.y)) * 0.12;
	blurred += texture(screen_texture, SCREEN_UV + pixel) * 0.07;
	blurred += texture(screen_texture, SCREEN_UV - pixel) * 0.07;
	blurred += texture(screen_texture, SCREEN_UV + vec2(pixel.x, -pixel.y)) * 0.07;
	blurred += texture(screen_texture, SCREEN_UV + vec2(-pixel.x, pixel.y)) * 0.07;
	vec4 o = mix(center, blurred, blur_amount);
	COLOR = vec4(sg_col(o.rgb, vec3(0.0), 64.0), sg_f(o.a, 1.0));
}
