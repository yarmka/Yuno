extends "res://world/maps/mine/MineTunnels.gd"


# ───────────────────────────── look of the caves: timber, rails, lanterns, rocks (section 12) ─────────────────────────────

func _make_extra_materials() -> void:
	_rock_mat = StandardMaterial3D.new()
	_rock_mat.vertex_color_use_as_albedo = true
	_rock_mat.roughness = 0.92
	if _tex_out != null:
		_rock_mat.albedo_texture = _tex_out
	_wood_mat = StandardMaterial3D.new()
	_wood_mat.albedo_color = Color(0.47, 0.27, 0.12)
	_wood_mat.roughness = 0.85
	_plank_mat = StandardMaterial3D.new()
	_plank_mat.albedo_color = Color(0.80, 0.48, 0.20)
	_plank_mat.roughness = 0.8
	_iron_mat = StandardMaterial3D.new()
	_iron_mat.albedo_color = Color(0.30, 0.31, 0.33)
	_iron_mat.metallic = 0.6
	_iron_mat.roughness = 0.5
	_glow_mat = StandardMaterial3D.new()
	_glow_mat.albedo_color = Color(1.0, 0.75, 0.35)
	_glow_mat.emission_enabled = true
	_glow_mat.emission = Color(1.0, 0.68, 0.28)
	_glow_mat.emission_energy_multiplier = 2.6


func _add_lump_surface(mesh: ArrayMesh) -> void:
	if _lumps.v.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _lumps.v
	arrays[Mesh.ARRAY_NORMAL] = _lumps.n
	arrays[Mesh.ARRAY_COLOR] = _lumps.c
	arrays[Mesh.ARRAY_TEX_UV] = _lumps.uv
	arrays[Mesh.ARRAY_INDEX] = _lumps.idx
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, _rock_mat)


## Lantern lights only burn in the cave the player is in.
func _set_lamps(found: String) -> void:
	if found == _last_found:
		return
	_last_found = found
	for cv in _caves:
		var c: Dictionary = cv
		var on: bool = String(c["id"]) == found
		for l in c["lamps"]:
			(l as Node3D).visible = on


## Axis-aligned (cave frame) box: centre (t, u, y), half sizes along t / u / y.
func _bx(acc: MeshAcc, t: float, u: float, y: float, ht: float, hu: float, hy: float) -> void:
	acc.box(_P(t, u, y), _d * ht, Vector3.UP * hy, _pr * hu)


## Box along an arbitrary long axis `lng` (half vector); thickness hb across the tunnel direction, hc in the remaining direction.
func _bar(acc: MeshAcc, c: Vector3, lng: Vector3, hb: float, hc: float) -> void:
	var side: Vector3 = lng.cross(_d)
	if side.length_squared() < 1.0e-6:
		side = lng.cross(_pr)
	side = side.normalized()
	var other: Vector3 = lng.cross(side).normalized()
	acc.box(c, side * hb, lng, other * hc)


func _lantern(top: Vector3) -> Vector3:
	_iron.box(top - Vector3.UP * 0.18, _d * 0.012, Vector3.UP * 0.18, _pr * 0.012)   # chain
	var body: Vector3 = top - Vector3.UP * 0.55
	_iron.box(body + Vector3.UP * 0.2, _d * 0.13, Vector3.UP * 0.04, _pr * 0.13)     # cap
	_glow.box(body, _d * 0.09, Vector3.UP * 0.16, _pr * 0.09)                        # glass
	_iron.box(body - Vector3.UP * 0.19, _d * 0.12, Vector3.UP * 0.03, _pr * 0.12)    # base
	return body


func _rails(t_a: float, t_b: float) -> void:
	for s in [-1.0, 1.0]:
		_bx(_iron, (t_a + t_b) * 0.5, s * 0.62, 0.11, (t_b - t_a) * 0.5, 0.04, 0.04)
	var t: float = t_a + 0.3
	while t < t_b:
		_bx(_sleep, t, 0.0, 0.045, 0.1, 0.9, 0.045)
		t += 0.85


