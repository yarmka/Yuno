extends "res://world/maps/forest/ForestBuildings.gd"


# ───────────────────────────── mining caves (data in MineSites.gd) ─────────────────────────────

## The caves found by _setup_mines(): Array of Dictionary
##   id, kind ("gold" / "iron" / "coal"), near (text), mouth (Vector3: floor of the mouth, world), dir (Vector3: horizontal unit vector INTO the mountain),
##   yaw (rotation about Y that turns +Z to dir), room (Vector3: centre of the end room, floor), tunnel_len, room_r.
func mine_sites() -> Array:
	return _mines


## Section 2 of the redesign: the caves are NOT tied to old coordinates any more.
##   1. the whole map is scanned (one pass, see _mine_scan) for OPEN, FLAT ground: no water, river, road, beach, clearing, spawn or building near,
##      and a flat yard in front of the portal;
##   2. the best spots are chosen in tiers (_mine_pick): the first tier is the strictest, later tiers relax a little only if fewer than 8 spots exist;
##   3. every cave gets a levelled yard in front of its portal (blended into the ground over MineSites.YARD_BLEND metres) and a gentle earth mound
##      over the tunnel + room (the rock cover). The mouth is exactly at ground level, nothing floats or is buried;
##   4. the yard and the mound live inside _terrain_h (see _apply_mine_ground), so roads, trees, grass and the height grid all see the final ground.
## It runs inside _setup_features (after the buildings, before the road heights) and only reads noise + fixed numbers: same result on every LAN player.
func _setup_mines() -> void:
	_mines.clear()
	_mine_mounds.clear()
	var cands: Array = await _mine_scan()
	var want: int = MineSites.SPOTS.size()
	var picked: Array = []
	var tier_used: int = -1
	for ti in range(MINE_TIERS.size()):
		await _fslice()
		var got: Array = _mine_pick(cands, MINE_TIERS[ti])
		if got.size() > picked.size():
			picked = got
			tier_used = ti
		if got.size() >= want:
			break
	if picked.size() < want:
		push_warning("MountainForest: only " + str(picked.size()) + " of " + str(want) + " cave spots found on open ground")
	# the rare ore goes farthest from the middle of the valley: gold, then iron, then coal
	picked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a["p"] as Vector2).length() > (b["p"] as Vector2).length())
	for i in range(picked.size()):
		var e: Dictionary = picked[i]
		var spec: Dictionary = MineSites.SPOTS[i]
		var kind: String = String(spec["kind"])
		var p: Vector2 = e["p"]
		var d: Vector2 = e["d"]
		var fy: float = _mine_yard_level(p, d)
		var d3 := Vector3(d.x, 0.0, d.y)
		var room_c: Vector2 = p + d * (MineSites.TUNNEL_LEN + MineSites.ROOM_R)
		var m := {"id": String(spec["id"]), "kind": kind, "near": _mine_near_label(p),
			"mouth": Vector3(p.x, fy, p.y), "dir": d3, "yaw": atan2(d3.x, d3.z),
			"room": Vector3(room_c.x, fy, room_c.y), "tunnel_len": MineSites.TUNNEL_LEN, "room_r": MineSites.ROOM_R,
			"score": float(e["score"])}
		_mines.append(m)
		_mine_mounds.append({"o": p, "d": d, "fy": fy})   # from now on _terrain_h contains the yard + mound of this cave
		print("MountainForest: cave ", m["id"], " (", kind, ") mouth at (", snappedf(p.x, 0.1), ", ", snappedf(p.y, 0.1), ") floor ", snappedf(fy, 0.1),
			" facing ", snappedf(rad_to_deg(atan2(d.y, d.x)), 1.0), " deg, tier ", tier_used)


