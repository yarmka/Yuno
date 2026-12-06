// Shared glitch protection for every shader of the game (included with: #include "res://world/shader_guard.gdshaderinc").
//
// Why: one NaN / infinite value in a fragment shader (normalize() of a zero vector, a division by zero, pow() of a negative number)
// is drawn as a random flat colour (green / pink / white / yellow). When it happens in the sky, the sky's radiance map (the ambient
// light of the WHOLE map) takes the bad value and the colour patches show up everywhere, and a screen shader copies them into
// every later effect. These helpers turn such a value into a safe one at the last moment.
//
// The checks use plain comparisons on purpose: a comparison with NaN is always false, and it still works on phone GPUs
// (Mali / Adreno) whose compilers may optimise isnan() / isinf() away.

// normalize() that never returns NaN: a zero / non-finite vector gives `fallback`.
vec3 sg_dir(vec3 v, vec3 fallback) {
	float l2 = dot(v, v);
	if (l2 > 1e-10 && l2 < 1e18) {
		return v * inversesqrt(l2);
	}
	return fallback;
}

// A colour that is finite and inside 0..hi; anything else gives `fallback`.
vec3 sg_col(vec3 c, vec3 fallback, float hi) {
	bool ok = c.r > -1e18 && c.r < 1e18 && c.g > -1e18 && c.g < 1e18 && c.b > -1e18 && c.b < 1e18;
	if (!ok) {
		return fallback;
	}
	return clamp(c, vec3(0.0), vec3(hi));
}

// A float that is finite; anything else gives `fallback`.
float sg_f(float x, float fallback) {
	if (x > -1e18 && x < 1e18) {
		return x;
	}
	return fallback;
}
