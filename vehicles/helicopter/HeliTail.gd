extends "res://vehicles/helicopter/HeliFx.gd"


# ───────────────────────────────────────────── tail boom: split model, break, wires ─────────────────────────────────────────────

func _tail_cut(p: Vector3) -> float:
	return TAIL_CUT_Z + TAIL_JAG * sin(atan2(p.y - 2.05, p.x) * 3.0 + 1.0)


## Splits the Body mesh with a ragged plane at TAIL_CUT_Z (triangles are clipped, so both halves meet exactly): the front stays on the body,
## the rear half (boom end, fin, tail rotor) goes into _tail_piece, which becomes a falling rigid body when the tail breaks.
func _build_tail() -> void:
	var model := get_node_or_null("Model") as Node3D
	if model == null:
		return
	var body := model.find_child("Body", true, false) as MeshInstance3D
	if body == null or body.mesh == null:
		return
	var src: Mesh = body.mesh
	var front := ArrayMesh.new()
	var rear := ArrayMesh.new()
	var cut: Array[Vector3] = []
	for sidx in src.get_surface_count():
		var arr := src.surface_get_arrays(sidx)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var us: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(vs.size()))
		var out: Array = [[[], [], []], [[], [], []]]
		for t in range(0, idx.size() - 2, 3):
			var tri: Array = []
			var inside := 0
			for q in 3:
				var vi := idx[t + q]
				var pp := vs[vi]
				var nn := ns[vi] if not ns.is_empty() else Vector3.UP
				var uu := us[vi] if not us.is_empty() else Vector2.ZERO
				var dd := pp.z - _tail_cut(pp)
				tri.append([pp, nn, uu, dd])
				if dd >= 0.0:
					inside += 1
			if inside == 3:
				_tail_emit(out[0], tri)
			elif inside == 0:
				_tail_emit(out[1], tri)
			else:
				for side in 2:
					var poly: Array = []
					for q in 3:
						var a: Array = tri[q]
						var b: Array = tri[(q + 1) % 3]
						var a_in: bool = (float(a[3]) >= 0.0) == (side == 0)
						var b_in: bool = (float(b[3]) >= 0.0) == (side == 0)
						if a_in:
							poly.append(a)
						if a_in != b_in:
							var k := float(a[3]) / (float(a[3]) - float(b[3]))
							var np: Vector3 = (a[0] as Vector3).lerp(b[0], k)
							poly.append([np, ((a[1] as Vector3).lerp(b[1], k)).normalized(), (a[2] as Vector2).lerp(b[2], k), 0.0])
							if side == 0:
								cut.append(np)
					for q in range(1, poly.size() - 1):
						_tail_emit(out[side], [poly[0], poly[q], poly[q + 1]])
		var mat: Material = body.get_active_material(sidx)
		for side in 2:
			var o: Array = out[side]
			if (o[0] as Array).is_empty():
				continue
			var ar := []
			ar.resize(Mesh.ARRAY_MAX)
			ar[Mesh.ARRAY_VERTEX] = PackedVector3Array(o[0])
			ar[Mesh.ARRAY_NORMAL] = PackedVector3Array(o[1])
			if not us.is_empty():
				ar[Mesh.ARRAY_TEX_UV] = PackedVector2Array(o[2])
			var m: ArrayMesh = front if side == 0 else rear
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ar)
			m.surface_set_material(m.get_surface_count() - 1, mat)
	if rear.get_surface_count() == 0 or front.get_surface_count() == 0:
		push_warning("Helicopter: tail could not be split, the tail stays in one piece")
		return
	# the boom's cut ring (ignore the thin antenna): centre and radius for the dark cap
	var sum := Vector3.ZERO
	var cnt := 0
	for c in cut:
		if Vector2(c.x, c.y - 2.0).length() < 0.45:
			sum += c
			cnt += 1
	if cnt > 0:
		_tail_cap_c = sum / float(cnt)
		_tail_cap_r = 0.05
		for c in cut:
			if Vector2(c.x, c.y - 2.0).length() < 0.45:
				_tail_cap_r = maxf(_tail_cap_r, Vector2(c.x - _tail_cap_c.x, c.y - _tail_cap_c.y).length())
	body.mesh = front
	_tail_rear_mesh = rear
	_tail_piece = Node3D.new()
	_tail_piece.name = "TailPiece"
	model.add_child(_tail_piece)
	var rmi := MeshInstance3D.new()
	rmi.mesh = rear
	_tail_piece.add_child(rmi)
	if _tail_rotor != null:
		_tail_rotor.reparent(_tail_piece, true)


func _tail_emit(o: Array, tri: Array) -> void:
	for q in 3:
		var v: Array = tri[q]
		(o[0] as Array).append(v[0])
		(o[1] as Array).append(v[1])
		(o[2] as Array).append(v[2])


func _cap_mesh() -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = _tail_cap_r
	cm.bottom_radius = _tail_cap_r
	cm.height = 0.02
	cm.radial_segments = 10
	cm.rings = 1
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.06, 0.06, 0.07)
	m.metallic = 0.6
	m.roughness = 0.5
	cm.material = m
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.rotation_degrees = Vector3(90.0, 0.0, 0.0)   # the cylinder's axis along the boom (z)
	return mi