## Ore cart standing on the ground (open tub, 4 wheels, a heap of the cave's ore).
func _cart(t: float, u: float, y0: float) -> void:
	_bx(_iron, t, u, y0 + 0.38, 0.62, 0.42, 0.04)
	for s in [-1.0, 1.0]:
		_bx(_iron, t + s * 0.6, u, y0 + 0.62, 0.03, 0.42, 0.26)
		_bx(_iron, t, u + s * 0.4, y0 + 0.62, 0.62, 0.03, 0.26)
		for s2 in [-1.0, 1.0]:
			_bx(_iron, t + s * 0.4, u + s2 * 0.47, y0 + 0.17, 0.17, 0.03, 0.17)
	for k in range(7):
		var ang: float = _rng.randf() * TAU
		var sz: float = _rng.randf_range(0.10, 0.19)
		var ex: Vector3 = (_d * cos(ang) + _pr * sin(ang)) * sz
		var ez: Vector3 = (-_d * sin(ang) + _pr * cos(ang)) * sz
		_ore.box(_P(t + _rng.randf_range(-0.4, 0.4), u + _rng.randf_range(-0.25, 0.25), y0 + 0.68 + _rng.randf() * 0.1), ex, Vector3.UP * sz, ez)


func _crate(t: float, u: float, y0: float, sz: float) -> void:
	_plank.box(_P(t, u, y0 + sz), _d * sz, Vector3.UP * sz, _pr * sz)
	_wood.box(_P(t, u, y0 + sz), _d * (sz + 0.02), Vector3.UP * 0.04, _pr * (sz + 0.02))   # the band around the middle


func _ladder(s: float, t_foot: float, u: float) -> void:
	var b: float = 0.17
	var lng: Vector3 = (Vector3.UP * cos(b) + _d * sin(b)) * 2.85
	var foot: Vector3 = _P(t_foot, u, -0.2)
	for r in [-1.0, 1.0]:
		_bar(_wood, foot + lng + _pr * (0.33 * r), lng, 0.06, 0.06)
	for i in range(1, 13):
		var f: float = float(i) / 13.0
		var c: Vector3 = foot + lng * (2.0 * f)
		_wood.box(c, _d * 0.04, Vector3.UP * 0.04, _pr * 0.33)


