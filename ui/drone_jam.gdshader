shader_type canvas_item;
#include "res://world/shader_guard.gdshaderinc"
// Section 7: the FPV video link dies. Snow, rolling picture, sideways tearing, wavy distortion, colour split, bright bars, scan lines.
// amount: 0 = clean picture, 1 = total loss of signal.  flash: 1 = white flash (the moment of the blast), fades to 0.

uniform sampler2D screen_texture : hint_screen_texture, filter_linear;
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform float flash : hint_range(0.0, 1.0) = 0.0;

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	float t = mod(floor(TIME * 24.0), 997.0);
	vec2 uv = SCREEN_UV;
	// the picture rolls vertically now and then (vertical hold lost)
	float roll = step(0.9 - 0.3 * amount, hash11(t * 0.37)) * amount * 0.25;
	uv.y = fract(uv.y + roll * (hash11(t) - 0.5) * 2.0);
	// horizontal tearing: random bands jump sideways
	float row = floor(uv.y * 40.0);
	float tear = step(0.75 - 0.4 * amount, hash21(vec2(row, t))) * (hash21(vec2(row, t + 7.0)) - 0.5);
	uv.x += tear * 0.25 * amount;
	// wavy distortion
	uv.x += sin(uv.y * 70.0 + TIME * 40.0) * 0.006 * amount;
	uv.y += sin(uv.x * 30.0 + TIME * 25.0) * 0.003 * amount;
	uv = clamp(uv, vec2(0.0), vec2(1.0));
	// colour split
	float split = (0.004 + 0.02 * amount) * (0.5 + hash11(t + 3.0));
	vec3 col;
	col.r = texture(screen_texture, uv + vec2(split, 0.0)).r;
	col.g = texture(screen_texture, uv).g;
	col.b = texture(screen_texture, uv - vec2(split, 0.0)).b;
	// the colour drains as the signal dies
	float g = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, vec3(g) * vec3(0.85, 1.0, 0.9), amount * 0.6);
	// snow
	float n = hash21(SCREEN_UV * vec2(900.0, 700.0) + vec2(t * 13.1, t * 7.7));
	col = mix(col, vec3(n), clamp(amount * amount * 0.85 + amount * 0.12, 0.0, 0.92));
	// bright interference bars
	float bar = step(0.93, hash21(vec2(floor(SCREEN_UV.y * 24.0 + t * 3.0), t))) * amount;
	col += vec3(0.5) * bar * hash21(vec2(SCREEN_UV.x * 5.0, t));
	// scan lines
	float py = SCREEN_UV.y / SCREEN_PIXEL_SIZE.y;
	col *= 0.88 + 0.12 * sin(py * 3.14159);
	col = mix(col, vec3(1.0), flash);
	COLOR = vec4(sg_col(col, vec3(0.0), 64.0), 1.0);
}
