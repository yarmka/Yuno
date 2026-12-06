extends "res://world/maps/mine/MineCore.gd"


## Point of the cave frame -> world.
func _P(t: float, u: float, y: float) -> Vector3:
	return _o + _d * t + _pr * u + Vector3.UP * y


## Height of the tunnel opening at sideways position u (0 outside the opening).
func _open_y(u: float) -> float:
	var hw: float = MineSites.TUNNEL_W * 0.5
	if absf(u) >= hw:
		return MineSites.ARCH_WALL
	var k: float = u / hw
	return MineSites.ARCH_WALL + (MineSites.TUNNEL_H - MineSites.ARCH_WALL) * sqrt(maxf(0.0, 1.0 - k * k))


func _build_one(mn: Dictionary) -> void:
	_o = mn["mouth"]
	_d = mn["dir"]
	_d.y = 0.0
	_d = _d.normalized()
	_pr = Vector3(-_d.z, 0.0, _d.x)
	_acc = MeshAcc.new()
	_ext = MeshAcc.new()
	if _noise == null:
		_noise = FastNoiseLite.new()
		_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
		_noise.fractal_octaves = 3
		_noise.frequency = 0.38
	_noise.seed = hash(String(mn["id"]))
	var hw: float = MineSites.TUNNEL_W * 0.5
	var wo: float = hw + MineSites.SHELL_PAD
	var roof: float = MineSites.TUNNEL_H + MineSites.SHELL_ROOF
	var t_front: float = -MineSites.FRONT
	var len_t: float = float(mn["tunnel_len"])
	var t_shell: float = float(mn.get("shell_end", 12.0))

	# The round room touches the straight tunnel only at one point (t = len_t, u = 0); at the tunnel's side walls the circle is further in
	# (sqrt(r^2 - hw^2) instead of r). So the tunnel is run on to t_join, the exact place where the circle is as wide as the tunnel, and the
	# room ring starts / ends right there: floor, walls and ceiling meet edge to edge, with no slit (section 3: gap fix).
	var t_join: float = _join_t(len_t, hw)
	_tube(t_front, t_join, hw)
	_portal_block(t_front, t_shell, wo, roof, hw)
	_room(len_t, hw)

	_wood = MeshAcc.new()
	_plank = MeshAcc.new()
	_sleep = MeshAcc.new()
	_iron = MeshAcc.new()
	_glow = MeshAcc.new()
	_ore = MeshAcc.new()
	_lumps = LumpAcc.new()
	var lamp_pos: Array = _decor(mn, hw, wo, roof, t_front, len_t)   # timber, rails, lanterns, rocks, entrance variants

	var mesh := ArrayMesh.new()
	var inner_mat := ShaderMaterial.new()
	inner_mat.shader = ROCK_SHADER
	inner_mat.set_shader_parameter("use_tex", _tex != null)
	if _tex != null:
		inner_mat.set_shader_parameter("albedo_tex", _tex)
	_add_surface(mesh, _acc, inner_mat)   # surface 0: inside (dark)
	_add_surface(mesh, _ext, _mat)        # surface 1: outside of the portal block (sunlit)
	_add_lump_surface(mesh)               # rocks (moss on top)
	_add_surface(mesh, _wood, _wood_mat)
	_add_surface(mesh, _plank, _plank_mat)
	_add_surface(mesh, _sleep, _wood_mat)
	_add_surface(mesh, _iron, _iron_mat)
	_add_surface(mesh, _glow, _glow_mat)
	var ore_mat := StandardMaterial3D.new()
	ore_mat.albedo_color = MineSites.KINDS[String(mn["kind"])]["color"]
	ore_mat.metallic = 0.55
	ore_mat.roughness = 0.35
	_add_surface(mesh, _ore, ore_mat)

	var root := Node3D.new()
	root.name = "Cave_" + String(mn["id"])
	root.set_meta("mine_id", String(mn["id"]))
	root.set_meta("kind", String(mn["kind"]))
	root.set_meta("mouth", _o)
	root.set_meta("dir", _d)
	root.set_meta("room", mn["room"])
	add_child(root)
	inner_mat.set_shader_parameter("mouth_pos", root.to_global(_o))
	inner_mat.set_shader_parameter("mouth_dir", (root.global_transform.basis * _d).normalized())
	var lamps: Array = []
	for lp in lamp_pos:   # warm lantern lights, on only while the player is inside this cave (one per frame, no helmet lamp)
		var ol := OmniLight3D.new()
		ol.position = lp
		ol.light_color = Color(1.0, 0.72, 0.38)
		ol.light_energy = 1.4
		ol.omni_range = 8.0
		ol.shadow_enabled = false
		ol.visible = false
		root.add_child(ol)
		lamps.append(ol)
	_caves.append({"id": String(mn["id"]), "mouth": _o, "dir": _d, "pr": _pr, "room": mn["room"], "len": len_t, "hw": hw, "lamps": lamps})

	var veins := MineVeins.new()   # ore veins on the wall of the end room (section 5)
	veins.name = "Veins"
	veins.setup(String(mn["id"]), String(mn["kind"]), mn["room"], _d, _pr)
	root.add_child(veins)

	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 260.0
	root.add_child(mi)

	var body := StaticBody3D.new()
	body.name = "Body"
	body.set_meta("surface", "concrete")
	root.add_child(body)
	var faces := PackedVector3Array()
	faces.append_array(_acc.v)
	faces.append_array(_ext.v)
	faces.append_array(_wood.v)
	faces.append_array(_plank.v)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	cs.shape = shape
	body.add_child(cs)
	for hl in _lumps.hulls:   # convex collision of the big outside rocks
		var cx := ConvexPolygonShape3D.new()
		cx.points = hl
		var ccs := CollisionShape3D.new()
		ccs.shape = cx
		body.add_child(ccs)
	_acc = null
	_ext = null
	_wood = null
	_plank = null
	_sleep = null
	_iron = null
	_glow = null
	_ore = null
	_lumps = null


