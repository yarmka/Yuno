shader_type canvas_item;
#include "res://world/shader_guard.gdshaderinc"
// Cinematic colour grade drawn over the 3D picture (under the HUD). Driven by ui/CinematicFilter.gd.
//   amount : the permanent look (0 = nothing). Teal shadows / warm highlights, a soft S-curve, slightly lifted blacks,
//            a little desaturation, lens colour fringing towards the corners, a soft corner shade and fine film grain.
//   intro  : the map-entry cinematic: the same look pushed much harder (colder, flatter, heavier corners and grain).
//   fade   : 1 = black (fade in from black at the start of the entry cinematic).

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float amount : hint_range(0.0, 1.0) = 0.7;
uniform float intro : hint_range(0.0, 1.0) = 0.0;
uniform float fade : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - vec2(0.5);
	float r2 = dot(c, c);
	float k = clamp(amount + intro * 0.45, 0.0, 1.0);

	// lens colour fringing: red and blue are pulled apart a little more towards the corners
	float ca = (0.0014 + 0.0030 * intro) * k * r2 * 4.0;
	vec3 col;
	col.r = texture(screen_tex, uv - c * ca).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv + c * ca).b;

	float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));

	// split toning: cool teal in the shadows, warm orange in the highlights
	float sh = 1.0 - smoothstep(0.0, 0.55, luma);
	float hi = smoothstep(0.45, 1.0, luma);
	vec3 tint = vec3(-0.020, 0.028, 0.060) * sh + vec3(0.065, 0.032, -0.040) * hi;
	col += tint * k * (1.6 + 0.9 * intro);

	// slightly desaturated, more so in the entry cinematic
	col = mix(vec3(luma), col, 1.0 - 0.14 * k - 0.10 * intro);

	// filmic S-curve for contrast
	vec3 cc = clamp(col, 0.0, 1.0);
	col = mix(col, cc * cc * (3.0 - 2.0 * cc), 0.50 * k);

	// lifted blacks and a touch of fade, like printed film
	col = col * (1.0 - 0.04 * k) + vec3(0.018, 0.020, 0.026) * k;

	// corner shade
	float vig = smoothstep(0.20, 0.95, r2 * 2.3);
	col *= 1.0 - vig * (0.30 * k + 0.38 * intro);

	// fine film grain (moves every frame)
	float g = fract(sin(dot(uv * vec2(1920.0, 1080.0) + vec2(TIME * 61.7, TIME * 37.3), vec2(12.9898, 78.233))) * 43758.5453);
	col += (g - 0.5) * (0.032 * k + 0.030 * intro);

	col = mix(col, vec3(0.0), fade);
	COLOR = vec4(sg_col(col, vec3(0.0), 64.0), 1.0);
}
