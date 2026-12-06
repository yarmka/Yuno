class_name PoliceParts
extends RefCounted
## Police car explosion: the body mesh is cut (by triangle centres) into hood / trunk / doors / bumpers / mirrors, which fly off as cheap RigidBody3D debris.
## The rest of the car (and every piece) gets the sooty burnt paint of CarWreck.set_burnt (SOOT_SHADER patches, black inside) instead of flat black.
## Only the police_suv / police_gt500 are cut (the Tiger stays one piece). Debris never collides with the player (layer 0, mask 1 = ground only).

const SOOT = preload("res://vehicles/car/CarBase.gd")
const WreckFx = preload("res://world/police/PoliceWreckFx.gd")
const MAX_DEBRIS := 16        # all police wrecks together: the oldest piece is removed first
const LIFE_S := 14.0          # s a piece stays on the ground, then it shrinks away
const MIN_TRIS := 10
static var _live: Array = []
static var _shader: Shader


static func _soot_shader() -> Shader:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SOOT.SOOT_SHADER
	return _shader


static func _mat(xf: Transform3D, full: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _soot_shader()
	m.set_shader_parameter("xf", Projection(xf))
	m.set_shader_parameter("coverage", randf_range(0.46, 0.54))
	m.set_shader_parameter("full", full)
	return m


static func _is_wheel(mi: Node, root: Node) -> bool:
	var n: Node = mi
	while n != null and n != root:
		var nm := String(n.name).to_lower()
		if nm.contains("wheel") or nm.contains("pivot_") or nm.contains("tyre") or nm.contains("tire") or nm.contains("brake") or nm.contains("caliper"):
			return true
		n = n.get_parent()
	return false


static func _is_glass(mi: MeshInstance3D) -> bool:
	if String(mi.name).to_lower().contains("glass") or String(mi.name).to_lower().contains("window"):
		return true
	if mi.mesh != null:
		for si in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(si)
			if m != null and (String(m.resource_name).to_lower().contains("glass") or String(m.resource_name).to_lower().contains("window")):
				return true
	return false


static func _is_inside(mi: MeshInstance3D, root: Node) -> bool:
	var n: Node = mi
	while n != null and n != root:
		var nm := String(n.name).to_lower()
		for k in ["interior", "dashboard", "seat", "steering", "engine", "underbody", "cabin", "carpet"]:
			if nm.contains(k):
				return true
		n = n.get_parent()
	return false


## Burnt paint on the whole car: sooty patches (like CarWreck.set_burnt), the inside / glass completely black.
static func char_car(car: Node3D, model: Node3D) -> void:
	var inv := car.global_transform.affine_inverse()
	for n in car.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.get_meta("debris", false):
			continue
		var full := 1.0 if (_is_inside(mi, model) or _is_glass(mi)) else 0.0
		mi.material_overlay = _mat(inv * mi.global_transform, full)


static func _regions(boxes: Array) -> Array:
	var fz := 1e9
	var rz := -1e9
	var hw := 0.0
	var h := 0.0
	for b in boxes:
		var c: Vector3 = b[0]
		var s: Vector3 = b[1]
		fz = minf(fz, c.z - s.z * 0.5)
		rz = maxf(rz, c.z + s.z * 0.5)
		hw = maxf(hw, s.x * 0.5)
		h = maxf(h, c.y + s.y * 0.5)
	var l := rz - fz
	var r: Array = []
	for sd in [-1.0, 1.0]:
		var xl: float = hw * 0.8 if sd > 0.0 else -hw * 1.4
		var xh: float = hw * 1.4 if sd > 0.0 else -hw * 0.8
		r.append(["mirror", AABB(Vector3(xl, 0.55 * h, fz + 0.30 * l), Vector3(xh - xl, 0.4 * h, 0.12 * l))])
		xl = hw * 0.7 if sd > 0.0 else -hw * 1.4
		xh = hw * 1.4 if sd > 0.0 else -hw * 0.7
		r.append(["door", AABB(Vector3(xl, 0.2 * h, fz + 0.38 * l), Vector3(xh - xl, 0.65 * h, 0.34 * l))])
	r.append(["hood", AABB(Vector3(-hw, 0.5 * h, fz + 0.10 * l), Vector3(2.0 * hw, 0.6 * h, 0.23 * l))])
	r.append(["trunk", AABB(Vector3(-hw, 0.5 * h, rz - 0.26 * l), Vector3(2.0 * hw, 0.6 * h, 0.22 * l))])
	r.append(["bumper_f", AABB(Vector3(-hw * 1.2, 0.0, fz - 1.0), Vector3(2.4 * hw, 0.6 * h, 1.0 + 0.10 * l))])
	r.append(["bumper_r", AABB(Vector3(-hw * 1.2, 0.0, rz - 0.10 * l), Vector3(2.4 * hw, 0.6 * h, 1.0 + 0.10 * l))])
	return r


## Cuts the pieces out of the car's meshes and throws them away from `blast`.
static func explode(car: Node3D, model: Node3D, boxes: Array, blast: Vector3) -> void:
	if car == null or model == null or boxes.is_empty() or not car.is_inside_tree():
		return
	var scene := car.get_tree().current_scene
	if scene == null:
		return
	var regs := _regions(boxes)
	var inv := car.global_transform.affine_inverse()
	var tris: Array = []   # per region: [[mesh_instance, surface, PackedInt32Array of triangle first-indices]]
	for i in regs.size():
		tris.append([])
	var cnt: Array = []
	cnt.resize(regs.size())
	cnt.fill(0)
	var cuts: Array = []   # [mi, surface, arrays, region per triangle PackedInt32Array]
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null or _is_wheel(mi, model) or _is_glass(mi) or _is_inside(mi, model):
			continue
		var to_car: Transform3D = inv * mi.global_transform
		for si in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(si)
			var vs = arrays[Mesh.ARRAY_VERTEX]
			if vs == null or MeshSafe.prim(mi.mesh, si) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			if idx.is_empty():
				idx.resize(vs.size())
				for k in vs.size():
					idx[k] = k
			var reg := PackedInt32Array()
			reg.resize(idx.size() / 3)
			var any := false
			for t in reg.size():
				var c: Vector3 = to_car * ((vs[idx[t * 3]] + vs[idx[t * 3 + 1]] + vs[idx[t * 3 + 2]]) / 3.0)
				var hit := -1
				for ri in regs.size():
					if (regs[ri][1] as AABB).has_point(c):
						hit = ri
						break
				reg[t] = hit
				if hit >= 0:
					cnt[hit] += 1
					any = true
			if any:
				cuts.append([mi, si, arrays, idx, reg, to_car])
	var bodies: Dictionary = {}   # region index -> RigidBody3D
	for ri in regs.size():
		if cnt[ri] < MIN_TRIS:
			continue
		var box: AABB = regs[ri][1]
		var rb := RigidBody3D.new()
		rb.name = "Debris_" + String(regs[ri][0])
		rb.collision_layer = 0
		rb.collision_mask = 1
		rb.mass = 40.0
		rb.linear_damp = 0.15
		rb.angular_damp = 0.8
		rb.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		scene.add_child(rb)
		rb.global_transform = car.global_transform * Transform3D(Basis.IDENTITY, box.get_center())
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(maxf(box.size.x, 0.15), maxf(box.size.y * 0.5, 0.08), maxf(box.size.z, 0.15))
		cs.shape = bs
		rb.add_child(cs)
		bodies[ri] = rb
	for cut in cuts:
		var mi: MeshInstance3D = cut[0]
		var si: int = cut[1]
		var arrays: Array = cut[2]
		var idx: PackedInt32Array = cut[3]
		var reg: PackedInt32Array = cut[4]
		var to_car: Transform3D = cut[5]
		var vs: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var ns = arrays[Mesh.ARRAY_NORMAL]
		var uv = arrays[Mesh.ARRAY_TEX_UV]
		var mat := mi.mesh.surface_get_material(si)
		if mi.get_surface_override_material(si) != null:
			mat = mi.get_surface_override_material(si)
		var keep := PackedInt32Array()
		var per: Dictionary = {}
		for t in reg.size():
			var ri: int = reg[t]
			if ri < 0 or not bodies.has(ri):
				keep.append(idx[t * 3]); keep.append(idx[t * 3 + 1]); keep.append(idx[t * 3 + 2])
				continue
			if not per.has(ri):
				per[ri] = [PackedVector3Array(), PackedVector3Array(), PackedVector2Array()]
			var ctr: Vector3 = (regs[ri][1] as AABB).get_center()
			for k in 3:
				var vi: int = idx[t * 3 + k]
				(per[ri][0] as PackedVector3Array).append(to_car * vs[vi] - ctr)
				(per[ri][1] as PackedVector3Array).append((to_car.basis * ns[vi]).normalized() if ns != null else Vector3.UP)
				(per[ri][2] as PackedVector2Array).append(uv[vi] if uv != null else Vector2.ZERO)
		for ri in per.keys():
			var pa: Array = []
			pa.resize(Mesh.ARRAY_MAX)
			pa[Mesh.ARRAY_VERTEX] = per[ri][0]
			pa[Mesh.ARRAY_NORMAL] = per[ri][1]
			pa[Mesh.ARRAY_TEX_UV] = per[ri][2]
			var am := ArrayMesh.new()
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, pa)
			if mat != null:
				am.surface_set_material(0, mat)
			var pm := MeshInstance3D.new()
			pm.mesh = am
			pm.set_meta("debris", true)
			pm.material_overlay = _mat(Transform3D.IDENTITY, 0.0)
			pm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			(bodies[ri] as RigidBody3D).add_child(pm)
		# the car's own mesh keeps only the triangles that were not cut (a new mesh: the glb mesh is shared by every car of this model)
		var nm := ArrayMesh.new()
		for s2 in mi.mesh.get_surface_count():
			var a2 := arrays if s2 == si else mi.mesh.surface_get_arrays(s2)
			if s2 == si:
				a2 = arrays.duplicate()
				a2[Mesh.ARRAY_INDEX] = keep
			if s2 == si and keep.is_empty():
				continue
			nm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES if s2 == si else MeshSafe.prim(mi.mesh, s2), a2)
			nm.surface_set_material(nm.get_surface_count() - 1, mi.mesh.surface_get_material(s2))
		mi.mesh = nm
	# fling + clean up
	for ri in bodies.keys():
		var rb: RigidBody3D = bodies[ri]
		if rb.get_child_count() < 2:
			rb.queue_free()
			continue
		var away: Vector3 = rb.global_position - blast
		away.y = 0.0
		away = away.normalized() if away.length() > 0.1 else Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)).normalized()
		rb.linear_velocity = away * randf_range(4.0, 9.0) + Vector3.UP * randf_range(5.0, 9.0)
		rb.angular_velocity = Vector3(randf_range(-6.0, 6.0), randf_range(-6.0, 6.0), randf_range(-6.0, 6.0))
		var nm2 := String(regs[ri][0])
		if nm2 == "hood" or nm2 == "trunk":
			WreckFx.trail(rb)
		_live.append(rb)
		car.get_tree().create_timer(LIFE_S).timeout.connect(func() -> void: _fade(rb))
	_live = _live.filter(func(x) -> bool: return is_instance_valid(x))
	while _live.size() > MAX_DEBRIS:
		var old = _live.pop_front()
		if is_instance_valid(old):
			old.queue_free()


static func _fade(rb: RigidBody3D) -> void:
	if not is_instance_valid(rb) or not rb.is_inside_tree():
		return
	var tw := rb.create_tween()
	tw.tween_property(rb, "scale", Vector3.ONE * 0.05, 1.2)
	tw.tween_callback(rb.queue_free)