## Short Arabic label of the landmark nearest to a cave (text only; the sell app / debug print can show it).
func _mine_near_label(p: Vector2) -> String:
	var best: String = "الوادي"
	var bd: float = 1.0e12
	var marks: Array = [["البحيرة", LAKE_C], ["المرج", MEADOW_C]]
	for st in _sites:
		var sp: Vector3 = st["pos"]
		var nm: String = "القاعة" if String(st["id"]) == "hall" else ("الكنيسة" if String(st["id"]) == "church" else "الجسر")
		marks.append([nm, Vector2(sp.x, sp.z)])
	for mk in marks:
		var q: Vector2 = mk[1]
		var dd: float = p.distance_to(q)
		if dd < bd:
			bd = dd
			best = String(mk[0])
	return best


# ---- the scan ----

## Natural ground height from the coarse table (bilinear). The table is built once in _mine_scan.
func _ms_at(x: float, z: float) -> float:
	var top: float = float(_ms_n - 1) - 0.001
	var fx: float = clampf((x + HALF) / MS_STEP, 0.0, top)
	var fz: float = clampf((z + HALF) / MS_STEP, 0.0, top)
	var ix: int = int(fx)
	var iz: int = int(fz)
	var tx: float = fx - float(ix)
	var tz: float = fz - float(iz)
	var a: float = lerpf(_ms_h[iz * _ms_n + ix], _ms_h[iz * _ms_n + ix + 1], tx)
	var b: float = lerpf(_ms_h[(iz + 1) * _ms_n + ix], _ms_h[(iz + 1) * _ms_n + ix + 1], tx)
	return lerpf(a, b, tz)


