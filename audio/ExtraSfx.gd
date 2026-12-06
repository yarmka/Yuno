extends RefCounted
## Small procedural sounds (no asset files), each built once and cached:
##   tink()      a brass casing hitting the ground (two quick bounces)
##   breath()    one tired breath (in, then out) for after a long sprint
##   blowoff()   the turbo blow-off valve "pssh-tu-tu" when the throttle is lifted
##   turbo()     the turbo whistle, a seamless 2 s loop (the caller changes its pitch / volume with the boost)

static var _cache: Dictionary = {}


static func tink() -> AudioStreamWAV:
	if _cache.has("tink"):
		return _cache["tink"]
	var rate: int = 22050
	var n: int = int(0.4 * float(rate))
	var raw := PackedFloat32Array()
	raw.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var hits: Array = [[0.0, 1.0], [0.065, 0.45], [0.12, 0.22]]   # time (s), strength
	var modes: Array = [[4300.0, 55.0, 1.0], [6100.0, 80.0, 0.6], [7900.0, 110.0, 0.35]]   # freq, decay, gain
	for h in hits:
		var s0: int = int(float(h[0]) * float(rate))
		var k: float = float(h[1])
		for i in range(n - s0):
			var t: float = float(i) / float(rate)
			var v: float = 0.0
			for m in modes:
				v += sin(TAU * float(m[0]) * t) * exp(-t * float(m[1])) * float(m[2])
			if i < 40:
				v += rng.randf_range(-1.0, 1.0) * (1.0 - float(i) / 40.0) * 0.6   # the click of the impact
			raw[s0 + i] += v * k * 0.35
	var w := _wav(raw, rate, false, 0.8)
	_cache["tink"] = w
	return w


static func breath() -> AudioStreamWAV:
	if _cache.has("breath"):
		return _cache["breath"]
	var rate: int = 16000
	var n: int = int(1.7 * float(rate))
	var raw := PackedFloat32Array()
	raw.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var a: float = 0.0
	var b: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(rate)
		var white: float = rng.randf_range(-1.0, 1.0)
		a = lerpf(a, white, 0.30)
		b = lerpf(b, white, 0.05)
		var band: float = a - b   # airy hiss without the rumble
		var env: float = 0.0
		if t < 0.6:
			env = pow(sin(PI * t / 0.6), 2.0) * 0.55            # breathe in: softer
		elif t >= 0.75 and t < 1.6:
			env = pow(sin(PI * (t - 0.75) / 0.85), 2.0) * 0.9   # breathe out: stronger
		raw[i] = band * env
	var w := _wav(raw, rate, false, 1.0)
	_cache["breath"] = w
	return w


static func blowoff() -> AudioStreamWAV:
	if _cache.has("blowoff"):
		return _cache["blowoff"]
	var rate: int = 22050
	var n: int = int(0.55 * float(rate))
	var raw := PackedFloat32Array()
	raw.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(rate)
		var white: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.55)
		var hiss: float = lp   # bright hiss
		var flutter: float = 1.0 - 0.45 * exp(-t * 5.0) * (0.5 + 0.5 * sin(TAU * 26.0 * t))   # the "tu-tu-tu" flutter, dies away
		var env: float = clampf(t / 0.006, 0.0, 1.0) * exp(-t * 7.0)
		raw[i] = hiss * env * flutter
	var w := _wav(raw, rate, false, 1.0)
	_cache["blowoff"] = w
	return w


## 2 s seamless loop: a thin whistle (2600 Hz = a whole number of cycles in 2 s) + a little air. The caller pitches it with the boost.
static func turbo() -> AudioStreamWAV:
	if _cache.has("turbo"):
		return _cache["turbo"]
	var rate: int = 22050
	var n: int = rate * 2
	var raw := PackedFloat32Array()
	raw.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var air := PackedFloat32Array()
	air.resize(n + 2000)
	var l: float = 0.0
	for i in range(n + 2000):
		l = lerpf(l, rng.randf_range(-1.0, 1.0), 0.25)
		air[i] = l
	for i in range(n):
		var t: float = float(i) / float(rate)
		var wob: float = 1.0 + 0.12 * sin(TAU * 6.0 * t)          # 12 whole cycles in 2 s: loops cleanly
		var whistle: float = sin(TAU * 2600.0 * t) * 0.45 + sin(TAU * 5200.0 * t) * 0.14 + sin(TAU * 1300.0 * t) * 0.10
		var noise: float = air[i]
		if i < 2000:
			var x: float = float(i) / 2000.0
			noise = air[i] * sin(x * PI * 0.5) + air[i + n] * cos(x * PI * 0.5)
		raw[i] = whistle * wob + noise * 0.25
	var w := _wav(raw, rate, true, 0.8)
	_cache["turbo"] = w
	return w


static func _wav(raw: PackedFloat32Array, rate: int, loop: bool, gain: float) -> AudioStreamWAV:
	var peak: float = 0.0001
	for v in raw:
		peak = maxf(peak, absf(v))
	var bytes := PackedByteArray()
	bytes.resize(raw.size() * 2)
	for i in range(raw.size()):
		bytes.encode_s16(i * 2, int(clampf(raw[i] / peak * gain, -1.0, 1.0) * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = bytes
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = raw.size()
	return wav
