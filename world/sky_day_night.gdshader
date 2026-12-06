shader_type sky;
// Realistic day / night sky: Rayleigh-style gradient (deep zenith, pale hazy horizon), scattering phase (the sky is
// darkest 90 degrees away from the sun), a Mie aureole around the sun, a sunrise / sunset band that sits on the sun's
// side of the horizon (plus the pink "belt of Venus" opposite it), sun-lit clouds, a textured moon, magnitude-graded
// stars and a faint Milky Way. Driven by world/DayNightCycle.gd.
//
// Performance: the clouds use few noise octaves. The things that change every
// frame (sun / moon direction, cloud time) are GLOBAL uniforms (project.godot [shader_globals]); changing them does not
// force the sky's radiance map (the ambient light) to be rebuilt. Only the slowly changing palette uses normal uniforms.

global uniform vec3 sky_sun_dir;
global uniform vec3 sky_moon_dir;
global uniform float sky_cloud_time;

// Every texture read in this sky uses an explicit mip level (textureLod). The cloud code reads textures inside branches (early return when there is no
// cloud, the dir.y > 0.01 test): there the automatic mip level has no valid derivatives, and on phone GPUs (Mali) that gave single-frame
// GREEN / garbage flashes across the sky. A fixed level has no such dependency (the cloud noise is soft, so one level of blur costs nothing).
const float SKY_LOD = 1.0;

uniform vec3 top_color : source_color = vec3(0.08, 0.25, 0.60);
uniform vec3 horizon_color : source_color = vec3(0.55, 0.70, 0.86);
uniform vec3 ground_color : source_color = vec3(0.20, 0.24, 0.20);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.85);
uniform vec3 glow_color : source_color = vec3(1.0, 0.45, 0.18);
uniform float sun_strength = 1.0;
uniform float night_k = 0.0;
uniform float dusk_k = 0.0;
uniform float cloud_cover = 0.30;
uniform float overcast = 0.0;
uniform float cloud_lite = 0.0; // 1 = weak phones: only the low cloud layer (about half the sky cost)
uniform float moon_illum = 1.0; // 0 = new moon, 1 = full moon (halo strength)
uniform vec3 cloud_light : source_color = vec3(0.92, 0.93, 0.95);
uniform vec3 cloud_dark : source_color = vec3(0.50, 0.55, 0.65);
uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D skyline_tex : filter_linear, repeat_enable; // 256 x 1: R = angle of the roofline above the horizon (0..1 = 0..1.2 rad), G = how near the buildings are (1 = near). Built from the city layout by DayNightCycle.gd
uniform float fx_quality = 2.0;  // 0 low, 1 medium, 2 high (graphics setting "sky_fx"): high clouds, sun glint in the reflection map
uniform float skyline_on = 0.0;  // 1 = the city skyline is reflected in the ambient / reflection map (never drawn in the visible sky: the real buildings are there)
uniform sampler2D puff_tex : filter_linear_mipmap, repeat_enable; // cellular noise: distance to the nearest cell centre = round cauliflower billows

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

vec2 wind_detail() {
	return vec2(sky_cloud_time * 0.020, -sky_cloud_time * 0.008); // the billows move faster than the big shapes: the clouds seem to boil
}

const mat2 ROT = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));

// fractal noise; every octave is rotated so the clouds do not line up with the grid
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		v += a * noise2(p);
		p = ROT * p * 2.03 + vec2(17.0, 3.0);
		a *= 0.5;
	}
	return v / 0.875;
}

// 4 octaves: the main cloud shape (cauliflower-like billows)
float fbm5(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise2(p);
		p = ROT * p * 2.07 + vec2(11.0, 5.0);
		a *= 0.5;
	}
	return v / 0.9375;
}

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

// Clouds come from ONE seamless noise texture (made in DayNightCycle.gd) sampled at three scales: a few texture fetches
// instead of dozens of procedural noise calls, so the sky stays cheap on phones.
// Height of the cloud's billows (0..1): every cell of the cellular noise becomes a round dome, like the puffs of a cumulus.
float puff_h(vec2 p) {
	float r = textureLod(puff_tex, p * 0.75 + wind_detail() * 0.4, SKY_LOD).r;
	return 1.0 - smoothstep(0.04, 0.80, r);
}