## Thin cables (red, black, yellow, blue, white) hanging out of the broken end. dir_z = +1 / -1: which way the end faces.
func _make_wires(parent: Node3D, dir_z: float) -> void:
	var cols: Array[Color] = [Color(0.8, 0.05, 0.04), Color(0.03, 0.03, 0.03), Color(0.9, 0.75, 0.1), Color(0.1, 0.25, 0.8), Color(0.85, 0.85, 0.85), Color(0.03, 0.03, 0.03)]
	for w in cols.size():
		var pv := Node3D.new()
		var a := TAU * float(w) / float(cols.size()) + randf() * 0.5
		pv.position = _tail_cap_c + Vector3(cos(a), sin(a), 0.0) * _tail_cap_r * 0.55
		pv.position.z = TAIL_CUT_Z
		parent.add_child(pv)
		var pts: Array[Vector3] = [Vector3.ZERO]
		var cur := Vector3.ZERO
		var step := randf_range(0.1, 0.17)
		for k in 6:
			cur += Vector3(randf_range(-0.04, 0.04), -0.015 - 0.035 * float(k), dir_z * step * (1.0 - 0.12 * float(k)))
			pts.append(cur)
		var mi := MeshInstance3D.new()
		mi.mesh = _tube(pts, 0.011)
		var m := StandardMaterial3D.new()
		m.albedo_color = cols[w]
		m.roughness = 0.8
		mi.material_override = m
		pv.add_child(mi)
		_wires.append([pv, randf() * TAU])


func _tube(pts: Array[Vector3], r: float) -> ArrayMesh:
	var vs := PackedVector3Array()
	var ns := PackedVector3Array()
	var idx := PackedInt32Array()
	var sides := 5
	for i in pts.size():
		var t: Vector3 = (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var side := t.cross(Vector3.RIGHT)
		if side.length() < 0.1:
			side = t.cross(Vector3.UP)
		side = side.normalized()
		var up := t.cross(side).normalized()
		for k in sides:
			var ang := TAU * float(k) / float(sides)
			var n := side * cos(ang) + up * sin(ang)
			vs.append(pts[i] + n * r)
			ns.append(n)
	for i in pts.size() - 1:
		for k in sides:
			var a := i * sides + k
			var b := i * sides + (k + 1) % sides
			idx.append_array([a, b, a + sides, b, b + sides, a + sides])
	var ar := []
	ar.resize(Mesh.ARRAY_MAX)
	ar[Mesh.ARRAY_VERTEX] = vs
	ar[Mesh.ARRAY_NORMAL] = ns
	ar[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ar)
	return am


## The tail breaks in the middle: the rear half falls off as a rigid body; the front end shows a dark cap, hanging wires, black smoke and sparks.
func _break_tail() -> void:
	if tail_broken or _tail_piece == null or chassis == null:
		return
	tail_broken = true
	var model := get_node_or_null("Model") as Node3D
	var xf := chassis.global_transform
	# the body: shorter tail box, no fin box, lighter
	var boom := _cs_tail[0].shape as BoxShape3D
	var rear_end := -0.5
	var len_new := rear_end - TAIL_CUT_Z
	boom.set_deferred("size", Vector3(boom.size.x, boom.size.y, len_new))
	_cs_tail[0].set_deferred("position", Vector3(0.0, 1.9, rear_end - len_new * 0.5))
	_cs_tail[1].set_deferred("disabled", true)
	chassis.mass = MASS - TAIL_MASS
	chassis.center_of_mass = COM + Vector3(0.0, 0.0, 0.2)
	# the falling rear half
	var rb := RigidBody3D.new()
	rb.mass = TAIL_MASS
	rb.collision_layer = 0
	rb.collision_mask = 1
	rb.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	rb.center_of_mass = Vector3(0.0, 2.1, -4.3)
	var shp: Shape3D = _tail_rear_mesh.create_convex_shape(true, true)
	if shp != null:
		var cs := CollisionShape3D.new()
		cs.shape = shp
		rb.add_child(cs)
	get_tree().current_scene.add_child(rb)
	rb.global_transform = xf
	rb.add_collision_exception_with(chassis)
	_tail_piece.reparent(rb, true)
	rb.linear_velocity = chassis.linear_velocity
	rb.angular_velocity = chassis.angular_velocity + Vector3(randf_range(-1.5, 1.5), randf_range(-1.5, 1.5), randf_range(-1.5, 1.5))
	get_tree().create_timer(40.0).timeout.connect(rb.queue_free)
	# the broken ends
	var stub_pos := Vector3(_tail_cap_c.x, _tail_cap_c.y, TAIL_CUT_Z)
	if model != null:
		var cap := _cap_mesh()
		cap.position = stub_pos
		model.add_child(cap)
		_make_wires(model, -1.0)
		_make_fx(model, stub_pos + Vector3(0.0, 0.0, -0.05), Vector3(0.0, 0.5, -1.0), true, 60.0)   # black smoke + sparks from the stub
	var cap2 := _cap_mesh()
	cap2.position = stub_pos
	_tail_piece.add_child(cap2)
	_make_wires(_tail_piece, 1.0)
	_make_fx(_tail_piece, stub_pos + Vector3(0.0, 0.0, 0.05), Vector3(0.0, 0.5, 1.0), true, 6.0)    # a short smoke / spark trail on the falling half
	GameSfx.play_at(self, "heli_stop", chassis.global_position)
