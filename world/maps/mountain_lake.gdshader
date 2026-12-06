shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

// Water of the Mountain Forest map (lake + river), see world/maps/MountainForest.gd.
// No textures: the ripples are made from sines, so there is nothing to import.
// Lake AND river use the same sea waves (world/SeaWaves.gd, like world/sea_water.gdshader): vertex waves, crest foam, sun glitter.
//
//  edge_fade  1 = soften the two long edges (river ribbon, UV.x runs across the river), 0 = lake plane
//  use_uv     1 = ripples run along the river (UV.y), 0 = ripples follow the world position (lake)
//  flow       speed of the ripples along the river
//  river_waves 1 = river ribbon: wave size from vertex COLOR.r (0 at the banks / spring), fade-in from vertex COLOR.a

global uniform vec3 sky_sun_dir;   // direction TO the sun (world), set by world/DayNightCycle.gd

// section 2: bodies in the water (player, cars, NPCs, falling objects) from world/WaterEffects.gd
#include "res://world/water_fx.gdshaderinc"
#include "res://world/shader_guard.gdshaderinc"

uniform vec4 shallow_color : source_color = vec4(0.20, 0.68, 0.66, 1.0);   // same colours as world/sea_water.gdshader
uniform vec4 deep_color : source_color = vec4(0.015, 0.19, 0.33, 1.0);
uniform vec3 foam_color : source_color = vec3(0.96, 0.98, 1.0);
uniform vec3 sun_glint_color : source_color = vec3(1.0, 0.93, 0.78);
uniform vec3 horizon_color : source_color = vec3(0.5, 0.66, 0.88);
uniform float ripple_strength = 0.55;
uniform float whitecaps = 0.55;
uniform float mirror_boost = 1.0;
uniform float chop = 0.3;
uniform float weather_gray = 0.0;
uniform float foam_boost = 0.0;
uniform float fade_start = 500.0;
uniform float fade_end = 1400.0;
uniform float alpha_base : hint_range(0.0, 1.0) = 0.80;
uniform float wave_speed = 0.55;
uniform float wave_strength = 0.055;
uniform float edge_fade = 0.0;
uniform float use_uv = 0.0;
uniform float flow = 1.6;
uniform float foam_amount = 1.0;          // white caps on the wave crests + foam along the river banks (0 = off)
uniform float glitter_strength = 1.0;     // sun glitter (0 = off)

// ---- realism pass (section 1): the REAL water depth from the scene depth texture (lake bed, banks, rocks, anything standing in it)
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform float use_depth = 1.0;            // 1 = read the depth texture (real depth, shore foam where the water touches the ground), 0 = old ellipse guess
uniform float clarity = 1.0;              // how far you see into the water: > 1 clearer, < 1 murkier
uniform float shore_foam = 1.0;           // lapping foam lines where the water meets the ground (0 = off)

// ---- sea waves: the SAME four waves as the sea, a bit smaller. The swimmer (player/SwimController.gd via WaterQuery) feels the lake ones.
// Set by MountainForest.gd every second / frame.
uniform float lake_waves = 0.0;           // 1 = the lake plane (needs a subdivided plane), 0 = river ribbon
uniform float river_waves = 0.0;          // 1 = the river ribbon (5 vertices across, vertex colours)
uniform float river_amp_k = 0.6;          // river waves are this much of the lake waves
uniform vec2 lake_c = vec2(0.0);          // lake centre (x, z)  = MountainForest.LAKE_C
uniform vec2 lake_r = vec2(95.0, 65.0);   // lake radii          = MountainForest.LAKE_R
uniform float wave_time = 0.0;            // SeaWaves.time()
uniform float wave_period = 1024.0;       // SeaWaves.PERIOD
uniform float wave_amp = 0.1;             // SeaWaves.amplitude() * MountainForest.LAKE_WAVE_K
uniform float group_depth = 0.5;          // SeaWaves.group_depth()
uniform vec2 wind_dir = vec2(0.64, 0.77); // SeaWaves.wind_dir

const float GRAV = 9.81;
const vec4 WV[4] = vec4[4](vec4(0.0, 38.0, 0.40, 0.7), vec4(0.35, 23.0, 0.28, 2.1), vec4(-0.45, 14.0, 0.20, 4.0), vec4(0.80, 8.5, 0.12, 5.3));

float quant_w(float w) {
	float b = 6.2831853 / wave_period;
	return max(1.0, round(w / b)) * b;
}

