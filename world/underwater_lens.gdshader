shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, depth_test_disabled, cull_disabled;
#include "res://world/shader_guard.gdshaderinc"
// Full-screen post effect for the player camera (driven by world/UnderwaterLens.gd). One quad, no textures of its own.
//   1. UNDER WATER : depth based murk (colours die with distance, red first), light fades with depth, gentle wobble, floating specks.
//   2. WATER FILM  : a thin veil of water that runs off the lens right after surfacing.
//
// IMPORTANT: the screen texture holds only the OPAQUE part of the scene (the sea and other transparent things are drawn after it).
// So this quad never replaces the picture wholesale: it outputs colour + ALPHA and is drawn last (render_priority 127),
// which leaves the sea / foam / rain that were already drawn visible underneath.
//   3. LENS DROPS  : real drops with refraction (upside-down mini image), dark rim, sky reflection, sun glint, sliding drops with trails.
//                    They shrink and vanish one by one (drying), jiggle / lurch when the camera shakes or turns, and get blown away by speed.

global uniform vec3 sky_sun_dir;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;

uniform float under = 0.0;                      // 0..1 the camera is under the water surface
uniform float cam_depth = 0.0;                  // metres under the surface
uniform float visibility = 14.0;                // metres you can see in this water (lake is murkier than the sea)
uniform vec3 water_col : source_color = vec3(0.03, 0.2, 0.26);
uniform float sun_light = 1.0;                  // 0.18 night .. 1 day (weather greys it)
uniform float wet = 0.0;                        // 0..1 how much water is left on the lens (drops disappear as it falls)
uniform float film = 0.0;                       // 0..1 sheet of water right after surfacing
uniform vec2 push = vec2(0.0);                  // inertia of the drops (screen uv units), opposite to the camera turn
uniform float shake = 0.0;                      // 0..1 camera shaking / speed
uniform float water_y = -1000.0;                // height of the water surface near the camera (-1000 = none)
uniform vec3 sky_tint : source_color = vec3(0.6, 0.75, 1.0);

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float h21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 h22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yxz + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Resting drops on a grid. x = mask, yz = normal (-1..1 inside the drop), w = drop radius in screen-height units.
vec4 still_drops(vec2 q, float scale, float seed, float cov, float rmin, float rmax, vec2 pv, float density) {
	vec2 g = q * scale;
	vec2 id = floor(g);
	vec2 f = fract(g);
	vec2 r = h22(id + seed * 17.13);
	float th = h21(id * 1.73 + seed * 3.7);                          // every drop dries at its own moment
	float life = smoothstep(th * 0.75, th * 0.75 + 0.25, cov) * step(h21(id * 2.31 + seed * 5.9), density);   // only some cells hold a drop
	float rad = mix(rmin, rmax, r.x * r.x) * life;                   // it shrinks before it is gone
	vec2 c = vec2(0.5) + (r - 0.5) * 0.3;
	vec2 sh = clamp(pv * scale * mix(0.5, 1.5, r.y), vec2(-0.08), vec2(0.08));   // inertia: big and small drops lurch differently
	vec2 jig = vec2(sin(TIME * 41.0 + id.x * 7.3), cos(TIME * 37.0 + id.y * 5.1)) * 0.015 * shake;
	vec2 d = f - c - sh - jig;
	d.y /= 1.0 + 0.30 * smoothstep(0.17, 0.27, rad);                  // heavy drops sag downwards
	float dist = length(d);
	float rr = max(rad, 0.0001);
	float m = (1.0 - smoothstep(rr * 0.9, rr, dist)) * step(0.02, rad);
	return vec4(m, d / rr, rad / scale);
}

// Drops that run down the glass and leave a thin wet trail behind them.
vec4 slide_drops(vec2 q, float cov, vec2 pv) {
	const float COLS = 9.0;
	float cid = floor(q.x * COLS);
	vec2 r = h22(vec2(cid, 3.0));
	float th = h21(vec2(cid, 11.0));
	float act = smoothstep(th * 0.7 + 0.05, th * 0.7 + 0.3, cov);
	float speed = mix(0.05, 0.16, r.y) * (0.4 + 0.9 * cov) * (1.0 + shake * 3.0);
	float period = 1.7;
	float s = fract((TIME * speed + r.x * 40.0) / period) * period - 0.25;   // head position, 0 = top of the screen
	s += 0.015 * sin(TIME * 2.3 + r.x * 30.0) + pv.y * 0.7;                  // stick / slip
	float xc = (cid + 0.2 + 0.6 * r.x) / COLS;
	float dx = q.x - xc - pv.x * 0.7 + 0.004 * sin(q.y * 38.0 + r.x * 20.0);
	float rh = mix(0.013, 0.026, r.y) * act;
	vec2 dh = vec2(dx, (q.y - s) * 0.78);
	float rr = max(rh, 0.0001);
	float mh = (1.0 - smoothstep(rr * 0.9, rr, length(dh))) * step(0.004, rh);
	float len = mix(0.22, 0.6, r.x);
	float above = s - q.y;
	float tmask = smoothstep(0.0, 0.02, above) * (1.0 - smoothstep(0.0, len, above));
	float tw = rh * 0.38 + 0.0008;
	float mt = (1.0 - smoothstep(tw * 0.5, tw, abs(dx))) * tmask * step(0.004, rh) * 0.55;
	if (mh >= mt) {
		return vec4(mh, dh / rr, rh);
	}
	return vec4(mt, vec2(dx / tw, 0.0) * 0.3, tw);
}

