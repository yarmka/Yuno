extends "res://world/maps/forest/ForestCore.gd"


# ───────────────────────────── noise + shape functions ─────────────────────────────

func _make_noise(kind: int, freq: float, octaves: int, seed_v: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.fractal_type = kind
	n.frequency = freq
	n.fractal_octaves = octaves
	n.seed = seed_v
	return n


func _setup_noise() -> void:
	# Broad geological forms, long ridgelines, eroded mid-scale slopes and fine ground variation.
	_n_hill = _make_noise(FastNoiseLite.FRACTAL_FBM, 0.0022, 5, 4711)
	_n_ridge = _make_noise(FastNoiseLite.FRACTAL_RIDGED, 0.0038, 6, 90210)
	_n_detail = _make_noise(FastNoiseLite.FRACTAL_FBM, 0.014, 4, 1337)
	_n_micro = _make_noise(FastNoiseLite.FRACTAL_FBM, 0.065, 3, 7319)
	_n_warp = _make_noise(FastNoiseLite.FRACTAL_FBM, 0.0017, 3, 2486)


func _meadow_w(x: float, z: float) -> float:
	var e: float = Vector2((x - MEADOW_C.x) / MEADOW_R.x, (z - MEADOW_C.y) / MEADOW_R.y).length()
	return 1.0 - smoothstep(0.7, 1.25, e)


## Elliptic distance from the lake centre: 1.0 = the shore line.
func _lake_e(x: float, z: float) -> float:
	return Vector2((x - LAKE_C.x) / LAKE_R.x, (z - LAKE_C.y) / LAKE_R.y).length()


## Mountains + rolling hills + the flat meadow. No lake, roads, river.
func _core_height(x: float, z: float) -> float:
	# Low-frequency domain warping breaks the artificial, evenly spaced mountain ring.
	var warp_x: float = _n_warp.get_noise_2d(x, z) * 62.0
	var warp_z: float = _n_warp.get_noise_2d(x + 173.0, z - 91.0) * 62.0
	var px: float = x + warp_x
	var pz: float = z + warp_z
	var ax: float = absf(px) / HALF
	var az: float = absf(pz) / HALF
	var r: float = minf(pow(pow(ax, 3.2) + pow(az, 3.2), 1.0 / 3.2), 1.0)
	var mw: float = _meadow_w(x, z)
	var edge_noise: float = _n_hill.get_noise_2d(px * 0.75, pz * 0.75)
	var mountain_edge: float = clampf(r + edge_noise * 0.075, 0.0, 1.0)
	var m: float = pow(smoothstep(MOUNTAIN_START, 1.0, mountain_edge), 1.22) * (1.0 - 0.92 * mw)

	var broad: float = _n_hill.get_noise_2d(px, pz)
	var detail: float = _n_detail.get_noise_2d(px, pz)
	var micro: float = _n_micro.get_noise_2d(x, z)
	# Valleys retain broad rolling forms; smaller frequencies add believable uneven ground.
	var valley: float = 13.0 + broad * 13.0 + detail * 4.0 + micro * 0.9
	valley = maxf(valley, 2.0)
	valley = lerpf(valley, 7.0 + detail * 1.2 + micro * 0.25, mw)

	var mount: float = 0.0
	if m > 0.0005:
		var ridge: float = clampf(_n_ridge.get_noise_2d(px, pz) * 0.5 + 0.5, 0.0, 1.0)
		var secondary_ridge: float = absf(_n_detail.get_noise_2d(px * 0.42 + 310.0, pz * 0.42 - 170.0))
		# Ridge shoulders, gullies and exposed rocky ribs instead of smooth cone-like hills.
		var alpine_shape: float = MOUNTAIN_BASE + MOUNTAIN_RIDGE * pow(ridge, 1.35)
		var gullies: float = secondary_ridge * 17.0 - 6.0
		var erosion: float = detail * 10.0 + micro * 2.2
		mount = m * (alpine_shape + gullies + erosion)
	return valley + mount


## Ground height without the river, roads and beaches (those come from the grids): core + clearings + lake basin.
func _terrain_h(x: float, z: float) -> float:
	var h: float = _core_height(x, z)
	for i in range(CLEARINGS.size()):
		var c: Vector3 = CLEARINGS[i]
		var d: float = Vector2(x, z).distance_to(Vector2(c.x, c.y))
		var w: float = 1.0 - smoothstep(c.z * 0.7, c.z * 1.5, d)
		if w > 0.0:
			h = lerpf(h, _clear_h[i], w)
	for pd in _pads:
		var pv: Vector4 = pd
		var dd: float = Vector2(x, z).distance_to(Vector2(pv.x, pv.y))
		var pw: float = 1.0 - smoothstep(pv.z, pv.z * 1.8, dd)
		if pw > 0.0:
			h = lerpf(h, pv.w, pw)
	if not _mine_mounds.is_empty():
		h = _apply_mine_ground(x, z, h)   # levelled yard + earth mound of every cave (section 2)
	var e: float = _lake_e(x, z)
	var wl: float = 1.0 - smoothstep(1.05, 1.7, e)
	if wl > 0.0:
		var bed: float = WATER_Y - LAKE_DEPTH * (1.0 - smoothstep(0.15, 1.05, e))
		h = lerpf(h, bed, wl)
	return h


# ───────────────────────────── river / roads / beaches (painted on the grid) ─────────────────────────────

## Catmull-Rom curve through the control points, a sample about every `spacing` metres.
func _spline(ctrl: Array, spacing: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n: int = ctrl.size()
	for i in range(n - 1):
		var p0: Vector2 = ctrl[maxi(i - 1, 0)]
		var p1: Vector2 = ctrl[i]
		var p2: Vector2 = ctrl[i + 1]
		var p3: Vector2 = ctrl[mini(i + 2, n - 1)]
		var steps: int = maxi(1, int(ceil(p1.distance_to(p2) / spacing)))
		for s in range(steps):
			out.append(p1.cubic_interpolate(p2, p0, p3, float(s) / float(steps)))
	var last: Vector2 = ctrl[n - 1]
	out.append(last)
	return out


## Paints a soft disc into a weight grid: weight 1 inside `core`, fading to 0 at `radius`. The strongest disc wins
## and (if a value grid is given) leaves its `val` there.
func _stamp(wg: PackedFloat32Array, vg: PackedFloat32Array, x: float, z: float, core: float, radius: float, val: float, factor: float = 1.0) -> void:
	var gx0: int = maxi(0, floori((x - radius + HALF) / STEP))
	var gx1: int = mini(N - 1, ceili((x + radius + HALF) / STEP))
	var gz0: int = maxi(0, floori((z - radius + HALF) / STEP))
	var gz1: int = mini(N - 1, ceili((z + radius + HALF) / STEP))
	for iz in range(gz0, gz1 + 1):
		var wz: float = float(iz) * STEP - HALF
		for ix in range(gx0, gx1 + 1):
			var wx: float = float(ix) * STEP - HALF
			var d: float = sqrt((wx - x) * (wx - x) + (wz - z) * (wz - z))
			if d >= radius:
				continue
			var w: float = (1.0 - smoothstep(core, radius, d)) * factor
			var i: int = iz * N + ix
			if w > wg[i]:
				wg[i] = w
				if vg.size() > 0:
					vg[i] = val


func _setup_features() -> void:
	var total: int = N * N
	_road_w.resize(total)
	_road_h.resize(total)
	_riv_wide.resize(total)
	_riv_core.resize(total)
	_riv_y.resize(total)
	_grav_w.resize(total)
	_clear_h.clear()
	for c in CLEARINGS:
		var cv: Vector3 = c
		_clear_h.append(_core_height(cv.x, cv.y))
	# ORDER MATTERS (section 1): every height that depends on the final ground is computed AFTER the levelled ground exists.
	#   1. river + beaches            (they only need the raw terrain)
	#   2. road PLAN (x / z only)     (so buildings and caves keep away from the roads, without road heights yet)
	#   3. buildings, pads, bridge    (the levelled pads are registered in _pads -> _terrain_h)
	#   4. mining caves               (found before any road height is read)
	#   5. main road HEIGHTS          (read _terrain_h with the pads already in it)
	#   6. cave access roads          (need the finished main road points)
	await _setup_river()
	await _fslice()
	for b in BEACHES:
		var bv: Vector2 = b
		_stamp(_grav_w, _dummy, bv.x, bv.y, 8.0, 24.0, 0.0)
	await _plan_roads()
	await _fslice()
	await _setup_sites()
	await _fslice()
	await _setup_mines()
	await _fslice()
	await _setup_roads()
	await _fslice()
	await _setup_mine_roads()
	await _fslice()


func _setup_river() -> void:
	_river_pts = _spline(RIVER_CTRL, 3.0)
	var n: int = _river_pts.size()
	var cum := PackedFloat32Array()
	cum.resize(n)
	for i in range(1, n):
		cum[i] = cum[i - 1] + _river_pts[i - 1].distance_to(_river_pts[i])
	var total: float = maxf(cum[n - 1], 1.0)
	_river_total = total
	var p0: Vector2 = _river_pts[0]
	var start_y: float = maxf(_terrain_h(p0.x, p0.y) - 2.0, WATER_Y + 4.0)
	_river_y.resize(n)
	_river_att.resize(n)
	_river_s = cum
	for i in range(n):
		var s: float = cum[i]
		var u: float = clampf(s / total, 0.0, 1.0)
		# real river profile: steep and fast near the mountain, flatter and slower toward the lake (concave, ends level with the lake)
		var y: float = lerpf(start_y, WATER_Y + 0.15, 1.0 - pow(1.0 - u, 1.8))
		var att: float = smoothstep(0.0, 60.0, s)
		_river_y[i] = y
		_river_att[i] = att
		var p: Vector2 = _river_pts[i]
		# the river is a thin stream at its spring and widens downstream; the mouth opens up where it meets the lake
		var wk: float = _river_width_k(s, total)
		_stamp(_riv_wide, _riv_y, p.x, p.y, lerpf(3.0, 10.0, wk), lerpf(10.0, 28.0, wk), y, att)
		_stamp(_riv_core, _dummy, p.x, p.y, lerpf(0.9, 2.5, wk), lerpf(3.6, 9.0, wk), 0.0, att)


## 0 at the spring .. 1 after 150 m; then up to 1.8 in the last 50 m (the mouth opens into the lake).
func _river_width_k(s: float, total: float) -> float:
	var k: float = smoothstep(0.0, 150.0, s)
	var mouth: float = smoothstep(total - 50.0, total, s)
	return k * (1.0 + 0.8 * mouth)