## Ground that can never carry a cave: map edge, lake, river, planned road, beach, clearing, spawn point, bridge.
func _mine_hard_blocked(x: float, z: float) -> bool:
	if absf(x) > HALF - 45.0 or absf(z) > HALF - 45.0:
		return true
	if _lake_e(x, z) < 1.75:
		return true
	var gi: int = _grid_i(x, z)
	if _road_planned_at(x, z) or _riv_wide[gi] > 0.0 or _grav_w[gi] > 0.0:
		return true
	var q := Vector2(x, z)
	for c in CLEARINGS:
		var cv: Vector3 = c
		if q.distance_to(Vector2(cv.x, cv.y)) < cv.z * 1.5:
			return true
	for spw in SPAWNS:
		var sv: Vector2 = spw
		if q.distance_to(sv) < 14.0:
			return true
	if _br_on:
		var ab: Vector2 = _br_b - _br_a
		var k: float = clampf((q - _br_a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		if q.distance_to(_br_a + ab * k) < 30.0:
			return true
	return false


## Half width of the flat top of the mound at distance t along the tunnel (narrow over the tunnel, wide over the end room).
func _mine_core_w(t: float) -> float:
	var tl: float = MineSites.TUNNEL_LEN
	return lerpf(MineSites.MOUND_CORE_T, MineSites.MOUND_CORE_R, smoothstep(tl - 10.0, tl, t))


## The earth mound over the cave in the cave frame (t along the tunnel from the mouth, u sideways).
## Returns Vector2(height above the cave floor, bump weight 0..1). The height rises gently from the mouth, so the portal sits AT ground level.
func _mine_hm(t: float, u: float) -> Vector2:
	if t <= 0.0:
		return Vector2.ZERO
	var tl: float = MineSites.TUNNEL_LEN
	var h_tun: float = MineSites.MOUND_H_TUNNEL * smoothstep(0.0, MineSites.MOUND_RAMP, t)
	var hh: float = lerpf(h_tun, MineSites.MOUND_H_ROOM, smoothstep(tl - 8.0, tl + 2.0, t))
	var rc: float = tl + MineSites.ROOM_R
	var dist: float = absf(u)
	if t > rc:
		dist = sqrt(u * u + (t - rc) * (t - rc))   # round back end
	var core: float = _mine_core_w(t)
	var bump: float = 1.0 - smoothstep(core, core + MineSites.MOUND_FALL, dist)
	return Vector2(hh * bump, bump)


## Levelled yard + mound of every cave, applied on top of the height `h` at x / z (called by _terrain_h).
## The yard is cut / filled to the cave floor and blends into the ground; the mound only ADDS earth (never cuts), so natural rises stay natural.
func _apply_mine_ground(x: float, z: float, h: float) -> float:
	for mm in _mine_mounds:
		var m: Dictionary = mm
		var o: Vector2 = m["o"]
		var dx: float = x - o.x
		var dz: float = z - o.y
		if dx * dx + dz * dz > MINE_REACH * MINE_REACH:
			continue
		var d: Vector2 = m["d"]
		var fy: float = m["fy"]
		var t: float = dx * d.x + dz * d.y
		var u: float = dz * d.x - dx * d.y
		var dt: float = maxf(maxf(-(MineSites.YARD_LEN + 4.0) - t, t - 3.0), 0.0)
		var du: float = maxf(absf(u) - MineSites.YARD_HALF_W, 0.0)
		var wy: float = 1.0 - smoothstep(0.0, MineSites.YARD_BLEND, sqrt(dt * dt + du * du))
		if wy > 0.0:
			h = lerpf(h, fy, wy)
		if t > 0.0:
			var hm: Vector2 = _mine_hm(t, u)
			if hm.y > 0.0:
				var s: float = smoothstep(0.0, 0.6, hm.y) * smoothstep(0.0, 14.0, t)
				h += maxf(0.0, (fy - h) * s + hm.x)
	return h


## Distance (m) from x / z to the nearest cave axis (yard in front of the portal ... end of the room). Used to keep trees and grass off the caves.
func _mine_axis_dist(x: float, z: float) -> float:
	var best: float = 1.0e9
	var q := Vector2(x, z)
	for mn in _mines:
		var mp: Vector3 = mn["mouth"]
		var dv: Vector3 = mn["dir"]
		var o := Vector2(mp.x, mp.z)
		var d := Vector2(dv.x, dv.z)
		var a: Vector2 = o - d * (MineSites.YARD_LEN + 4.0)
		var b: Vector2 = o + d * (MineSites.TUNNEL_LEN + MineSites.ROOM_R * 2.0)
		var ab: Vector2 = b - a
		var k: float = clampf((q - a).dot(ab) / maxf(ab.length_squared(), 0.001), 0.0, 1.0)
		best = minf(best, q.distance_to(a + ab * k))
	return best


## Floor height of a cave = the mean natural ground of its yard rectangle (so the yard is cut and filled about equally).
func _mine_yard_level(p: Vector2, d: Vector2) -> float:
	var pr := Vector2(-d.y, d.x)
	var sum: float = 0.0
	var cnt: int = 0
	for ti in range(5):
		for ui in range(5):
			var t: float = -(MineSites.YARD_LEN + 2.0) * float(ti) / 4.0
			var u: float = (float(ui) - 2.0) * MineSites.YARD_HALF_W * 0.5
			var q: Vector2 = p + d * t + pr * u
			sum += _terrain_h(q.x, q.y)
			cnt += 1
	return sum / float(cnt)


## One pass over the map. Returns every usable (position, direction) as a Dictionary with its measurements; the tiers of _mine_pick only filter them.
func _mine_scan() -> Array:
	_ms_n = int(round(HALF * 2.0 / MS_STEP)) + 1
	_ms_h.resize(_ms_n * _ms_n)
	for iz in range(_ms_n):
		await _fslice()
		var zz: float = float(iz) * MS_STEP - HALF
		for ix in range(_ms_n):
			_ms_h[iz * _ms_n + ix] = _terrain_h(float(ix) * MS_STEP - HALF, zz)
	var loosest: Dictionary = MINE_TIERS[MINE_TIERS.size() - 1]
	var out: Array = []
	var span: float = HALF - 90.0
	var n: int = int(floor(span * 2.0 / MS_CAND)) + 1
	var relief_cap: float = float(loosest["relief"]) + 6.0
	for iz in range(n):
		await _fslice()
		var z: float = -span + float(iz) * MS_CAND
		for ix in range(n):
			var x: float = -span + float(ix) * MS_CAND
			if _mine_hard_blocked(x, z):
				continue
			# quick test: is the ground around it flat at all?
			var lo: float = 1.0e9
			var hi: float = -1.0e9
			for a in [-30.0, 0.0, 30.0]:
				for b in [-30.0, 0.0, 30.0]:
					var hq: float = _ms_at(x + a, z + b)
					lo = minf(lo, hq)
					hi = maxf(hi, hq)
			if hi - lo > relief_cap:
				continue
			var p := Vector2(x, z)
			for k in range(MS_DIRS):
				var ang: float = float(k) * TAU / float(MS_DIRS)
				var e: Dictionary = _mine_eval(p, Vector2(cos(ang), sin(ang)), loosest)
				if not e.is_empty():
					out.append(e)
	return out


## Measures the footprint of a cave whose mouth is at p and whose tunnel runs along d. Returns {} when it can never fit (even in the loosest tier).
func _mine_eval(p: Vector2, d: Vector2, loosest: Dictionary) -> Dictionary:
	var pr := Vector2(-d.y, d.x)
	var tb: float = MineSites.TUNNEL_LEN + MineSites.ROOM_R * 2.0
	var fall: float = MineSites.MOUND_FALL
	var hs := PackedFloat32Array()
	var kinds := PackedInt32Array()   # 0 = yard, 1 = flat top of the mound, 2 = outer slope
	var meadow: float = 0.0
	var bclear: float = 1.0e9
	var t: float = -(MineSites.YARD_LEN + 6.0)
	while t <= tb + fall * 0.7:
		var cwt: float = 0.0
		var wmax: float = 12.0 + fall * 0.5
		if t >= 0.0:
			cwt = _mine_core_w(t)
			wmax = cwt + fall * 0.7
		var nu: int = int(wmax / 8.0)
		for ui in range(-nu, nu + 1):
			var u: float = float(ui) * 8.0
			var q: Vector2 = p + d * t + pr * u
			if _mine_hard_blocked(q.x, q.y):
				return {}
			meadow = maxf(meadow, _meadow_w(q.x, q.y))
			for st in _sites:
				var fr: float = float(st["free"])
				if fr > 0.0:
					var sp: Vector3 = st["pos"]
					bclear = minf(bclear, q.distance_to(Vector2(sp.x, sp.z)) - fr)
			hs.append(_ms_at(q.x, q.y))
			if t >= -MineSites.YARD_LEN and t <= 0.0 and absf(u) <= MineSites.YARD_HALF_W:
				kinds.append(0)
			elif t > 0.0 and t <= tb and absf(u) <= cwt:
				kinds.append(1)
			else:
				kinds.append(2)
		t += 8.0
	var ysum: float = 0.0
	var ycnt: int = 0
	var ylo: float = 1.0e9
	var yhi: float = -1.0e9
	for i in range(hs.size()):
		if kinds[i] == 0:
			ysum += hs[i]
			ycnt += 1
			ylo = minf(ylo, hs[i])
			yhi = maxf(yhi, hs[i])
	if ycnt == 0:
		return {}
	var fy: float = ysum / float(ycnt)
	var cmax: float = -1.0e9
	var cmin: float = 1.0e9
	var amin: float = 1.0e9
	var dev: float = 0.0
	for i in range(hs.size()):
		if kinds[i] == 1:
			cmax = maxf(cmax, hs[i] - fy)
			cmin = minf(cmin, hs[i] - fy)
		amin = minf(amin, hs[i] - fy)
		dev += absf(hs[i] - fy)
	dev /= float(hs.size())
	var yrel: float = yhi - ylo
	if fy < 3.0 or fy > 60.0 or yrel > float(loosest["yard"]) or cmax > float(loosest["relief"]) or cmin < -3.0 or amin < -4.5:
		return {}
	return {"p": p, "d": d, "fy": fy, "yrel": yrel, "cmax": cmax, "dev": dev, "meadow": meadow, "bclear": bclear,
		"score": -yrel * 4.0 - cmax - dev * 2.0}


## Greedy choice inside one tier: best score first, keeping the caves apart (mouths and axes).
func _mine_pick(cands: Array, tier: Dictionary) -> Array:
	var ok: Array = []
	for e in cands:
		var ed: Dictionary = e
		if float(ed["meadow"]) > float(tier["meadow"]) or float(ed["yrel"]) > float(tier["yard"]):
			continue
		if float(ed["bclear"]) < float(tier["bld"]) or float(ed["cmax"]) > float(tier["relief"]):
			continue
		ok.append(ed)
	ok.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) > float(b["score"]))
	var want: int = MineSites.SPOTS.size()
	var chosen: Array = []
	var gap: float = float(tier["gap"])
	for e in ok:
		var ed2: Dictionary = e
		var p: Vector2 = ed2["p"]
		var d: Vector2 = ed2["d"]
		var fits: bool = true
		for c in chosen:
			var cd: Dictionary = c
			var cp: Vector2 = cd["p"]
			if p.distance_to(cp) < gap:
				fits = false
				break
			var cdir: Vector2 = cd["d"]
			var near: float = 1.0e9
			for ta in [-8.0, 8.0, 24.0, 40.0]:
				for tc in [-8.0, 8.0, 24.0, 40.0]:
					near = minf(near, (p + d * float(ta)).distance_to(cp + cdir * float(tc)))
			if near < MINE_AXIS_GAP:
				fits = false
				break
		if fits:
			chosen.append(ed2)
			if chosen.size() >= want:
				break
	return chosen


