shader_type canvas_item;
render_mode blend_disabled;
#include "res://world/shader_guard.gdshaderinc"
// Night vision + thermal imaging of the FPV drone camera (full-screen post effect, see vehicles/DroneVision.gd).
// mode: 1 = night vision (green phosphor, light amplification, grain), 2 = thermal.
// Thermal: DroneVision paints every heat source (people, cars, helicopters ...) with a marker material: blue = 1, green = 0, red = heat (0.4 .. 1).
// This shader finds that marker, draws it in glowing red, and turns everything else into a cold, dark, blue-grey picture.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform int mode = 1;
uniform float amount : hint_range(0.0, 1.0) = 1.0;   // fade in when the mode is switched on
uniform float time = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

// 0..1: how strongly this pixel is a heat marker
float marker(vec3 c) {
	float a = clamp((c.b - c.g - 0.40) / 0.35, 0.0, 1.0);
	float b = clamp((c.r - c.g - 0.22) / 0.20, 0.0, 1.0);
	return a * b;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 px = SCREEN_PIXEL_SIZE;
	vec3 src = texture(screen_tex, uv).rgb;
	float lum = dot(src, vec3(0.299, 0.587, 0.114));
	vec3 col = src;

	if (mode == 1) {
		// ---- night vision: strong gain that lifts the dark, soft knee on the highlights, green phosphor, grain, goggle vignette
		float g = 1.0 - exp(-lum * 6.0);
		g = pow(g, 0.82);
		float n = hash21(uv * vec2(1280.0, 720.0) + fract(time) * 91.7);
		g = g * (0.88 + 0.24 * n) + (n - 0.5) * 0.06;
		float scan = 0.94 + 0.06 * sin(uv.y * 900.0 + time * 6.0);
		vec2 q = uv - 0.5;
		float vig = smoothstep(0.82, 0.30, length(q * vec2(1.0, 1.15)));
		g *= scan * mix(0.55, 1.0, vig);
		vec3 phos = vec3(0.10, 1.0, 0.22) * g;
		phos += vec3(0.35, 0.50, 0.35) * pow(clamp(g, 0.0, 1.0), 5.0);   // very bright spots burn out towards white
		col = phos;
	} else if (mode == 2) {
		// ---- thermal: cold world = dark blue-grey, heat markers = glowing red
		float m = marker(src);
		float heat = clamp(src.r / max(src.b, 0.001), 0.0, 1.0);
		// glow around the hot things (8 taps)
		float halo = 0.0;
		float hh = 0.0;
		for (int i = 0; i < 8; i++) {
			float a = float(i) * 0.785398;
			vec2 o = vec2(cos(a), sin(a)) * px * 7.0;
			vec3 s = texture(screen_tex, uv + o).rgb;
			float sm = marker(s);
			halo += sm;
			hh = max(hh, sm * clamp(s.r / max(s.b, 0.001), 0.0, 1.0));
		}
		halo /= 8.0;
		float n = hash21(uv * vec2(900.0, 500.0) + fract(time) * 53.0);
		float cold = pow(clamp(lum, 0.0, 1.0), 0.95);
		vec3 world = mix(vec3(0.02, 0.03, 0.09), vec3(0.50, 0.53, 0.60), cold * 0.8);
		world += (n - 0.5) * 0.035;
		// hot colour: heat 1.0 = bright red, lower heat (helicopter ...) = darker orange-red
		float t = clamp((heat - 0.45) / 0.55, 0.0, 1.0);
		vec3 hot = mix(vec3(0.55, 0.14, 0.06), vec3(1.0, 0.08, 0.04), t);
		hot += vec3(0.0, 0.10, 0.02) * t * (1.0 - m * 0.4);                 // slightly warmer core
		vec3 glow = mix(vec3(0.55, 0.05, 0.02), vec3(1.0, 0.10, 0.04), hh) * halo * 1.4;
		col = mix(world, hot, m) + glow * (1.0 - m);
		col *= 0.94 + 0.06 * sin(uv.y * 700.0);
	}
	COLOR = vec4(sg_col(mix(src, col, amount), vec3(0.0), 64.0), 1.0);
}