float lake_wave_h(vec2 p, float t) {
	float base_angle = atan(wind_dir.y, wind_dir.x);
	float h = 0.0;
	for (int i = 0; i < 4; i++) {
		float a = base_angle + WV[i].x;
		vec2 d = vec2(cos(a), sin(a));
		float k = 6.2831853 / WV[i].y;
		h += WV[i].z * sin(k * dot(p, d) - quant_w(sqrt(GRAV * k)) * t + WV[i].w);
	}
	float k0 = 6.2831853 / WV[0].y;
	float kg = 6.2831853 / 180.0;
	float wg = quant_w(sqrt(GRAV * k0) * 0.45);
	float along = dot(p, wind_dir);
	float across = -p.x * wind_dir.y + p.y * wind_dir.x;
	float g = 0.5 + 0.5 * sin(kg * along - wg * t + 0.9 * sin(across * 0.013));
	g = g * g * (3.0 - 2.0 * g);
	return h * wave_amp * (1.0 - group_depth * (1.0 - g));
}

varying vec3 wpos;
varying float crest;
varying vec2 wslope;

void vertex() {
	crest = 0.0;
	wslope = vec2(0.0);
	float k = 0.0;
	vec3 w0 = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (lake_waves > 0.5) {
		float e = length((w0.xz - lake_c) / lake_r);
		k = 1.0 - smoothstep(0.55, 0.95, e);
	} else if (river_waves > 0.5) {
		k = COLOR.r * river_amp_k;
	}
	if (k > 0.0) {
		float h = lake_wave_h(w0.xz, wave_time);
		VERTEX.y += h * k;
		crest = clamp(h / max(wave_amp * 0.85, 0.0001), 0.0, 1.0) * clamp(k, 0.0, 1.0);
		float hx = lake_wave_h(w0.xz + vec2(1.0, 0.0), wave_time) - h;
		float hz = lake_wave_h(w0.xz + vec2(0.0, 1.0), wave_time) - h;
		wslope = vec2(hx, hz) * k;
	}
	// real 3D waves of the bodies in the lake (rings, ripples, wakes): the vertices are lifted (world/water_fx.gdshaderinc)
	if (lake_waves > 0.5 && fx_count + rg_count > 0) {
		VERTEX.y += wfx_eval(w0.xz, fx_time, false, fx_cell).x;
	}
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// ---- the fragment below is the SAME look as world/sea_water.gdshader (swell + ripples, Fresnel, sky mirror, sun path, white caps, haze).
// Only the water depth differs: the sea knows it from the city slab, the lake from its ellipse and the river from its banks.
float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

vec2 sea_wave(vec2 p, vec2 k, float amp, float speed, float t, float dist) {
	float lod = 1.0 - smoothstep(0.6, 2.4, length(k) * dist * 0.012);
	return k * (amp * lod * cos(dot(k, p) + t * speed));
}

vec2 swell_slope(vec2 p, float t, float dist) {
	p += 2.2 * vec2(sin(p.y * 0.11 + t * 0.21), cos(p.x * 0.09 - t * 0.17));
	vec2 g = vec2(0.0);
	g += sea_wave(p, vec2(0.31, 0.19), 0.50, 1.10, t, dist);
	g += sea_wave(p, vec2(-0.23, 0.41), 0.40, 1.35, t, dist);
	g += sea_wave(p, vec2(0.72, -0.55), 0.25, 1.90, t, dist);
	g += sea_wave(p, vec2(-1.10, -0.85), 0.15, 2.60, t, dist);
	g += sea_wave(p, vec2(1.70, 1.15), 0.085, 3.40, t, dist);
	g += sea_wave(p, vec2(-2.30, 2.10), 0.055, 4.30, t, dist);
	return g;
}

vec2 ripple_slope(vec2 p, float t, float dist) {
	float fade = 1.0 - smoothstep(25.0, 140.0, dist);
	if (fade <= 0.001) {
		return vec2(0.0);
	}
	vec2 q1 = p * 2.3 + vec2(t * 0.35, -t * 0.22);
	vec2 q2 = p * 5.1 + vec2(-t * 0.55, t * 0.41);
	float e = 0.12;
	float h1 = vnoise(q1);
	float h2 = vnoise(q2);
	vec2 g1 = vec2(vnoise(q1 + vec2(e, 0.0)) - h1, vnoise(q1 + vec2(0.0, e)) - h1) / e;
	vec2 g2 = vec2(vnoise(q2 + vec2(e, 0.0)) - h2, vnoise(q2 + vec2(0.0, e)) - h2) / e;
	return (g1 * 0.55 + g2 * 0.30) * fade;
}

void fragment() {
	vec2 p = wpos.xz;
	float t = TIME;
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	bool below = !FRONT_FACING;

	// water depth under this pixel (m): lake = deep in the middle, shallow towards the shore; river = deep in the middle of the ribbon
	float de = 3.0;
	float eg = 0.0;
	if (lake_waves > 0.5) {
		float e = length((p - lake_c) / lake_r);
		de = 0.4 + 6.0 * (1.0 - smoothstep(0.55, 1.05, e));
	} else if (river_waves > 0.5) {
		eg = abs(UV.x * 2.0 - 1.0);
		de = mix(2.6, 0.4, smoothstep(0.45, 1.0, eg));
	}

	// real depth (m of water under this pixel along the view ray): scene depth -> world position of the lake bed -> height under the surface
	if (use_depth > 0.5 && !below) {
		float draw = texture(depth_tex, SCREEN_UV).r;
		if (draw > 0.00001) {
			vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, draw, 1.0);
			vp.xyz /= vp.w;
			vec3 bed = (INV_VIEW_MATRIX * vec4(vp.xyz, 1.0)).xyz;
			de = clamp(wpos.y - bed.y, 0.0, 14.0);
		} else {
			de = 14.0;   // nothing under the pixel (far plane)
		}
	}

	vec3 sh = mix(shallow_color.rgb, vec3(0.28, 0.40, 0.40), weather_gray * 0.70);
	vec3 dp = mix(deep_color.rgb, vec3(0.045, 0.085, 0.11), weather_gray * 0.80);
	vec3 col = mix(sh, dp, smoothstep(0.3, 7.0, de));

	// foam: breaking crests, and the banks of the river
	float breakup = 0.6 + 0.4 * sin(p.x * 0.9 + t * 1.1) * sin(p.y * 1.1 - t * 0.8);
	float rel = crest;
	float foam = smoothstep(0.62, 0.98, rel) * (0.35 + 0.65 * breakup) * foam_amount;
	if (river_waves > 0.5) {
		float bank = smoothstep(0.62, 0.97, eg);
		float streak = 0.5 + 0.5 * sin(UV.y * 14.0 - t * flow * 2.2 + UV.x * 9.0);
		foam += bank * (0.30 + 0.45 * streak) * foam_amount;
	}
	// shore: a thin white line where the water touches the ground + lapping lines that drift towards the bank
	if (use_depth > 0.5 && !below) {
		float band = 1.0 - smoothstep(0.0, 0.6, de);
		float lap = 0.5 + 0.5 * sin(de * 13.0 - t * 1.5 + vnoise(p * 1.3) * 3.5);
		float lace = 0.55 + 0.45 * vnoise(p * 3.3 + vec2(t * 0.2, -t * 0.15));
		float touch = 1.0 - smoothstep(0.0, 0.07, de);
		foam += (band * (0.30 + 0.55 * lap) * lace + touch * 0.85) * shore_foam;
	}
	foam = clamp(foam, 0.0, 1.0);

	// normal: primary waves + swell + ripples (same as the sea)
	float calm = mix(0.35, 1.0, smoothstep(0.0, 3.0, de));
	// wind gusts: slow patches of rougher and calmer water travelling over the surface (breaks the uniform look)
	float gust = 0.55 + 0.9 * vnoise(p * 0.03 + vec2(t * 0.03, -t * 0.02));
	vec2 sl = wslope * 1.4 + swell_slope(p, t * wave_speed * 1.8, dist) * 0.2 * calm * (0.35 + 0.9 * chop) * mix(0.8, 1.25, gust - 0.55);
	vec2 rp = ripple_slope(p, t, dist) * ripple_strength * 0.10 * calm * gust;
	if (use_uv > 0.5) {
		rp += vec2(0.0, -0.02 * sin(UV.y * 40.0 - t * flow * 3.0));   // ripples run down the river
	}
	// section 3: circular waves, ripples round bodies and wakes (world/WaterEffects.gd)
	vec3 wfx = vec3(0.0);
	if (!below && dist < 160.0 && fx_count + rg_count > 0) {
		wfx = wfx_surface(p, fx_time);
		sl += wfx.xy;
	}
	float slope_len = length(sl);

	float cap_lo = mix(0.085, 0.04, foam_boost);
	float cap_noise = vnoise(p * 1.7 + vec2(t * 0.4, -t * 0.3));
	float caps = smoothstep(cap_lo, cap_lo + 0.075, slope_len) * smoothstep(0.35, 0.75, cap_noise) * whitecaps * (1.0 + foam_boost);
	caps *= smoothstep(1.5, 5.0, de) * (1.0 - smoothstep(60.0, 260.0, dist));
	foam = clamp(foam + caps * 0.75 + wfx.z, 0.0, 1.0);

	vec3 n_world = sg_dir(vec3(-(sl.x + rp.x), 1.0, -(sl.y + rp.y)), vec3(0.0, 1.0, 0.0));
	n_world = sg_dir(mix(n_world, vec3(0.0, 1.0, 0.0), foam * 0.8), vec3(0.0, 1.0, 0.0));
	vec3 nrm = sg_dir((VIEW_MATRIX * vec4(n_world, 0.0)).xyz, vec3(0.0, 0.0, 1.0));
	if (below) {
		nrm = -nrm;
	}
	NORMAL = nrm;

	// Fresnel (water F0 = 0.02)
	vec3 v_world = sg_dir(CAMERA_POSITION_WORLD - wpos, vec3(0.0, 1.0, 0.0));
	float ndv = clamp(dot(n_world, v_world), 0.0, 1.0);
	float fres = (0.02 + 0.98 * pow(1.0 - ndv, 5.0)) * (below ? 0.0 : 1.0);

	vec3 sd = sg_dir(sky_sun_dir, vec3(0.0, 1.0, 0.0));
	float sun_up = smoothstep(-0.05, 0.25, sd.y);
	float sss = pow(clamp(dot(-v_world, sd) * 0.5 + 0.5, 0.0, 1.0), 3.0) * smoothstep(0.03, 0.14, slope_len) * sun_up;
	col += sh * sss * 0.35 * (1.0 - foam) * smoothstep(1.0, 6.0, de) * (1.0 - weather_gray * 0.6);

	// sky colour mirrored at grazing angles (follows the day / night through horizon_color)
	vec3 sky_col = mix(horizon_color * 1.05, horizon_color * vec3(0.55, 0.72, 1.1), clamp(ndv * 1.4, 0.0, 1.0));
	col = mix(col, sky_col, clamp(fres * 0.65 * mirror_boost, 0.0, 0.85) * (1.0 - foam));

	float alpha = mix(0.35, 0.96, smoothstep(0.0, 2.0 * clarity, de));
	if (use_depth > 0.5 && !below) {
		alpha *= smoothstep(0.0, 0.18, de);   // soft edge: no hard line where the surface cuts the ground
	}
	alpha = max(alpha, foam * 0.9);
	alpha = clamp(alpha + fres * mirror_boost * 0.9, 0.0, 1.0);
	if (below) {
		alpha *= 0.6;
	}

	// sun glitter path
	vec3 r_world = reflect(-v_world, n_world);
	float rs = max(dot(r_world, sd), 0.0) * step(0.0, r_world.y);
	float lobe = pow(rs, 160.0) * 0.55 + pow(rs, 1800.0) * 4.0;
	float spark = 0.55 + 0.45 * vnoise(p * 2.6 + vec2(t * 0.9, t * 0.6));
	float clear_sky = (1.0 - weather_gray * 0.85) * (below ? 0.0 : 1.0);
	vec3 glitter = sun_glint_color * lobe * spark * sun_up * glitter_strength * (1.0 - foam) * clear_sky;
	alpha = max(alpha, clamp(lobe * 1.5 * sun_up * glitter_strength * clear_sky, 0.0, 1.0));

	ALBEDO = mix(col, foam_color, foam);
	if (fx_debug > 0.5) {
		ALBEDO = mix(ALBEDO, vec3(1.0, 0.1, 0.1), wfx_debug_mask(p) * 0.8);
	}
	ROUGHNESS = mix(0.22, 0.9, foam) * 0.18 + mix(0.04, 0.9, foam) * 0.82;
	SPECULAR = 0.5 + 0.5 * mirror_boost;
	METALLIC = 0.0;

	// haze + melt into the horizon colour far away
	float haze = (1.0 - exp(-dist * 0.00045)) * 0.30;
	float f = smoothstep(fade_start, fade_end, dist);
	ALBEDO *= (1.0 - f);
	EMISSION = glitter * (1.0 - f) + horizon_color * (haze * (1.0 - f) * 0.5 + f);

	// river: soft banks and a fade-in at the spring (as before); lake: unchanged
	float edge = smoothstep(0.0, 0.18, UV.x) * smoothstep(1.0, 0.82, UV.x);
	alpha *= mix(1.0, edge, edge_fade) * clamp(alpha_base / 0.8, 0.0, 1.2);
	if (river_waves > 0.5) {
		alpha *= COLOR.a;
	}
	ALPHA = mix(clamp(alpha, 0.0, 1.0), 1.0, f);
	// glitch protection: no NaN / inf colour or alpha leaves this shader
	ALBEDO = sg_col(ALBEDO, vec3(0.0), 4.0);
	EMISSION = sg_col(EMISSION, horizon_color, 16.0);
	ALPHA = clamp(sg_f(ALPHA, 1.0), 0.0, 1.0);
}