## Called at the end of _build_height_grid (the grid is final except for this): for every cave
##   1. finds where the portal block ends (where the mountain is higher than its roof),
##   2. levels a flat yard in front of the portal to the cave floor,
##   3. removes the terrain cells that would block the tunnel (_holes; the same cells are skipped in the mesh AND the collision).
func _carve_mines() -> void:
	_holes.clear()
	var hw: float = MineSites.TUNNEL_W * 0.5
	var wo: float = hw + MineSites.SHELL_PAD
	for mn in _mines:
		var m: Dictionary = mn
		var mouth: Vector3 = m["mouth"]
		var dir: Vector3 = m["dir"]
		var d2 := Vector2(dir.x, dir.z)
		var pr := Vector2(-d2.y, d2.x)
		var o2 := Vector2(mouth.x, mouth.z)
		var floor_y: float = mouth.y
		var roof_y: float = floor_y + MineSites.TUNNEL_H + MineSites.SHELL_ROOF
		# 1. end of the portal block
		var t: float = 0.0
		while t < 30.0:
			var low: float = 1.0e9
			for us in [-wo, 0.0, wo]:
				var q: Vector2 = o2 + d2 * t + pr * float(us)
				low = minf(low, height_at(q.x, q.y))
			if low >= roof_y + 0.8:
				break
			t += 1.0
		var t_shell: float = clampf(t + 3.0, 6.0, MineSites.TUNNEL_LEN - 3.0)
		m["shell_end"] = t_shell
		# 2. flat yard (cut or fill to just under the cave floor so the portal floor never z-fights with it)
		var reach: float = wo + 8.0
		var far_t: float = MineSites.YARD_LEN + 9.0
		var corners: Array[Vector2] = [o2 + d2 * 3.0 + pr * reach, o2 + d2 * 3.0 - pr * reach,
			o2 - d2 * far_t + pr * reach, o2 - d2 * far_t - pr * reach]
		var min_p: Vector2 = corners[0]
		var max_p: Vector2 = corners[0]
		for cp in corners:
			min_p = Vector2(minf(min_p.x, cp.x), minf(min_p.y, cp.y))
			max_p = Vector2(maxf(max_p.x, cp.x), maxf(max_p.y, cp.y))
		var ix0: int = clampi(int(floor((min_p.x + HALF) / STEP)), 0, N - 1)
		var ix1: int = clampi(int(ceil((max_p.x + HALF) / STEP)), 0, N - 1)
		var iz0: int = clampi(int(floor((min_p.y + HALF) / STEP)), 0, N - 1)
		var iz1: int = clampi(int(ceil((max_p.y + HALF) / STEP)), 0, N - 1)
		for iz in range(iz0, iz1 + 1):
			for ix in range(ix0, ix1 + 1):
				var rel := Vector2(float(ix) * STEP - HALF, float(iz) * STEP - HALF) - o2
				var tt: float = rel.dot(d2)
				var uu: float = rel.dot(pr)
				var wu: float = 1.0 - smoothstep(wo + 1.0, wo + 7.0, absf(uu))
				var wf: float = smoothstep(-MineSites.YARD_LEN - 8.0, -MineSites.YARD_LEN, tt)
				var wb: float = 1.0 - smoothstep(0.5, 2.5, tt)
				var w: float = wu * wf * wb
				if w > 0.0:
					var gi: int = iz * N + ix
					_hg[gi] = lerpf(_hg[gi], floor_y - 0.05, w)
		# 3. cells that the tunnel would cut through
		var sh_a: Vector2 = o2 - d2 * MineSites.FRONT
		var sh_b: Vector2 = o2 + d2 * (t_shell + 2.0)
		var sh_min := Vector2(minf(sh_a.x, sh_b.x), minf(sh_a.y, sh_b.y)) - Vector2(wo + 3.0, wo + 3.0)
		var sh_max := Vector2(maxf(sh_a.x, sh_b.x), maxf(sh_a.y, sh_b.y)) + Vector2(wo + 3.0, wo + 3.0)
		var cx0: int = clampi(int(floor((sh_min.x + HALF) / STEP)), 0, N - 2)
		var cx1: int = clampi(int(ceil((sh_max.x + HALF) / STEP)), 0, N - 2)
		var cz0: int = clampi(int(floor((sh_min.y + HALF) / STEP)), 0, N - 2)
		var cz1: int = clampi(int(ceil((sh_max.y + HALF) / STEP)), 0, N - 2)
		for cz in range(cz0, cz1 + 1):
			for cx in range(cx0, cx1 + 1):
				var cc := Vector2((float(cx) + 0.5) * STEP - HALF, (float(cz) + 0.5) * STEP - HALF) - o2
				var tc: float = cc.dot(d2)
				var uc: float = cc.dot(pr)
				if absf(uc) > hw + 1.5 or tc < -MineSites.FRONT + 1.5 or tc > t_shell - 1.0:
					continue
				var lowest: float = minf(minf(_hg[cz * N + cx], _hg[cz * N + cx + 1]), minf(_hg[(cz + 1) * N + cx], _hg[(cz + 1) * N + cx + 1]))
				if tc > 0.5 and lowest >= floor_y + MineSites.TUNNEL_H + 0.4:
					continue
				_holes[cz * (N - 1) + cx] = true