func _add_surface(mesh: ArrayMesh, acc: MeshAcc, mat: Material) -> void:
	if acc.v.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = acc.v
	arrays[Mesh.ARRAY_NORMAL] = acc.n
	arrays[Mesh.ARRAY_TEX_UV] = acc.uv
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, mat)


## Cross-section of the tunnel opening (u, y), left floor corner -> up the wall -> over the arch -> right floor corner. Shared by the tube,
## the room doorway and the portal lip, so all of them meet edge to edge.
func _profile(hw: float) -> Array[Vector2]:
	var aw: float = MineSites.ARCH_WALL
	var pts: Array[Vector2] = []
	pts.append(Vector2(-hw, 0.0))
	pts.append(Vector2(-hw, aw * 0.5))
	pts.append(Vector2(-hw, aw))
	var steps: int = MineSites.ARCH_STEPS
	for i in range(1, steps):
		var a: float = PI - PI * float(i) / float(steps)
		pts.append(Vector2(hw * cos(a), aw + (MineSites.TUNNEL_H - aw) * sin(a)))
	pts.append(Vector2(hw, aw))
	pts.append(Vector2(hw, aw * 0.5))
	pts.append(Vector2(hw, 0.0))
	return pts


## Inner surface of the tunnel (floor, rough walls, arch ceiling) from t0 to t1. The walls are carved outwards by noise (never inwards, so props
## never sink into the rock); the floor stays flat and both ends fade back to the clean profile so the portal lip and the room doorway fit exactly.
func _tube(t0: float, t1: float, hw: float) -> void:
	var pts: Array[Vector2] = _profile(hw)
	var rings: Array = []
	var refs := PackedVector3Array()
	var n_rows: int = maxi(int(ceil((t1 - t0) / 1.25)), 2)
	for i in range(n_rows + 1):
		var t: float = lerpf(t0, t1, float(i) / float(n_rows))
		var wt: float = smoothstep(0.0, 2.5, t - t0) * smoothstep(0.0, 2.5, t1 - t)
		var ring := PackedVector3Array()
		for k in range(pts.size()):
			var p: Vector2 = pts[k]
			var base: Vector3 = _P(t, p.x, p.y)
			var wy: float = smoothstep(0.0, 0.9, p.y)
			if wt > 0.0 and wy > 0.0:
				var dir2: Vector2 = Vector2(p.x, p.y - 1.6).normalized()
				var amt: float = (0.5 + 0.5 * _noise.get_noise_3d(base.x, base.y, base.z)) * 0.34 * wt * wy
				p = p + dir2 * amt
			ring.append(_P(t, p.x, p.y))
		rings.append(ring)
		refs.append(_P(t, 0.0, 1.6))
	_acc.grid(rings, refs, false, 1.0 / MineSites.UV_TILE)
	for i in range(n_rows):
		var ta: float = lerpf(t0, t1, float(i) / float(n_rows))
		var tb: float = lerpf(t0, t1, float(i + 1) / float(n_rows))
		_acc.quad(_P(ta, -hw, 0.0), _P(tb, -hw, 0.0), _P(tb, hw, 0.0), _P(ta, hw, 0.0), Vector3.UP)


## Flat wall in the plane t = tpos: solid from the tunnel opening (the same profile as the tube) up to top_y, and beside the opening from bottom_y up to top_y.
## `want` = the side that is visible. outer_w = half width of the wall (>= hw).
func _wall_with_opening(acc: MeshAcc, tpos: float, want: Vector3, top_y: float, outer_w: float, bottom_y: float, hw: float) -> void:
	var pts: Array[Vector2] = _profile(hw)
	for k in range(2, pts.size() - 3):
		var p0: Vector2 = pts[k]
		var p1: Vector2 = pts[k + 1]
		acc.quad(_P(tpos, p0.x, p0.y), _P(tpos, p1.x, p1.y), _P(tpos, p1.x, top_y), _P(tpos, p0.x, top_y), want)
	if outer_w - hw > 0.01:
		acc.quad(_P(tpos, -outer_w, bottom_y), _P(tpos, -hw, bottom_y), _P(tpos, -hw, top_y), _P(tpos, -outer_w, top_y), want)
		acc.quad(_P(tpos, hw, bottom_y), _P(tpos, outer_w, bottom_y), _P(tpos, outer_w, top_y), _P(tpos, hw, top_y), want)


