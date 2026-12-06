extends "res://world/maps/forest/ForestMesh.gd"


# ───────────────────────────── landmark buildings (hall, church, bridge) ─────────────────────────────

func _build_buildings(preview: bool) -> void:
	if _sites.is_empty() or get_node_or_null("Buildings") != null:
		return
	var fb := ForestBuildings.new()
	fb.name = "Buildings"
	fb.map = self
	fb.preview = preview
	add_child(fb)


## Sites of the landmark buildings (read by ForestBuildings.gd).
func building_sites() -> Array:
	return _sites


## True when (x, z) is inside the cleared area of a building or on the bridge: no trees / grass / rocks there.
func _site_blocked(x: float, z: float, extra: float) -> bool:
	for st in _sites:
		var fr: float = float(st["free"]) + extra
		if fr <= 0.0:
			continue
		var p: Vector3 = st["pos"]
		var dx: float = x - p.x
		var dz: float = z - p.z
		if dx * dx + dz * dz < fr * fr:
			return true
	# caves: no trees / grass on the yard, the mound over the tunnel and its slopes (distance to the cave axis)
	if not _mines.is_empty() and _mine_axis_dist(x, z) < MineSites.MOUND_CORE_R + 6.0 + extra:
		return true
	if _br_on:
		var ab: Vector2 = _br_b - _br_a
		var t: float = clampf((Vector2(x, z) - _br_a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		if Vector2(x, z).distance_to(_br_a + ab * t) < _br_half + extra + 2.0:
			return true
	return false


func _setup_sites() -> void:
	_sites.clear()
	_pads.clear()
	_br_on = false
	for spec in BUILDINGS:
		var sp: Dictionary = spec
		if String(sp["kind"]) == "river":
			_setup_bridge(sp)
			continue
		var c: Vector3 = sp["search"]
		var pad: float = float(sp["pad"])
		var pos: Vector2 = _pick_site(Vector2(c.x, c.y), c.z, pad * 1.8 + 6.0, pad * 0.6, sp)
		var hs: float = 0.0
		var cnt: int = 0
		for k in range(9):
			var o := Vector2.ZERO if k == 0 else Vector2.from_angle(float(k) * TAU / 8.0) * pad * 0.6
			hs += _terrain_h(pos.x + o.x, pos.y + o.y)
			cnt += 1
		hs /= float(cnt)
		_pads.append(Vector4(pos.x, pos.y, pad, hs))
		var to_c: Vector2 = -pos
		var yaw: float = atan2(to_c.x, to_c.y) + float(sp["yaw_off"])
		_sites.append({"id": sp["id"], "file": sp["file"], "pos": Vector3(pos.x, hs - 0.15, pos.y), "yaw": yaw,
			"scale": float(sp["scale"]), "surface": sp["surface"], "free": float(sp["free"])})
		print("MountainForest: ", sp["id"], " at (", snappedf(pos.x, 0.1), ", ", snappedf(pos.y, 0.1), ") ground ", snappedf(hs, 0.1))


## Probe one candidate: returns {ok, mean, relief}. clear_r = radius that must be free of roads, water, meadow ...; foot_r = footprint radius for the slope.
func _site_probe(x: float, z: float, clear_r: float, foot_r: float) -> Dictionary:
	var res := {"ok": false, "mean": 0.0, "relief": 0.0}
	if absf(x) > HALF - 60.0 or absf(z) > HALF - 60.0:
		return res
	for c in CLEARINGS:
		var cv: Vector3 = c
		if Vector2(x, z).distance_to(Vector2(cv.x, cv.y)) < cv.z * 1.7 + clear_r * 0.5:
			return res
	for sp in SPAWNS:
		var sv: Vector2 = sp
		if Vector2(x, z).distance_to(sv) < clear_r * 0.6 + 12.0:
			return res
	for ring in range(4):
		var rr: float = clear_r * float(ring) / 3.0
		var steps: int = 1 if ring == 0 else 8 + ring * 4
		for k in range(steps):
			var o := Vector2.ZERO if ring == 0 else Vector2.from_angle(float(k) * TAU / float(steps)) * rr
			var sx: float = x + o.x
			var sz: float = z + o.y
			if absf(sx) > HALF - 40.0 or absf(sz) > HALF - 40.0:
				return res
			var gi: int = _grid_i(sx, sz)
			if _road_planned_at(sx, sz) or _riv_wide[gi] > 0.0 or _grav_w[gi] > 0.0:
				return res
			if _meadow_w(sx, sz) > 0.0 or _lake_e(sx, sz) < 1.9:
				return res
	var lo: float = 1.0e9
	var hi: float = -1.0e9
	var sum: float = 0.0
	for k in range(9):
		var o2 := Vector2.ZERO if k == 0 else Vector2.from_angle(float(k) * TAU / 8.0) * foot_r
		var h: float = _terrain_h(x + o2.x, z + o2.y)
		lo = minf(lo, h)
		hi = maxf(hi, h)
		sum += h
	var mean: float = sum / 9.0
	if mean < 3.0 or mean > 70.0:
		return res
	res["ok"] = true
	res["mean"] = mean
	res["relief"] = hi - lo
	return res


func _pick_site(center: Vector2, radius: float, clear_r: float, foot_r: float, sp: Dictionary) -> Vector2:
	var hill: bool = String(sp["kind"]) == "hill"
	var max_relief: float = float(sp["relief"])
	var best: Vector2 = center
	var best_score: float = -1.0e12
	var found: bool = false
	var step: float = 6.0
	var n: int = int(radius / step)
	for iz in range(-n, n + 1):
		for ix in range(-n, n + 1):
			var o := Vector2(float(ix), float(iz)) * step
			if o.length() > radius:
				continue
			var p: Vector2 = center + o
			var info: Dictionary = _site_probe(p.x, p.y, clear_r, foot_r)
			if not bool(info["ok"]) or float(info["relief"]) > max_relief:
				continue
			var score: float = -float(info["relief"]) * 3.0 - o.length() * 0.02
			if hill:
				score = float(info["mean"]) - float(info["relief"]) * 1.5
			if score > best_score:
				best_score = score
				best = p
				found = true
	if not found:
		push_warning("MountainForest: no clear spot found for " + String(sp["id"]) + ", using the search centre")
	return best