float specks(vec2 q, float scale, vec2 drift) {
	vec2 g = q * scale + drift;
	vec2 id = floor(g);
	vec2 f = fract(g);
	vec2 r = h22(id);
	float on = step(0.72, h21(id + 7.7));
	return on * (1.0 - smoothstep(0.0, 0.09, length(f - (0.2 + 0.6 * r))));
}

// layer c2/a2 over what is already in (c, a)
void over(inout vec3 c, inout float a, vec3 c2, float a2) {
	float oa = a2 + a * (1.0 - a2);
	c = (c2 * a2 + c * a * (1.0 - a2)) / max(oa, 0.0001);
	a = oa;
}

// The murky underwater look for one pixel. base = opaque scene colour there, duv = where to read depth.
// sv = how much of the water surface (seen from below) lies between the camera and that pixel (0..1).
void water_look(vec3 base, vec2 duv, vec2 qq, mat4 ip, mat4 iv, out vec3 uw, out float sv) {
	float dep = texture(depth_tex, duv).x;
	float dist = 400.0;                             // sky / nothing = infinitely far = fully murky
	if (dep > 0.0001) {
		vec4 vw = ip * vec4(duv * 2.0 - 1.0, dep, 1.0);
		dist = length(vw.xyz / vw.w);
	}
	dist = sg_f(dist, 400.0);
	vec4 vf = ip * vec4(duv * 2.0 - 1.0, 1.0, 1.0);
	float dir_y = sg_f((iv * vec4(sg_dir(vf.xyz / vf.w, vec3(0.0, 0.0, -1.0)), 0.0)).y, 0.0);
	float k = 1.0 / max(visibility, 1.0);
	float dd = max(cam_depth, 0.0);
	float lit = sun_light * mix(0.16, 1.0, exp(-dd * 0.08));
	vec3 fogc = water_col * lit * (1.0 + 1.3 * smoothstep(0.1, 1.0, dir_y) * exp(-dd * 0.12));
	vec3 tr = exp(-dist * k * vec3(2.4, 0.9, 0.7));              // red dies first, blue-green lasts
	uw = base * tr * vec3(0.8, 0.95, 1.0) * mix(0.55, 1.0, exp(-dd * 0.1));
	uw += fogc * (1.0 - exp(-dist * k * 1.3));
	uw *= 1.0 - 0.45 * smoothstep(0.0, 0.9, -dir_y) * clamp(dd * 0.12, 0.0, 1.0);   // deeper water below you is dark
	float sp = specks(qq, 26.0, vec2(0.0, TIME * 0.12)) + specks(qq + vec2(0.3), 48.0, vec2(TIME * 0.05, TIME * 0.2)) * 0.7;
	uw += vec3(0.8, 0.95, 1.0) * lit * 0.06 * sp;                // floating particles
	sv = 0.0;
	if (dir_y > 0.03 && dd > 0.02) {                             // looking up: the surface is in front of anything beyond it
		float sd = dd / dir_y;
		if (sd < dist) {
			sv = exp(-sd * k * 1.1);
		}
	}
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float aspect = VIEWPORT_SIZE.x / VIEWPORT_SIZE.y;
	vec2 q = vec2(uv.x * aspect, uv.y);
	float dry = 1.0 - under;                        // no drops while the lens is under water
	float cov = wet * dry;
	float fl = film * dry;

	vec3 oc = vec3(0.0);                            // what this quad lays OVER the picture (so the sea stays)
	float oa = 0.0;

	// ---------- under water ----------
	vec2 uv_s = uv;
	if (under > 0.002) {
		vec2 w = vec2(vnoise(q * 7.0 + vec2(TIME * 0.5, 0.0)), vnoise(q * 7.0 + vec2(13.0, -TIME * 0.45))) - 0.5;
		uv_s += w * 0.012 * under;
		vec3 uw;
		float sv;
		water_look(texture(screen_tex, uv_s).rgb, uv, q, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, uw, sv);
		// where the water surface lies in front, let what is already drawn (the sea seen from below) show through
		over(oc, oa, uw, under * (1.0 - 0.6 * sv));
	}

	// ---------- the sheet of water draining off the lens: a thin veil (the sea is not in the screen texture, so no refraction here) ----------
	if (fl > 0.002) {
		float thr = 1.0 - fl * 1.25;                // drains from the top, water gathers at the bottom
		float rag = (vnoise(vec2(q.x * 16.0, 3.0)) - 0.5) * 0.45 + (vnoise(q * 5.0) - 0.5) * 0.15;
		float film_m = smoothstep(thr - 0.04, thr + 0.04, uv.y + rag);
		float streak = 0.6 + 0.4 * vnoise(vec2(q.x * 28.0, q.y * 1.4 - TIME * 0.5));
		over(oc, oa, sky_tint * 0.6 + vec3(0.1), film_m * streak * (0.10 + 0.14 * fl));
	}

	// ---------- drops on the lens ----------
	if (cov > 0.002) {
		float cv = smoothstep(0.0, 1.0, cov);
		vec2 pv = vec2(push.x * aspect, push.y);
		vec4 a = still_drops(q, 40.0, 1.0, cv, 0.10, 0.18, pv, 0.10);                        // fine mist
		vec4 b = still_drops(q + vec2(0.31, 0.17), 11.0, 2.0, cv, 0.16, 0.34, pv, 0.32);     // medium drops
		vec4 c = still_drops(q + vec2(0.71, 0.53), 6.0, 3.0, cv, 0.14, 0.30, pv, 0.45);      // big drops
		vec4 s = slide_drops(q, cv, pv);                                               // running drops + trails
		float ma = a.x * 0.75;
		float mt = clamp(ma + b.x + c.x + s.x, 0.0, 1.0);
		if (mt > 0.003) {
			float ws = ma + b.x + c.x + s.x + 0.0001;
			vec2 nrm = (a.yz * ma + b.yz * b.x + c.yz * c.x + s.yz * s.x) / ws;
			float rad = (a.w * ma + b.w * b.x + c.w * c.x + s.w * s.x) / ws;
			vec2 rf = nrm * rad * 1.7;                                                  // a drop is a lens: the picture inside is upside down
			vec2 o = vec2(rf.x / aspect, rf.y);
			vec3 rc = vec3(texture(screen_tex, uv_s - o * 0.96).r, texture(screen_tex, uv_s - o).g, texture(screen_tex, uv_s - o * 1.05).b);
			float el = length(nrm);
			float nz = sqrt(max(1.0 - el * el, 0.0));
			vec3 n3 = normalize(vec3(nrm.x, -nrm.y, nz));                              // view space, y up
			vec3 sv3 = normalize((VIEW_MATRIX * vec4(sky_sun_dir, 0.0)).xyz);
			vec3 hv = normalize(sv3 + vec3(0.0, 0.0, 1.0));
			float sun_vis = smoothstep(-0.05, 0.2, sky_sun_dir.y);
			float spec = pow(max(dot(n3, hv), 0.0), 70.0) * sun_vis * sun_light * 2.2;     // sun glint
			float win = pow(max(dot(n3, normalize(vec3(-0.35, 0.65, 0.68))), 0.0), 40.0) * 0.35 * sun_light;   // soft sky reflection
			float fres = pow(1.0 - nz, 3.0);
			rc *= 1.0 - 0.38 * smoothstep(0.55, 1.0, el);                              // dark rim
			rc += sky_tint * fres * 0.30;                                              // sky mirrored on the edge
			rc += vec3(spec + win);
			rc *= 1.0 + 0.35 * smoothstep(0.1, 0.9, nrm.y) * (1.0 - el * 0.3);         // light focused at the bottom of the drop
			// pixels that look at the sea: the screen texture has no sea in it, so only the glints / rim are laid over it
			float covered = 0.0;
			if (water_y > -500.0) {
				float dp = texture(depth_tex, uv).x;
				vec4 vf = INV_PROJECTION_MATRIX * vec4(uv * 2.0 - 1.0, 1.0, 1.0);
				vec3 vdir = normalize(vf.xyz / vf.w);
				if (dp > 0.0001) {
					vec4 vw = INV_PROJECTION_MATRIX * vec4(uv * 2.0 - 1.0, dp, 1.0);
					vec3 wp = (INV_VIEW_MATRIX * vec4(vw.xyz / vw.w, 1.0)).xyz;
					covered = step(wp.y, water_y - 0.05);
				} else {
					covered = step((INV_VIEW_MATRIX * vec4(vdir, 0.0)).y, -0.002);        // nothing opaque below the horizon = open sea
				}
			}
			over(oc, oa, rc, mt * mix(0.92, 0.3, covered));
		}
	}

	// NaN-safe: "oa < 0.002" is false for NaN, so a NaN layer used to be drawn over the WHOLE screen as random colours
	if (!(oa >= 0.002)) {
		discard;
	}
	ALBEDO = sg_col(oc, vec3(0.0), 8.0);
	ALPHA = clamp(sg_f(oa, 0.0), 0.0, 1.0);
}