// Cloud height field made ONLY of smooth noise (no cellular cells, no creases): the edges fade softly like a gradient and
// there are no thin lines. A very slow "cluster" term decides WHERE clouds gather (a big group here, clear sky there).
float chf(vec2 p, float detail) {
	float h = textureLod(cloud_tex, p * 0.22, SKY_LOD).r;
	h += (textureLod(cloud_tex, p * 0.70 + 0.31, SKY_LOD).r - 0.5) * 0.40;    // billows
	h += (textureLod(cloud_tex, p * 0.055 + 0.77, SKY_LOD).r - 0.5) * 1.10;   // clusters / clear gaps
	if (detail > 0.5) {
		h += (textureLod(cloud_tex, p * 1.9 + 0.70 - wind_detail(), SKY_LOD).r - 0.5) * 0.16; // soft fluffy edge
	}
	return h;
}

// threshold: fewer clouds than before; overcast pulls it down to a full grey ceiling
float cthr(float cover) {
	return mix(0.74, 0.50, cover);
}

vec4 cloud_layer(vec3 dir, vec3 sdir, float off, float scale, float stretch, float seed, float cov_mul, float alpha_mul, float rich) {
	float hgt = dir.y;
	vec2 uv = dir.xz / (hgt + off); // a large offset keeps the clouds from being squeezed into lines near the horizon
	vec2 wind = vec2(sky_cloud_time * 0.0100, sky_cloud_time * 0.0040) * (1.0 + 0.5 * seed);
	vec2 p = (ROT * uv) * vec2(scale * stretch, scale / stretch) + wind + seed * vec2(7.3, 3.1);
	p += (vec2(textureLod(cloud_tex, p * 0.30 + 0.17, SKY_LOD).r, textureLod(cloud_tex, p * 0.30 + 0.61, SKY_LOD).r) - 0.5) * 0.20;
	float t = mix(cthr(cloud_cover * cov_mul), 0.20, overcast);

	// weak phones (cloud_lite): no extra "fluffy edge" fetch and only one shading sample below (about a quarter fewer texture reads per pixel)
	float hf = chf(p, (cloud_lite < 0.5) ? rich : 0.0);
	float dens = smoothstep(t, t + 0.30, hf); // wide ramp = soft gradient edge
	float horizon_fade = smoothstep(0.09, 0.40, hgt); // clouds die out well above the horizon: near it the projection stretches them into long coloured streaks / wedges
	if (dens < 0.004 || horizon_fade < 0.003) {
		return vec4(cloud_light, 0.0);
	}

	vec2 sl = normalize(sdir.xz + vec2(0.0001)) * mix(0.16, 0.06, clamp(sdir.y, 0.0, 1.0));
	float h1 = chf(p + sl * 0.7, 0.0);
	float slope = hf - h1;
	float od = smoothstep(t, t + 0.40, h1);
	if (rich > 0.5 && cloud_lite < 0.5) {
		float h2 = chf(p + sl * 1.8, 0.0);
		slope = hf - (h1 + h2) * 0.5;
		od += smoothstep(t, t + 0.40, h2);
	} else {
		od *= 2.0;
	}
	float core = smoothstep(t + 0.05, t + 0.55, hf);
	float sun_up = clamp(sdir.y * 2.5 + 0.25, 0.2, 1.0);

	// white lit tops, flat grey-blue bottoms (thick = darker), soft transitions
	float lit = clamp(0.80 + slope * 4.0 - od * 0.20 - core * 0.34, 0.0, 1.0);
	lit = mix(lit, 1.0, (1.0 - core) * 0.45);
	lit *= sun_up;

	vec3 lit_col = cloud_light * mix(vec3(1.0), sun_color, 0.4) * 1.08;
	vec3 shade_col = cloud_dark * vec3(0.90, 0.95, 1.04);
	shade_col = mix(shade_col, lit_col, (1.0 - rich) * 0.50);
	vec3 ccol = mix(shade_col, lit_col, smoothstep(0.0, 1.0, lit));
	ccol = mix(ccol, ccol * (0.72 + 0.50 * textureLod(cloud_tex, p * 0.5 + 0.37, SKY_LOD).r * 1.6), overcast);
	float sd = max(dot(normalize(dir), sdir), 0.0);
	ccol += sun_color * pow(sd, 8.0) * (1.0 - core) * dens * 0.5 * sun_strength * (1.0 - overcast);

	float az = clamp(dot(normalize(dir.xz + vec2(0.0001)), normalize(sdir.xz + vec2(0.0001))) * 0.5 + 0.5, 0.0, 1.0);
	float low = 1.0 - smoothstep(0.0, 0.55, hgt);
	ccol = mix(ccol, glow_color * (0.55 + 0.45 * lit), clamp(dusk_k * low * pow(az, 2.0) * 0.55, 0.0, 0.55) * (1.0 - overcast * 0.5));

	float far = 1.0 - smoothstep(0.04, 0.40, hgt);
	ccol = mix(ccol, horizon_color, far * 0.70);

	float alpha = smoothstep(0.0, 0.65, dens) * mix(0.96, 0.99, overcast) * alpha_mul;
	return vec4(ccol, alpha * horizon_fade);
}