## Outside of the entrance: a rounded rock dome (not a box). The opening edge (the tube profile) flares out in a quarter-circle lip into the dome,
## and the dome is roughened with noise. The back end is buried in the mountain.
func _portal_block(t0: float, t1: float, wo: float, roof: float, hw: float) -> void:
	var pts: Array[Vector2] = _profile(hw)
	var kk: int = pts.size()
	var dome: Array[Vector2] = []
	for k in range(kk):
		var a: float = PI * float(k) / float(kk - 1)
		dome.append(Vector2(-wo * cos(a), -1.0 + (roof + 1.0) * sin(a)))
	var flare: float = 2.6
	var n_lip: int = 9
	var ts: Array[float] = []
	var fs: Array[float] = []
	for i in range(n_lip + 1):
		var th: float = PI * 0.5 * float(i) / float(n_lip)
		ts.append(t0 + flare * (1.0 - cos(th)))
		fs.append(sin(th))
	var t_end: float = t1 + 2.0
	var tt: float = t0 + flare + 1.5
	while tt < t_end - 0.01:
		ts.append(tt)
		fs.append(1.0)
		tt += 1.5
	ts.append(t_end)
	fs.append(1.0)
	var rings: Array = []
	var refs := PackedVector3Array()
	for i in range(ts.size()):
		var t: float = ts[i]
		var f: float = fs[i]
		var ring := PackedVector3Array()
		for k in range(kk):
			var pk: Vector2 = pts[k].lerp(dome[k], f)
			var base: Vector3 = _P(t, pk.x, pk.y)
			var wy: float = smoothstep(-0.5, 1.0, pk.y)
			var amp: float = 0.55 * smoothstep(0.1, 0.7, f) * wy
			if amp > 0.0:
				var dir2: Vector2 = (pk - Vector2(0.0, 1.5)).normalized()
				pk = pk + dir2 * (_noise.get_noise_3d(base.x, base.y, base.z) * amp)
			ring.append(_P(t, pk.x, pk.y))
		rings.append(ring)
		refs.append(_P(maxf(t, t0 + flare + 1.5), 0.0, 1.5))
	_ext.grid(rings, refs, true, 1.0 / MineSites.UV_TILE)


## Tunnel distance where the room circle is exactly as wide as the tunnel (|u| = hw): here the tunnel ends and the room ring begins.
func _join_t(len_t: float, hw: float) -> float:
	var r: float = MineSites.ROOM_R
	return len_t + r - sqrt(maxf(r * r - hw * hw, 0.0))


## Round end room: wall ring, floor and ceiling. The ring is open only where the tunnel enters; it starts and ends at the tunnel's side walls
## (angle th0 = asin(hw / r)), and the opening is closed above the arch by a wall in the plane t = t_join. theta = 0 still points at the tunnel
## (MineVeins uses the same formula).
func _room(len_t: float, hw: float) -> void:
	var r: float = MineSites.ROOM_R
	var n: int = MineSites.ROOM_SEGS
	var c: Vector3 = _o + _d * (len_t + r)
	var rh: float = MineSites.ROOM_H
	var th0: float = asin(clampf(hw / r, 0.0, 0.99))
	var arc: float = TAU - 2.0 * th0
	var ring_pos := func(theta: float, y: float) -> Vector3:
		return c + (-_d * cos(theta) + _pr * sin(theta)) * r + Vector3.UP * y
	for j in range(n):
		var a0: float = th0 + arc * float(j) / float(n)
		var a1: float = th0 + arc * float(j + 1) / float(n)
		var mid: Vector3 = ring_pos.call((a0 + a1) * 0.5, 0.0)
		var inward: Vector3 = Vector3(c.x - mid.x, 0.0, c.z - mid.z).normalized()
		_acc.quad(ring_pos.call(a0, 0.0), ring_pos.call(a1, 0.0), ring_pos.call(a1, rh), ring_pos.call(a0, rh), inward)
		_acc.tri(Vector3(c.x, _o.y, c.z), ring_pos.call(a0, 0.0), ring_pos.call(a1, 0.0), Vector3.UP)
		_acc.tri(Vector3(c.x, _o.y + rh, c.z), ring_pos.call(a0, rh), ring_pos.call(a1, rh), Vector3.DOWN)
	# the chord between the two ring ends (the doorway plane): floor and ceiling triangles close it, and the wall above the arch
	var e0: float = th0
	var e1: float = TAU - th0
	_acc.tri(Vector3(c.x, _o.y, c.z), ring_pos.call(e1, 0.0), ring_pos.call(e0, 0.0), Vector3.UP)
	_acc.tri(Vector3(c.x, _o.y + rh, c.z), ring_pos.call(e1, rh), ring_pos.call(e0, rh), Vector3.DOWN)
	_wall_with_opening(_acc, _join_t(len_t, hw), _d, rh, hw, 0.0, hw)