func _setup_mine_roads() -> void:
	if _road_pts_all.is_empty():
		return
	for mn in _mines:
		await _fslice()
		var m: Dictionary = mn
		var mouth: Vector3 = m["mouth"]
		var dir: Vector3 = m["dir"]
		var d2 := Vector2(dir.x, dir.z).normalized()
		var base: Vector2 = Vector2(mouth.x, mouth.z) - d2 * (MineSites.YARD_LEN + 3.0)
		var perp := Vector2(-d2.y, d2.x)
		var used_targets: Array[Vector2] = []
		var total_len: float = 0.0
		var made: int = 0
		for attempt in range(MINE_ROADS_PER_CAVE * 3):
			await _fslice()
			if made >= MINE_ROADS_PER_CAVE:
				break
			# start side-step: the 2nd / 3rd road leave the yard to the left / right so they do not share the first road
			var side: float = 0.0
			if made == 1:
				side = -1.0
			elif made >= 2:
				side = 1.0
			var start: Vector2 = base + perp * side * 5.0
			var heading: Vector2 = (-d2 + perp * side * 0.6).normalized()
			var path: Array = []
			var tgt := Vector2.ZERO
			for g in MINE_ROAD_GRADES:
				var res: Dictionary = _mine_road_path(start, heading, mouth.y - 0.05, used_targets, g)
				if not res.is_empty():
					path = res["path"]
					tgt = res["target"]
					break
			if path.size() < 3:
				# nothing found for this attempt: ask for a farther target next time (the used list grows)
				if made == 0 and attempt >= 2:
					path = _mine_road_straight(start, mouth.y - 0.05)
					if path.size() >= 3:
						var lv: Vector3 = path[path.size() - 1]
						tgt = Vector2(lv.x, lv.y)
				if path.size() < 3:
					continue
			used_targets.append(tgt)
			total_len += _stamp_mine_road(path, mouth.y - 0.05)
			made += 1
		m["road_len"] = total_len
		m["road_count"] = made
		if made == 0:
			push_warning("MountainForest: no access road found for cave " + String(m.get("id", "?")))
		else:
			print("MountainForest: cave ", m.get("id", "?"), " has ", made, " access road(s), ", snappedf(total_len, 1.0), " m")


