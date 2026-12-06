// Bodies that are in the water, sent by world/WaterEffects.gd. Included by the lake / river / sea shaders.
// SECTION 2 = the data of the bodies, SECTION 3 = the waves made from it (real 3D: the vertices are lifted, the normals + foam are added per pixel).
//
//   fx_a[i] = (x, z, radius m, immersion 0..1)
//   fx_b[i] = (dir.x, dir.z, horizontal speed m/s, depth m)
//   fx_c[i] = (entry impact m/s, seconds since it entered, kind id 0 object 1 person 2 car 3 heli 4 npc, body id)
//   rg_a[i] = (x, z, age s, power 0..1.5)     one circular wave (an entry, or a ring a moving body left behind and that keeps spreading)
//   rg_b[i] = (size m = radius of the body, fade rate 1/s, 0, 0)
//
// WFX_MAX / WRG_MAX must match WaterEffects.SLOTS_HARD_MAX / RING_MAX. WaterEffects.height_at() is the same formula on the CPU:
// keep the two in step (swimmers float on it).

#define WFX_MAX 16
#define WRG_MAX 24

uniform int fx_count = 0;
uniform vec4 fx_a[16];
uniform vec4 fx_b[16];
uniform vec4 fx_c[16];
uniform int rg_count = 0;
uniform vec4 rg_a[24];
uniform vec4 rg_b[24];
uniform float fx_time = 0.0;       // WaterEffects clock (s, wraps every 600 s)
uniform float fx_cell = 2.0;       // distance between two vertices of this water mesh (m): waves shorter than ~2 cells are left to the normals
uniform float fx_debug = 0.0;      // 1 = paint a red disc where every effect is (WaterEffects.debug), only to check the data

const float WFX_TAU = 6.2831853;

// how much of a wave of wavelength `wl` the mesh can show (1 = all, 0 = nothing); cell <= 0 means "per pixel": everything
float wfx_lod(float cell, float wl) {
	if (cell <= 0.0) {
		return 1.0;
	}
	return 1.0 - smoothstep(0.22, 0.48, cell / wl);
}

// (height m, foam 0..1) of all the circular waves, the ripples round every body and the wakes behind the moving ones, at world xz `p`.
vec2 wfx_eval(vec2 p, float t, bool want_foam, float cell) {
	float h = 0.0;
	float foam = 0.0;
	// ---- circular waves: a wave packet running outwards, widening and fading
	for (int i = 0; i < WRG_MAX; i++) {
		if (i >= rg_count) {
			break;
		}
		vec4 a = rg_a[i];
		float size = max(rg_b[i].x, 0.2);
		float d = length(p - a.xy);
		float wl = 1.2 + 0.9 * size;
		float front = size * 0.8 + (1.8 + 0.5 * size) * a.z;
		float x = d - front;
		float w = wl * (1.1 + 0.12 * a.z);
		if (abs(x) < w * 3.0) {
			float env = exp(-a.z * rg_b[i].y) * smoothstep(0.0, 0.06, a.z);
			float amp = 0.18 * a.w * env / sqrt(1.0 + front * 0.8);
			h += amp * cos(WFX_TAU / wl * x) * exp(-x * x / (2.0 * w * w)) * wfx_lod(cell, wl);
			if (want_foam) {
				float fw = 0.3 * wl;
				foam += exp(-x * x / (2.0 * fw * fw)) * a.w * exp(-a.z * rg_b[i].y * 2.4) * 0.9;
			}
		}
	}
	// ---- every body in the water: ripples round it + the V wake behind it when it moves
	for (int j = 0; j < WFX_MAX; j++) {
		if (j >= fx_count) {
			break;
		}
		vec4 fa = fx_a[j];
		vec4 fb = fx_b[j];
		vec2 q = p - fa.xy;
		float r = fa.z;
		float d = length(q);
		if (d > 30.0 + 10.0 * r) {
			continue;
		}
		float spd = fb.z;
		float act = max(clamp(spd / 4.0, 0.0, 1.5), 0.15) * (0.35 + 0.65 * fa.w);
		float wl = 1.0 + 0.8 * r;
		float k = WFX_TAU / wl;
		float out_d = max(d - r, 0.0);
		h += 0.08 * (0.5 + r) * act * sin(k * d - k * 1.5 * t) * exp(-out_d / (2.0 + 1.5 * r)) * smoothstep(r * 0.6, r * 1.1, d) * wfx_lod(cell, wl);
		if (want_foam) {
			float lw = 0.2 + 0.12 * r;
			float ring = (d - r) / lw;
			foam += exp(-ring * ring) * fa.w * clamp(0.15 + spd * 0.25, 0.0, 1.0) * 0.8;
		}
		if (spd > 0.7) {
			vec2 dir = fb.xy;
			float behind = -dot(q, dir);
			float across = dot(q, vec2(-dir.y, dir.x));
			if (behind > 0.3 * r && behind < 25.0 + 8.0 * r) {
				float arm = 0.30 * behind + 0.7 * r;
				float v = abs(across) - arm;
				float sw = 0.45 + 0.07 * behind;
				float fade = exp(-behind / (9.0 + 5.0 * r)) * smoothstep(0.7, 3.0, spd) * fa.w;
				float amp = 0.12 * (0.5 + r) * min(spd / 6.0, 1.6);
				float swl = (0.6 + 0.4 * r) * 2.86;
				float stripes = 0.55 + 0.45 * cos(behind * 2.2 / (0.6 + 0.4 * r));
				float lod = wfx_lod(cell, min(swl, sw * 4.0));
				h += amp * fade * stripes * exp(-v * v / (sw * sw)) * lod;
				h -= 0.4 * amp * fade * exp(-across * across / (r * r + 0.2)) * wfx_lod(cell, (r + 0.5) * 4.0);
				if (want_foam) {
					float cw = 0.2 * r + 0.04 * behind + 0.1;
					float strip = exp(-across * across / (cw * cw));
					float arms = exp(-v * v / (0.15 * 0.15 + 0.01 * behind)) * 0.6;
					float brk = 0.65 + 0.35 * sin(behind * 4.0 + across * 9.0);
					foam += (strip + arms) * fade * brk;
				}
			}
		}
	}
	return vec2(h, foam);
}

// vec3(slope.x, slope.y, foam): add the slope to the water slope, the foam to the foam. Zero when nothing is in the water.
vec3 wfx_surface(vec2 p, float t) {
	if (fx_count + rg_count == 0) {
		return vec3(0.0);
	}
	vec2 c = wfx_eval(p, t, true, 0.0);
	float e = 0.06;
	float hx = wfx_eval(p + vec2(e, 0.0), t, false, 0.0).x;
	float hz = wfx_eval(p + vec2(0.0, e), t, false, 0.0).x;
	return vec3((hx - c.x) / e, (hz - c.x) / e, clamp(c.y, 0.0, 1.0));
}

// 1 inside the footprint of any effect (soft edge), 0 elsewhere
float wfx_debug_mask(vec2 p) {
	float m = 0.0;
	for (int i = 0; i < WFX_MAX; i++) {
		if (i >= fx_count) {
			break;
		}
		float r = max(fx_a[i].z, 0.3);
		m = max(m, 1.0 - smoothstep(r * 0.7, r, length(p - fx_a[i].xy)));
	}
	return m;
}
