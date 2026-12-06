shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
#include "res://world/shader_guard.gdshaderinc"
// Ground of the Mountain Forest map: 4 real textures blended by weights painted into the vertex colour.
//   COLOR.r = rock (mountains, cliffs)   COLOR.g = walkway (dirt road)   COLOR.b = beach / river bed / lake bed   COLOR.a = snow
//   UV.x    = how much darker (wet lake bed)   UV.y = meadow (greener, lighter ground)
// Everything else is forest floor. No tangents needed: the normal maps are applied in world space (the ground is mapped from above).
//
// PERFORMANCE (same picture, far fewer texture reads on phones):
//   * a texture is only read where its weight is not ~0 (the old version read all of them on every pixel: ~9 reads).
//     The branches use textureGrad() with derivatives taken once outside them, so the mip level stays correct.
//   * the normal maps are only used near the camera (normal_distance .. +fade). Far ground is flat-lit: you cannot see the bumps there anyway.
//   * the big "break the tiling" copy of the forest texture is only read where the forest floor really shows.

uniform sampler2D forest_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D forest_nrm : filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_nrm : filter_linear_mipmap, repeat_enable;
uniform sampler2D path_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D beach_tex : source_color, filter_linear_mipmap, repeat_enable;

uniform float forest_scale = 0.2;   // 1 tile per 5 m
uniform float rock_scale = 0.085;   // 1 tile per ~12 m
uniform float path_scale = 0.4;     // 1 tile per 2.5 m
uniform float beach_scale = 0.25;   // 1 tile per 4 m
uniform float normal_strength = 0.85;
uniform float normal_distance = 45.0; // metres: bumps (normal maps) fade out between this distance and +25 m
const float EPS = 0.02;

varying vec3 lpos;
varying float vdist;

void vertex() {
	lpos = VERTEX;
	vdist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}

void fragment() {
	vec2 uvf = lpos.xz * forest_scale;
	vec2 uvr = lpos.xz * rock_scale;
	const float MIP_BIAS = 1.3; // >1 = slightly blurrier mip level: calmer ground (no sparkling) on a lowered 3D resolution
	vec2 dfx = dFdx(uvf) * MIP_BIAS;
	vec2 dfy = dFdy(uvf) * MIP_BIAS;
	vec2 drx = dFdx(uvr) * MIP_BIAS;
	vec2 dry = dFdy(uvr) * MIP_BIAS;
	// derivatives are always taken here, in uniform control flow (never inside an if)
	vec2 uvs = vec2(lpos.x + lpos.z, lpos.y) * rock_scale;
	vec2 dsx = dFdx(uvs) * MIP_BIAS;
	vec2 dsy = dFdy(uvs) * MIP_BIAS;
	vec2 uvb = lpos.xz * beach_scale;
	vec2 dbx = dFdx(uvb) * MIP_BIAS;
	vec2 dby = dFdy(uvb) * MIP_BIAS;
	vec2 uvp = lpos.xz * path_scale;
	vec2 dpx = dFdx(uvp) * MIP_BIAS;
	vec2 dpy = dFdy(uvp) * MIP_BIAS;

	float wr = COLOR.r;
	float wp = COLOR.g;
	float wb = COLOR.b;
	float ws = COLOR.a;
	float wflat = clamp(1.0 - wp - wb - ws, 0.0, 1.0);   // how much ground is plain (forest floor / rock) here
	float wforest_any = clamp(1.0 - wr, 0.0, 1.0) * wflat; // forest floor visible at all?

	vec3 col = vec3(0.0);
	// ---- forest floor (the base layer: always needed unless rock/path/beach/snow cover it completely)
	vec3 forest = vec3(0.0);
	float cover = clamp(wr + wp + wb + ws, 0.0, 1.0);
	if (cover < 0.98) {
		forest = textureGrad(forest_tex, uvf, dfx, dfy).rgb;
		if (wforest_any > 0.05) {
			// a second, much larger copy breaks the visible repeating of the tile
			vec2 uvl = uvf * 0.17 + vec2(0.37, 0.61);
			forest *= mix(vec3(1.0), textureGrad(forest_tex, uvl, dfx * 0.17, dfy * 0.17).rgb * 1.8, 0.45);
		}
		forest *= mix(vec3(0.85, 0.92, 0.78), vec3(1.2, 1.28, 0.88), UV.y);
	}
	col = forest;

	// ---- rock (only where the mountain weight is there; the cliff side view only on steep ground)
	float steep = smoothstep(0.2, 0.5, 1.0 - sg_dir((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, vec3(0.0, 1.0, 0.0)).y);
	if (wr > EPS) {
		vec3 rock = textureGrad(rock_tex, uvr, drx, dry).rgb;
		if (steep > EPS) {
			rock = mix(rock, textureGrad(rock_tex, uvs, dsx, dsy).rgb, steep);
		}
		col = mix(col, rock, wr);
	}
	if (wb > EPS) {
		col = mix(col, textureGrad(beach_tex, uvb, dbx, dby).rgb, wb);
	}
	if (wp > EPS) {
		col = mix(col, textureGrad(path_tex, uvp, dpx, dpy).rgb, wp);
	}
	col = mix(col, vec3(0.95, 0.96, 1.0), ws);
	col *= mix(1.0, 0.55, UV.x);
	ALBEDO = sg_col(col, vec3(0.25), 4.0);   // glitch protection
	ROUGHNESS = mix(0.95, 0.6, ws);

	// ---- bump: forest floor and rock only (path and beach stay smooth), and only close to the camera
	float near_k = 1.0 - smoothstep(normal_distance, normal_distance + 25.0, vdist);
	if (near_k > 0.01 && wflat > EPS) {
		vec3 n_view = NORMAL;
		vec3 Nw = sg_dir((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz, vec3(0.0, 1.0, 0.0));
		// a wall that faces exactly along X made this vector zero -> normalize() = NaN -> a coloured streak on cliffs
		vec3 Tv = vec3(1.0, 0.0, 0.0) - Nw * Nw.x;
		if (dot(Tv, Tv) < 0.0001) {
			Tv = vec3(0.0, 0.0, 1.0) - Nw * Nw.z;
		}
		vec3 T = sg_dir(Tv, vec3(0.0, 0.0, 1.0));
		vec3 B = cross(Nw, T);
		vec3 nt = vec3(0.0, 0.0, 1.0);
		vec3 nf = vec3(0.0, 0.0, 1.0);
		vec3 nr = vec3(0.0, 0.0, 1.0);
		if (wr < 0.98) {
			nf = textureGrad(forest_nrm, uvf, dfx, dfy).xyz * 2.0 - 1.0;
		}
		if (wr > EPS) {
			nr = textureGrad(rock_nrm, uvr, drx, dry).xyz * 2.0 - 1.0;
		}
		nt = mix(nf, nr, wr);
		nt = nt * wflat + vec3(0.0, 0.0, 1.0) * (1.0 - wflat);
		nt.xy *= normal_strength * near_k;
		vec3 Nn = sg_dir(T * nt.x + B * nt.y + Nw * nt.z, Nw);
		NORMAL = sg_dir((VIEW_MATRIX * vec4(Nn, 0.0)).xyz, n_view);
	}
}