## Last resort: a straight, levelled ramp from the yard to the nearest normal road point (any grade) so the cave is never closed.
func _mine_road_straight(start: Vector2, floor_y: float) -> Array:
	var best: Vector2 = _road_pts_all[0]
	var bd: float = 1.0e12
	for rp in _road_pts_all:
		var dd: float = start.distance_squared_to(rp)
		if dd < bd:
			bd = dd
			best = rp
	var out: Array = []
	var dist: float = start.distance_to(best)
	var n: int = maxi(int(dist / MINE_ROAD_STEP), 2)
	var end_h: float = _road_h[_grid_i(best.x, best.y)]
	for i in range(n + 1):
		var k: float = float(i) / float(n)
		var q: Vector2 = start.lerp(best, k)
		out.append(Vector3(q.x, q.y, lerpf(floor_y, end_h, k)))
	return out


## Smooths a found path and stamps it into the road grids. Returns the length (m).
func _stamp_mine_road(path: Array, floor_y: float) -> float:
	var pts := PackedVector2Array()
	var hs := PackedFloat32Array()
	for e in path:
		var ev: Vector3 = e
		pts.append(Vector2(ev.x, ev.y))
		hs.append(ev.z)
	var cnt: int = pts.size()
	# round off the zigzag of the walk (the first and last points stay)
	for _pass in range(2):
		var tmp: PackedVector2Array = pts.duplicate()
		for i in range(1, cnt - 1):
			pts[i] = (tmp[i - 1] + tmp[i] * 2.0 + tmp[i + 1]) * 0.25
	# smooth the height profile, the cave end stays at the cave floor
	for _pass in range(2):
		var tmp2: PackedFloat32Array = hs.duplicate()
		for i in range(cnt):
			var sum: float = 0.0
			var c: int = 0
			for k in range(maxi(0, i - 3), mini(cnt - 1, i + 3) + 1):
				sum += tmp2[k]
				c += 1
			hs[i] = sum / float(c)
	for i in range(cnt):
		hs[i] = lerpf(floor_y, hs[i], smoothstep(0.0, 24.0, float(i) * MINE_ROAD_STEP))
	for i in range(cnt):
		_stamp(_road_w, _road_h, pts[i].x, pts[i].y, MINE_ROAD_CORE, MINE_ROAD_RADIUS, hs[i])
	return float(cnt) * MINE_ROAD_STEP