## Everything that is not the bare rock tube: returns the positions of the lantern lights of this cave.
func _decor(mn: Dictionary, hw: float, wo: float, roof: float, t0: float, len_t: float) -> Array:
	_rng.seed = hash(String(mn["id"]))
	var idx: int = _cave_idx
	_cave_idx += 1
	var roof_style: int = idx % 3                                   # 0 flat canopy, 1 gable roof, 2 hut with side walls
	var sign_style: int = (idx + 1 + int(_rng.randi() % 2)) % 3     # 0 board with pickaxes, 1 ore plaque, 2 none (two lanterns)
	var lad: int = int(_rng.randi() % 3)                            # 0 none, 1 left, 2 right
	var cart: int = int(_rng.randi() % 3)
	if cart != 0 and cart == lad:
		cart = 3 - cart
	var boulders: int = 2 + int(_rng.randi() % 3)
	var lantern_out: bool = _rng.randf() < 0.7
	var crates: bool = _rng.randf() < 0.55
	var kf: float = _rng.randf_range(0.9, 1.15)
	var lamps: Array = []

	# ── inside: timber frames, rails, lanterns, small rocks along the walls
	_rails(t0 - 5.5, len_t + 7.4)
	var frames: Array[float] = [3.0, 7.5, 12.0, 16.5, 20.5]
	for fi in range(frames.size()):
		var ft: float = frames[fi]
		for s in [-1.0, 1.0]:
			_bx(_wood, ft, s * (hw - 0.2), 1.35, 0.17, 0.17, 1.35)
			var lng: Vector3 = (-_pr * s + Vector3.UP).normalized() * 0.33
			_bar(_wood, _P(ft, s * 1.515, 2.225), lng, 0.09, 0.09)
		_bx(_wood, ft, 0.0, 2.62, 0.2, hw - 0.08, 0.17)
		var side: float = 1.0 if fi % 2 == 0 else -1.0
		var body: Vector3 = _lantern(_P(ft, side * 1.15, 2.45))
		lamps.append(body)
	for k in range(6):
		var ts: float = 2.0 + float(k) * 3.6
		var sd: float = 1.0 if k % 2 == 0 else -1.0
		_lumps.add(_P(ts, sd * (hw - 0.3), 0.1), 0.55 * kf, 0.4, 0.7, _rng.randf() * TAU, _rng.randf() * 50.0, false, 0.7)
	# room: four timber props, the end of the rails with a loaded cart
	var rc: Vector3 = _o + _d * (len_t + MineSites.ROOM_R)
	for ang in [1.15, 2.25, 4.05, 5.15]:
		var pp: Vector3 = rc + (-_d * cos(ang) + _pr * sin(ang)) * 5.0
		_wood.box(Vector3(pp.x, _o.y + MineSites.ROOM_H * 0.5, pp.z), _d * 0.2, Vector3.UP * (MineSites.ROOM_H * 0.5), _pr * 0.2)
		_wood.box(Vector3(pp.x, _o.y + MineSites.ROOM_H - 0.18, pp.z), _d * 0.5, Vector3.UP * 0.18, _pr * 0.5)
	_cart(len_t + 6.8, 0.0, 0.0)
	_crate(len_t + 9.8, 1.4, 0.0, 0.4)

	# ── outside: rocks all around the portal (the portal block is the solid core)
	var rk: float = kf
	for s in [-1.0, 1.0]:
		var tt: float = t0 + 0.8
		while tt < t0 + 13.0:
			var ry: float = _rng.randf_range(1.6, 2.5) * rk
			var rx: float = minf(_rng.randf_range(1.9, 2.4) * rk, 2.4)
			var rz: float = _rng.randf_range(1.8, 2.5) * rk
			var yc: float = _rng.randf_range(1.2, 3.8)
			_lumps.add(_P(tt, s * (wo - 0.3 + _rng.randf_range(-0.2, 0.3)), yc), rx, ry, rz, _rng.randf() * TAU, _rng.randf() * 90.0, true, 1.0)
			tt += _rng.randf_range(2.6, 3.4)
	var tt2: float = t0 + 1.0
	while tt2 < t0 + 13.0:
		var ry2: float = _rng.randf_range(1.8, 2.6) * rk
		var yc2: float = maxf(roof + _rng.randf_range(0.0, 1.2), 4.8 + ry2 * 1.05)
		_lumps.add(_P(tt2, _rng.randf_range(-3.2, 3.2), yc2), _rng.randf_range(2.2, 3.3) * rk, ry2, _rng.randf_range(2.2, 3.2) * rk, _rng.randf() * TAU, _rng.randf() * 90.0, true, 1.0)
		tt2 += _rng.randf_range(2.8, 3.6)
	_lumps.add(_P(t0 + 2.4, -2.3 * rk, roof + 1.3), 2.6 * rk, 2.0 * rk, 2.5 * rk, _rng.randf() * TAU, _rng.randf() * 90.0, true, 1.05)   # high rocks above the entrance
	_lumps.add(_P(t0 + 2.6, 2.4 * rk, roof + 1.6), 2.9 * rk, 2.4 * rk, 2.6 * rk, _rng.randf() * TAU, _rng.randf() * 90.0, true, 0.95)
	for k in range(boulders):   # boulders in the yard beside the entrance
		var sb: float = 1.0 if _rng.randf() < 0.5 else -1.0
		var br: float = _rng.randf_range(0.6, 1.4)
		_lumps.add(_P(t0 - _rng.randf_range(1.5, 6.0), sb * _rng.randf_range(5.0, 8.5), br * 0.35), br * 1.2, br * 0.9, br, _rng.randf() * TAU, _rng.randf() * 90.0, true, 1.0)

	# ── outside: timber entrance
	var tp: float = t0 - 0.45
	for s in [-1.0, 1.0]:
		_bx(_wood, tp, s * (hw + 0.32), 2.27, 0.28, 0.28, 2.67)
		var lng2: Vector3 = (-_pr * s * 0.77 + Vector3.UP * 0.8).normalized() * 0.55
		_bar(_wood, _P(tp, s * (hw - 0.065), 4.4), lng2, 0.1, 0.1)
	_bx(_wood, tp, 0.0, 5.1, 0.30, hw + 0.75, 0.26)

	var sign_y: float = 6.35
	match roof_style:
		0:   # flat canopy of planks on three logs, tilted a little to the front
			var a0: float = 0.12
			var exd: Vector3 = _d * cos(a0) + Vector3.UP * sin(a0)
			var eyd: Vector3 = Vector3.UP * cos(a0) - _d * sin(a0)
			var half_w: float = hw + 1.7
			var n_pl: int = 7
			var pw: float = half_w / float(n_pl)
			for i in range(n_pl):
				var uc: float = -half_w + pw * (2.0 * float(i) + 1.0)
				var ln: float = 1.9 + _rng.randf_range(-0.25, 0.1)
				_plank.box(_P(t0 - 1.3, uc, 5.5 + _rng.randf_range(-0.03, 0.03)) + exd * 0.0, exd * ln, eyd * 0.09, _pr * (pw - 0.015))
			for lu in [-(hw + 1.2), 0.0, hw + 1.2]:
				_wood.box(_P(t0 - 1.2, lu, 5.22), exd * 1.85, eyd * 0.17, _pr * 0.17)
		1:   # gable roof
			var ag: float = atan(1.1 / (hw + 1.6))
			for s in [-1.0, 1.0]:
				var wdir: Vector3 = _pr * s * cos(ag) - Vector3.UP * sin(ag)
				var ndir: Vector3 = Vector3.UP * cos(ag) + _pr * s * sin(ag)
				_plank.box(_P(t0 - 1.2, s * 1.85, 5.85), _d * 1.9, ndir * 0.1, wdir * ((hw + 1.6) / cos(ag) * 0.5))
			_bx(_wood, t0 - 1.2, 0.0, 6.45, 1.95, 0.12, 0.12)   # ridge beam
			sign_y = 7.45
		_:   # hut: side walls of vertical planks + a roof that falls to one side
			var lean: float = 0.14 if _rng.randf() < 0.5 else -0.14
			var wdir2: Vector3 = _pr * cos(lean) + Vector3.UP * sin(lean)
			var ndir2: Vector3 = Vector3.UP * cos(lean) - _pr * sin(lean)
			_plank.box(_P(t0 - 1.3, 0.0, 5.55), _d * 2.0, ndir2 * 0.1, wdir2 * (hw + 1.9))
			for s in [-1.0, 1.0]:
				for i in range(6):
					var tpl: float = t0 - 0.55 - float(i) * 0.43
					_plank.box(_P(tpl, s * (hw + 1.5), 2.6), _d * 0.2, Vector3.UP * (2.45 + _rng.randf_range(-0.2, 0.15)), _pr * 0.05)
				_bx(_wood, t0 - 1.5, s * (hw + 1.5), 5.3, 1.15, 0.1, 0.1)
				_bx(_wood, t0 - 2.6, s * (hw + 1.5), 2.6, 0.12, 0.12, 2.6)

	match sign_style:
		0:   # three planks with two crossed pickaxes (like the reference picture)
			for i in range(3):
				_plank.box(_P(t0 - 0.5, 0.0, sign_y + (float(i) - 1.0) * 0.42), _d * 0.3, Vector3.UP * 0.19, _pr * 1.45)
			for s in [-1.0, 1.0]:
				var lg: Vector3 = (_pr * s * 0.75 + Vector3.UP * 0.8).normalized() * 0.62
				var hc: Vector3 = _P(t0 - 0.85, 0.0, sign_y)
				_bar(_wood, hc, lg, 0.04, 0.04)
				_bar(_iron, hc + lg * 0.92, lg.cross(_d).normalized() * 0.3, 0.05, 0.06)
		1:   # a wide plank with the ore of the cave
			_plank.box(_P(t0 - 0.5, 0.0, sign_y), _d * 0.3, Vector3.UP * 0.5, _pr * 1.1)
			_wood.box(_P(t0 - 0.85, 0.0, sign_y), _d * 0.04, Vector3.UP * 0.58, _pr * 1.2)
			var ex: Vector3 = (_pr + Vector3.UP).normalized() * 0.28
			var ez: Vector3 = (_pr - Vector3.UP).normalized() * 0.28
			_ore.box(_P(t0 - 0.95, 0.0, sign_y), _d * 0.06, ex, ez)
		_:   # no board: two lanterns on the lintel
			for s in [-1.0, 1.0]:
				_lantern(_P(t0 - 1.0, s * (hw - 0.2), 5.0))

	if lantern_out:
		for s in [-1.0, 1.0]:
			if _rng.randf() < 0.6 or s > 0.0:
				_bx(_wood, tp - 0.3, s * (hw + 0.85), 3.65, 0.35, 0.05, 0.05)
				_lantern(_P(tp - 0.55, s * (hw + 0.85), 3.9))
				break
	if lad != 0:
		var ls: float = -1.0 if lad == 1 else 1.0
		_ladder(ls, t0 - 1.5, ls * (wo - 0.9))
	if cart != 0:
		var cs: float = -1.0 if cart == 1 else 1.0
		_cart(t0 - 4.4, cs * (hw + 2.3), 0.0)
	if crates:
		var cs2: float = 1.0 if cart == 1 or (cart == 0 and lad == 1) else -1.0
		_crate(t0 - 2.2, cs2 * (hw + 2.4), 0.0, 0.42)
		_crate(t0 - 2.9, cs2 * (hw + 2.0), 0.0, 0.32)
	return lamps