// High, thin, stretched cirrus streaks behind the main clouds (one texture fetch pair; medium / high quality only). They catch the sunset colours.
vec4 cirrus(vec3 dir, vec3 sdir) {
	float hgt = dir.y;
	if (hgt < 0.10) {
		return vec4(0.0);
	}
	vec2 uv = dir.xz / (hgt + 1.15);
	vec2 p = (ROT * uv) * vec2(0.55, 2.6) + vec2(sky_cloud_time * 0.0035, sky_cloud_time * 0.0008);
	float h = textureLod(cloud_tex, p * 0.5 + 0.21, SKY_LOD).r * 0.62 + textureLod(cloud_tex, p * 1.6 + 0.47, SKY_LOD).r * 0.38;
	float dens = smoothstep(0.50, 0.80, h) * smoothstep(0.10, 0.42, hgt) * (1.0 - overcast);
	float az = clamp(dot(normalize(dir.xz + vec2(0.0001)), normalize(sdir.xz + vec2(0.0001))) * 0.5 + 0.5, 0.0, 1.0);
	vec3 c = mix(cloud_light, glow_color * 1.15, clamp(dusk_k * pow(az, 2.0) * 0.75, 0.0, 0.8));
	return vec4(c, dens * 0.50);
}

// ---- glitch protection (same helpers as world/shader_guard.gdshaderinc, inlined because DayNightCycle.gd builds this Shader from its source text) ----
// A NaN / inf colour in the sky is drawn as flat green / pink patches, and because the sky also feeds the radiance map (the ambient
// light of every map) the patches then appear on the ground, the trees and the water too. Every comparison with NaN is false, so
// these checks also work where the driver optimises isnan() away.
vec3 sg_dir(vec3 v, vec3 fallback) {
	float l2 = dot(v, v);
	if (l2 > 1e-10 && l2 < 1e18) {
		return v * inversesqrt(l2);
	}
	return fallback;
}

vec3 sg_col(vec3 c, vec3 fallback, float hi) {
	bool ok = c.r > -1e18 && c.r < 1e18 && c.g > -1e18 && c.g < 1e18 && c.b > -1e18 && c.b < 1e18;
	if (!ok) {
		return fallback;
	}
	return clamp(c, vec3(0.0), vec3(hi));
}

