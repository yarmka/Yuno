extends RefCounted
const WaterQuery = preload("res://world/WaterQuery.gd")
## One definition of the waves, used by BOTH the sea shader (world/sea_water.gdshader) and the physics (WaterQuery / SwimController).
## Every number in WAVES, GROUP_* and PERIOD must match the constants at the top of sea_water.gdshader.
##
## The height of the sea at (x, z) is   sum( amp_i * sin(k_i . p - w_i * t + phase_i) ) * group_envelope * swell_amp
##   * swell     0..1 : how big the waves are (set by SeaController from the weather: clear = small, heavy rain = big)
##   * wind_dir  unit vector the waves travel along (set from the weather's wind direction)
##   * group envelope: waves come in sets (a few bigger waves, then a calm spell) - clear weather has strong sets, a storm is rougher everywhere
## Time is a SHARED clock (the system clock, wrapped by PERIOD) so every player sees the same wave at the same place. All angular
## speeds are whole multiples of 2*PI/PERIOD, so the wrap is invisible.

const PERIOD: float = 1024.0             # s, the shared clock wraps here (shader: wave_period)
const G: float = 9.81
## dir_offset (rad from the wind), wavelength (m), share of the amplitude, phase
const WAVES: Array[Vector4] = [
	Vector4(0.00, 38.0, 0.40, 0.7),
	Vector4(0.35, 23.0, 0.28, 2.1),
	Vector4(-0.45, 14.0, 0.20, 4.0),
	Vector4(0.80, 8.5, 0.12, 5.3),
]
const GROUP_LEN: float = 180.0           # m between two sets of waves
const GROUP_SPEED: float = 0.45          # of the wave speed: sets travel slower than single waves (real life)
const MAX_AMP: float = 0.95              # metres, sum of the waves in a storm (about 2 m from trough to crest at the top of a set)
const MIN_AMP: float = 0.10              # metres, flat calm

static var swell: float = 0.12           # 0..1
static var wind_dir: Vector2 = Vector2(0.0, 1.0)   # direction the waves travel (towards the shore, set by SeaController)

const SEA_Y: float = -1.5                # same profile as MapBuilder.height_at() / sea_water.gdshader terrain_h()
const BEACH_W: float = 28.0
const FLOOR_Y: float = -16.0
const WIND_BASE_DEG: float = 40.0        # mean direction the waves travel (degrees in the x/z plane): turn it to aim the swell at your beach

static var _k: PackedFloat32Array = PackedFloat32Array()
static var _w: PackedFloat32Array = PackedFloat32Array()


static func _quant(w: float) -> float:
	var base: float = TAU / PERIOD
	return maxf(1.0, roundf(w / base)) * base


static func _prepare() -> void:
	if _k.size() == WAVES.size():
		return
	_k.resize(WAVES.size())
	_w.resize(WAVES.size())
	for i in range(WAVES.size()):
		var k: float = TAU / WAVES[i].y
		_k[i] = k
		_w[i] = _quant(sqrt(G * k))


static var clock_offset: float = 0.0     # s, host's system clock minus mine (set by LanNet in a room)


static func now() -> float:
	return Time.get_unix_time_from_system() + clock_offset


## Shared clock in seconds (0 .. PERIOD).
static func time() -> float:
	return fposmod(now(), PERIOD)


static func amplitude() -> float:
	return lerpf(MIN_AMP, MAX_AMP, pow(clampf(swell, 0.0, 1.0), 1.15))


## How strongly the sets show (1 = clear sets and calm spells in between, 0 = every wave the same, storm).
static func group_depth() -> float:
	return lerpf(0.62, 0.22, clampf(swell, 0.0, 1.0))


static func envelope(x: float, z: float, t: float) -> float:
	_prepare()
	var kg: float = TAU / GROUP_LEN
	var wg: float = _quant(sqrt(G * _k[0]) * GROUP_SPEED)
	var along: float = x * wind_dir.x + z * wind_dir.y
	var across: float = -x * wind_dir.y + z * wind_dir.x
	var g: float = 0.5 + 0.5 * sin(kg * along - wg * t + 0.9 * sin(across * 0.013))
	g = g * g * (3.0 - 2.0 * g)
	return 1.0 - group_depth() * (1.0 - g)


## Height of the sea surface above the flat sea level (metres), open water.
static func height(x: float, z: float) -> float:
	return height_at(x, z, time())


static func height_at(x: float, z: float, t: float) -> float:
	_prepare()
	var base_angle: float = atan2(wind_dir.y, wind_dir.x)
	var h: float = 0.0
	for i in range(WAVES.size()):
		var a: float = base_angle + WAVES[i].x
		var d := Vector2(cos(a), sin(a))
		h += WAVES[i].z * sin(_k[i] * (x * d.x + z * d.y) - _w[i] * t + WAVES[i].w)
	return h * amplitude() * envelope(x, z, t)


static func terrain_h(d: float) -> float:
	if d <= 0.0:
		return 0.0
	if d < BEACH_W:
		var t: float = d / BEACH_W
		return SEA_Y * (0.55 * t + 0.45 * t * t)
	var k: float = d - BEACH_W
	var h: float = SEA_Y - 0.0667 * k
	if k > 60.0:
		h = SEA_Y - 4.0 - (k - 60.0) * 0.12
	return maxf(h, FLOOR_Y)


## Waves get smaller in shallow water (same rule as the shader): 0.5 on the beach .. 1.0 in water deeper than 4 m.
static func shoal(x: float, z: float) -> float:
	var d: float = WaterQuery.slab_distance(Vector3(x, 0.0, z))
	if d < 0.0:
		return 1.0
	return lerpf(0.5, 1.0, smoothstep(0.3, 4.0, WaterQuery.sea_y - terrain_h(d)))


## What WaterQuery.wave_func returns: the wave height at x, z including the shallow-water shrinking.
static func surface_height(x: float, z: float) -> float:
	return height(x, z) * shoal(x, z)


## Slowly turning wind / wave direction. Deterministic from the shared clock, so every player gets the same one.
static func update_wind() -> void:
	var u: float = now()
	var ang: float = deg_to_rad(WIND_BASE_DEG + 18.0 * sin(TAU * fposmod(u, 2100.0) / 2100.0) + 8.0 * sin(TAU * fposmod(u, 731.0) / 731.0))
	wind_dir = Vector2(cos(ang), sin(ang))


## Horizontal slope (dh/dx, dh/dz) by finite differences: used for the push of the water on the swimmer.
static func slope(x: float, z: float) -> Vector2:
	var e: float = 0.6
	var t: float = time()
	var h0: float = height_at(x, z, t)
	return Vector2((height_at(x + e, z, t) - h0) / e, (height_at(x, z + e, t) - h0) / e)


## Velocity of the water surface going up / down (m/s) at x, z.
static func vertical_speed(x: float, z: float) -> float:
	var t: float = time()
	return (height_at(x, z, t) - height_at(x, z, t - 0.05)) / 0.05