## Is this point inside the cleared area of a landmark building (no caves; those are handled by the yard itself)?
func _building_near(q: Vector2, extra: float) -> bool:
	for st in _sites:
		var fr: float = float(st["free"]) + extra
		var p: Vector3 = st["pos"]
		if fr > 0.0 and (q.x - p.x) * (q.x - p.x) + (q.y - p.z) * (q.y - p.z) < fr * fr:
			return true
	return false


## Walks from `start` (heading `heading`) to the nearest normal road. Returns Array of Vector3(x, z, road height).
## Each step tries headings from -90 to +90 degrees around the direction to the target and takes the best: small turn, little cut / fill,
## grade within MINE_ROAD_GRADE, no water, not back over its own path.
func _mine_road_path(start: Vector2, heading: Vector2, start_h: float, avoid: Array[Vector2] = [], grade: float = MINE_ROAD_GRADE) -> Dictionary:
	var out: Array = [Vector3(start.x, start.y, start_h)]
	var pos: Vector2 = start
	var cur_h: float = start_h
	var head: Vector2 = heading.normalized()
	var max_dh: float = grade * MINE_ROAD_STEP
	for it in range(700):
		# nearest normal road sample (not near a road point another road of this cave already ends at)
		var target: Vector2 = _road_pts_all[0]
		var best_d: float = 1.0e12
		for rp in _road_pts_all:
			var skip: bool = false
			for av in avoid:
				if rp.distance_squared_to(av) < MINE_ROAD_MIN_SEP * MINE_ROAD_MIN_SEP:
					skip = true
					break
			if skip:
				continue
			var dd: float = pos.distance_squared_to(rp)
			if dd < best_d:
				best_d = dd
				target = rp
		if best_d > 1.0e11:
			return {}
		if best_d < 9.0 * 9.0:
			out.append(Vector3(target.x, target.y, _road_h[_grid_i(target.x, target.y)]))
			return {"path": out, "target": target}
		var to_t: Vector2 = (target - pos).normalized()
		var found: bool = false
		var best_score: float = 1.0e12
		var best_q: Vector2 = pos
		var best_nh: float = cur_h
		for relax in range(3):
			var max_mis: float = 6.0 if relax == 0 else (16.0 if relax == 1 else 40.0)
			for k in range(-6, 7):
				var ang: float = deg_to_rad(15.0 * float(k))
				var cd: Vector2 = to_t.rotated(ang)
				var q: Vector2 = pos + cd * MINE_ROAD_STEP
				if absf(q.x) > HALF - 30.0 or absf(q.y) > HALF - 30.0:
					continue
				if _lake_e(q.x, q.y) < 1.4 or _riv_wide[_grid_i(q.x, q.y)] > 0.12 or _building_near(q, 3.0):
					continue
				var th: float = _terrain_h(q.x, q.y)
				var nh: float = cur_h + clampf(th - cur_h, -max_dh, max_dh)
				var mis: float = absf(nh - th)
				if mis > max_mis:
					continue
				var score: float = absf(ang) * 1.0 + mis * 0.35 + absf(cd.angle_to(head)) * 0.9
				# not back over its own path
				for j in range(maxi(0, out.size() - 40), maxi(0, out.size() - 4)):
					var ov: Vector3 = out[j]
					if Vector2(ov.x, ov.y).distance_squared_to(q) < (MINE_ROAD_STEP * 1.6) * (MINE_ROAD_STEP * 1.6):
						score += 5.0
						break
				if score < best_score:
					best_score = score
					best_q = q
					best_nh = nh
					found = true
			if found:
				break
		if not found:
			return {}
		head = (best_q - pos).normalized()
		pos = best_q
		cur_h = best_nh
		out.append(Vector3(pos.x, pos.y, cur_h))
	return {}


## Builds the cave meshes + collision (MineBuilder.gd). Not in the small menu preview.
func _build_mines(preview: bool) -> void:
	if preview or _mines.is_empty() or get_node_or_null("Mines") != null:
		return
	var mb := MineBuilder.new()
	mb.name = "Mines"
	mb.map = self
	add_child(mb)