void sky() {
	vec3 dir = sg_dir(EYEDIR, vec3(0.0, 1.0, 0.0));
	vec3 sdir = sg_dir(sky_sun_dir, vec3(0.0, 1.0, 0.0));

	vec3 mdir = sg_dir(sky_moon_dir, vec3(0.0, -1.0, 0.0));
	float h = dir.y;
	float mu = dot(dir, sdir);
	float hc = clamp(h, 0.0, 1.0);
	float sun_vis = 1.0 - smoothstep(0.15, 0.55, overcast); // rain / overcast: no sun disc, no aureole

	// Rayleigh-like gradient: deep zenith, pale horizon
	float t = pow(1.0 - hc, 2.8); // a wide pale, hazy band: the deep blue stays high up instead of covering the whole sky
	vec3 col = mix(top_color, horizon_color, t);

	// scattering phase: brighter toward and away from the sun, darkest 90 degrees from it
	float phase = 0.86 + 0.28 * mu * mu;
	col *= mix(phase, 1.0, night_k);

	// Mie aureole around the sun (Henyey-Greenstein)
	float g = 0.78;
	float hg = (1.0 - g * g) / pow(max(1.0 + g * g - 2.0 * g * mu, 0.001), 1.5);
	col += sun_color * hg * 0.010 * sun_strength * sun_vis * smoothstep(-0.12, 0.05, h + 0.05);

	// sunrise / sunset band, strongest on the sun's side of the horizon, a faint pink belt on the opposite side
	vec2 hd = normalize(dir.xz + vec2(0.0001));
	vec2 sd2 = normalize(sdir.xz + vec2(0.0001));
	float az = clamp(dot(hd, sd2) * 0.5 + 0.5, 0.0, 1.0); // 1 toward the sun, 0 away from it
	float band = exp(-pow(max(h, 0.0) / 0.22, 1.5));
	float sun_side = 0.12 + 0.88 * pow(az, 3.0);
	float belt = pow(1.0 - az, 3.0) * exp(-pow(max(h, 0.0) / 0.14, 1.5));
	// two-tone twilight: orange-gold right at the horizon, rose / magenta higher up, then the blue (like a real sunset)
	vec3 glow_hi = mix(glow_color, vec3(0.78, 0.38, 0.52), 0.55);
	float band_hi = exp(-pow(max(h, 0.0) / 0.42, 1.3));
	col = mix(col, glow_hi, clamp(dusk_k * band_hi * sun_side * 0.38, 0.0, 0.45) * (1.0 - overcast * 0.6));
	col = mix(col, glow_color, clamp(dusk_k * band * sun_side * 0.80, 0.0, 0.85) * (1.0 - overcast * 0.6));
	col = mix(col, vec3(0.62, 0.42, 0.55), dusk_k * belt * 0.22 * (1.0 - overcast));

	if (h < 0.0) {
		col = mix(horizon_color, ground_color, smoothstep(0.0, 0.35, -h));
	}

	// city skyline: only in the radiance map (what the car paint / glass reflects and what lights the surroundings). The visible sky
	// does not get it: the real buildings stand there. It is a baked picture of the city's roofline, so a car shows buildings in its
	// body even where there are none around it.
	if (AT_CUBEMAP_PASS && skyline_on > 0.5 && h > -0.12) {
		float saz = atan(dir.z, dir.x) / 6.2831853 + 0.5;
		vec4 sk = textureLod(skyline_tex, vec2(saz, 0.5), 0.0);
		float top_ang = sk.r * 1.2;
		float elev = asin(clamp(dir.y, -1.0, 1.0));
		float bm = (1.0 - smoothstep(top_ang - 0.025, top_ang + 0.012, elev)) * step(0.004, sk.r) * smoothstep(-0.12, -0.02, h);
		// walls: the sun-facing side is bright glass / concrete, the other side is in shade; far buildings fade into the haze
		vec2 wall_n = -normalize(dir.xz + vec2(0.0001));
		float facing = clamp(dot(wall_n, normalize(sdir.xz + vec2(0.0001))) * 0.5 + 0.5, 0.0, 1.0);
		float sun_up_k = smoothstep(-0.05, 0.25, sdir.y);
		vec3 base_b = mix(vec3(0.20, 0.23, 0.28), vec3(0.34, 0.37, 0.42), hash21(vec2(floor(saz * 256.0), 3.0)));
		vec3 lit_b = base_b * (0.30 + 1.15 * facing * sun_up_k) * mix(vec3(1.0), sun_color, 0.55 * sun_up_k);
		lit_b = mix(lit_b, horizon_color * 0.8, (1.0 - sk.g) * 0.55);
		lit_b *= mix(1.0, 0.55, smoothstep(0.0, 0.9, elev / max(top_ang, 0.02)) * 0.6);   // a little darker toward the roof
		float win = step(0.55, fract(elev * 70.0)) * step(0.45, fract(saz * 1400.0));    // window grid
		lit_b += vec3(1.0, 0.78, 0.45) * win * night_k * 0.35 * hash21(floor(vec2(saz * 1400.0, elev * 70.0)));
		lit_b += vec3(0.9, 0.95, 1.0) * win * sun_up_k * facing * 0.10;                    // sun glinting on the glass
		col = mix(col, lit_b, bm * 0.92);
	}

	// stars: three layers (a few bright ones, many medium, lots of faint ones) with different colours and twinkling.
	// Only in the visible pass (not in the radiance cube used for lighting): cheaper, and clouds drawn later hide them.
	if (!AT_CUBEMAP_PASS && h > 0.0 && night_k > 0.01) {
		float svis = night_k * smoothstep(0.0, 0.16, h) * (1.0 - overcast);
		vec3 stars = vec3(0.0);
		for (int layer = 0; layer < 3; layer++) {
			float fl = float(layer);
			vec3 p = dir * (90.0 + fl * 80.0) + fl * 19.7;
			vec3 ip = floor(p);
			float r = hash31(ip + fl * 3.1);
			float chance = 0.040 - fl * 0.010;           // layer 0 is the sparsest
			if (r < chance) {
				vec3 spos = vec3(hash31(ip + 1.7), hash31(ip + 5.3), hash31(ip + 9.1)) * 0.5 + 0.25;
				float d = length(fract(p) - spos);
				float k = r / chance;                       // 0..1, random per star
				float size = 0.13 + 0.12 * k;
				float core = 1.0 - smoothstep(0.0, size, d);
				float bright = (0.30 + 1.9 * pow(1.0 - k, 4.0)) * (1.0 - fl * 0.22);
				float tw = 0.78 + 0.22 * sin(sky_cloud_time * (1.5 + 3.0 * k) + k * 80.0);
				vec3 tint = mix(vec3(1.0, 0.80, 0.62), vec3(0.72, 0.82, 1.0), fract(k * 7.31));
				stars += tint * core * core * bright * tw;
			}
		}
		col += stars * svis * 1.5;
		// faint Milky Way band
		float b = abs(dot(dir, normalize(vec3(0.32, 0.78, 0.53))));
		float mw = exp(-b * b * 34.0) * (0.35 + 0.65 * noise2(dir.xz * 9.0 / (h + 0.4) + vec2(4.0, 1.0)));
		col += vec3(0.42, 0.48, 0.65) * mw * 0.09 * svis;
	}

	// the sun itself in the radiance map (small and bright): glossy paint and glass reflect a real glint of the sun. Medium / high quality only.
	if (AT_CUBEMAP_PASS && fx_quality > 0.5) {
		float sr_c = acos(clamp(mu, -1.0, 1.0));
		float glint = exp(-sr_c * 70.0) * 5.0 + exp(-sr_c * 14.0) * 0.5;
		col += sun_color * glint * sun_strength * sun_vis * smoothstep(-0.02, 0.04, h) * (1.0 - overcast);
	}

	// hard discs only in the visible sky (not in the radiance cube used for lighting)
	if (!AT_CUBEMAP_PASS) {
		// the sun: a small, very bright disc with limb darkening, a tight bloom and a wide soft halo (the glow is what the eye sees
		// as the sun's size). The colour goes up to 32 (HDR) so the film tone mapper / glow burn it out to pure white in the middle.
		float sr = acos(clamp(mu, -1.0, 1.0));              // angular distance from the sun's centre (radians)
		float SUN_R = 0.0085;                                // ~0.5 degree radius (a real sun is 0.27, a little bigger reads better on a phone)
		float inside = 1.0 - smoothstep(SUN_R * 0.88, SUN_R, sr);
		float limb = sqrt(max(1.0 - (sr / SUN_R) * (sr / SUN_R), 0.0));
		vec3 sun_disc = mix(sun_color, vec3(1.0, 0.97, 0.90), 0.55) * 26.0 * (0.55 + 0.45 * limb);
		float horizon_vis = sun_strength * smoothstep(-0.03, 0.02, h + 0.02) * sun_vis;
		float bloom = exp(-sr * 38.0) * 0.55 + exp(-sr * 9.0) * 0.16 + exp(-sr * 2.6) * 0.035;
		col += sun_color * bloom * horizon_vis * (1.0 + 0.8 * dusk_k);
		col = mix(col, sun_disc, inside * horizon_vis * step(-0.02, h));

		float md = dot(dir, mdir);
		// moon: soft halo (follows the lit fraction) + a disc with maria and craters; the lit part is the side that faces
		// the sun, so the phase (new / crescent / quarter / gibbous / full) comes from the angle between sun and moon.
		col += vec3(0.50, 0.58, 0.85) * pow(max(md, 0.0), 120.0) * 0.16 * moon_illum * night_k * (1.0 - overcast * 0.7);
		if (md > 0.99 && h > -0.02) {
			vec3 mx = cross(mdir, vec3(0.0, 1.0, 0.0)); // screen-right as seen from the ground
			if (dot(mx, mx) < 0.0001) {
				mx = cross(mdir, vec3(0.0, 0.0, 1.0)); // moon straight overhead: cross() with up is zero -> normalize() gave NaN = a coloured blot
			}
			mx = sg_dir(mx, vec3(1.0, 0.0, 0.0));
			vec3 my = cross(mx, mdir);                                // screen-up
			float mr = mix(0.040, 0.028, smoothstep(0.0, 0.45, h));   // the moon looks bigger low over the horizon
			vec2 muv = vec2(dot(dir, mx), dot(dir, my)) / mr;
			float rr = length(muv);
			if (rr < 1.0) {
				float nz = sqrt(max(1.0 - rr * rr, 0.0));
				vec3 L = vec3(dot(sdir, mx), dot(sdir, my), dot(sdir, mdir));
				float ndl = dot(vec3(muv, -nz), L);
				float lit = smoothstep(-0.02, 0.22, ndl);
				float maria = 0.62 + 0.38 * fbm(muv * 2.6 + vec2(5.3, 1.7));
				float crater = 0.92 + 0.08 * noise2(muv * 11.0);
				vec3 mcol = vec3(0.88, 0.88, 0.84) * maria * crater * mix(0.78, 1.0, nz) * lit;
				mcol += vec3(0.025, 0.033, 0.050) * (1.0 - lit); // earthshine on the dark part
				float edge = 1.0 - smoothstep(0.93, 1.0, rr);
				float ma = edge * mix(0.45, 1.0, night_k) * (1.0 - overcast * 0.85) * mix(0.12, 1.0, smoothstep(0.0, 0.18, ndl));
				col = mix(col, mcol * mix(1.1, 2.0, night_k), ma);
			}
		}

		// clouds on top, drawn at full resolution here (the half-resolution pass is no longer used)
		if (dir.y > 0.01) {
			if (fx_quality > 0.5 && cloud_lite < 0.5) {
				vec4 ci = cirrus(dir, sdir);
				col = mix(col, ci.rgb, ci.a);
			}
			// two layers: a high, thin, small-cloud layer behind, and a low, big, thick layer in front
			if (cloud_lite < 0.5) {
				vec4 hi = cloud_layer(dir, sdir, 0.95, 1.3, 1.12, 2.0, 0.55, 0.75, 0.0);
				col = mix(col, hi.rgb, hi.a);
			}
			vec4 lo = cloud_layer(dir, sdir, 0.60, 0.80, 1.0, 0.0, 1.0, 1.0, 1.0);
			col = mix(col, lo.rgb, lo.a);
		}
	}

	COLOR = sg_col(col, horizon_color, 32.0); // last line of defence: never let a NaN / inf reach the screen or the radiance map
}
