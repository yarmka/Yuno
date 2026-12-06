extends "res://vehicles/car/CarWheels.gd"


## Lowest allowed height of any collision point at car-space z (flat belly in the middle, rising towards both ends; beyond the body
## bounds, where the bumpers are, it keeps rising).
func _belly_floor(z: float) -> float:
	var r := maxf(maxf(z - (_ch_zhi - CHAMFER_LEN), (_ch_zlo + CHAMFER_LEN) - z), 0.0)
	return _ch_y + minf(r * CHAMFER_SLOPE, CHAMFER_MAX_RISE)


## Box-like lower body whose underside is lifted at the front and / or rear end.
func _add_belly(body: Node, x0: float, x1: float, y0: float, y1: float, z0: float, z1: float, rear: bool, front: bool) -> void:
	var ln := minf(CHAMFER_LEN, (z1 - z0) * 0.3)
	var rise := minf(ln * CHAMFER_SLOPE, (y1 - y0) * 0.6)
	var c := minf(0.30, (x1 - x0) * 0.14)   # corner chamfer in plan view: a corner hit slides off instead of snagging on a sharp edge
	var plan: Array[Vector2] = [
		Vector2(x0 + c, z0), Vector2(x1 - c, z0), Vector2(x1, z0 + c), Vector2(x1, z1 - c),
		Vector2(x1 - c, z1), Vector2(x0 + c, z1), Vector2(x0, z1 - c), Vector2(x0, z0 + c)]
	var pts := PackedVector3Array()
	for q in plan:
		pts.append(Vector3(q.x, y1, q.y))
		var yb := y0
		if rear and q.y < z0 + ln:
			yb = y0 + rise * (1.0 - (q.y - z0) / ln)
		elif front and q.y > z1 - ln:
			yb = y0 + rise * (1.0 - (z1 - q.y) / ln)
		pts.append(Vector3(q.x, yb, q.y))
	for x in [x0, x1]:   # the belly's lift starts here (the chamfered corners alone would cut it off)
		if rear:
			pts.append(Vector3(x, y0, z0 + ln))
		if front:
			pts.append(Vector3(x, y0, z1 - ln))
	var hull := ConvexPolygonShape3D.new()
	hull.points = pts
	var cs := CollisionShape3D.new()
	cs.shape = hull
	body.add_child(cs)


func _build_collision() -> void:
	var body := RigidBody3D.new()
	body.name = "CarChassis"
	body.top_level = true   # moves on its own; this node copies its pose while driving (see _physics_process)
	body.mass = p_mass
	body.collision_layer = 1   # the world layer: the player, bullets and rockets hit it
	body.collision_mask = 1 | 16   # 16 = the invisible car-only walls at the mine mouths (world/maps/MineBuilder.gd)
	body.can_sleep = false
	# section 2: low friction + a little bounce on the body shapes. With the default (1.0) the car stuck to a wall / car it scraped and
	# stopped dead; now a glancing hit slides along the wall (the tyres are rays, so driving grip is not affected by this)
	var pm := PhysicsMaterial.new()
	pm.friction = 0.25
	pm.bounce = 0.12
	body.physics_material_override = pm
	body.continuous_cd = true
	body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	body.center_of_mass = Vector3(0.0, p_com_y, 0.0)   # low: hard to flip
	body.linear_damp = 0.0
	body.angular_damp = 1.2
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	body.freeze = true
	body.contact_monitor = true      # only to know "the body touches something" (the scrape sound); the wheels are rays
	body.max_contacts_reported = 4
	add_child(body)
	chassis = body
	collision_rid = body.get_rid()
	# simple, cheap shapes that stay well above the wheels' lowest point: lower body (boxes) + cabin (convex wedge)
	var bb := _body_bounds()
	body.set_meta("body_box", bb)   # CarDamage: broken parts leave the car outwards, then collide with it
	var lo := bb.position
	var hi := bb.end
	var y_low := maxf(lo.y, p_belly_y)   # the underside stays above the wheels' lowest point (default 0.30; a low car like the Supra sets its own "belly_y")
	var belt := lerpf(y_low, hi.y, 0.62)
	_ch_zlo = lo.z
	_ch_zhi = hi.z
	_ch_y = y_low
	# lower body: EXACT footprint of the model (width x length). With a breakable hood the front part only reaches the hood's underside
	# (the hood has its own shape on top), so a broken hood leaves no invisible box over the engine
	var hood_pat := CarDamage.hood_pattern(car_id)   # the hood has its own shape (Nissan / BMW: Part_Hood, Supra: Hood)
	var hood: Node3D = _model.find_child(hood_pat, true, false) as Node3D if hood_pat != "" else null
	var hb := _aabb_of(hood) if hood != null else AABB()
	if hood != null and hb.size.length() > 0.1 and hb.position.z > lo.z + 1.0 and hb.position.y > y_low + 0.2:
		var zc := hb.position.z
		_add_belly(body, lo.x, hi.x, y_low, belt, lo.z, zc, true, false)
		var top := minf(hb.position.y, belt)
		_add_belly(body, lo.x, hi.x, y_low, top, zc, hi.z, false, true)
	else:
		_add_belly(body, lo.x, hi.x, y_low, belt, lo.z, hi.z, true, true)
	# cabin: convex wedge up to the real roof height
	var cab := CollisionShape3D.new()
	var hull := ConvexPolygonShape3D.new()
	var hw := (hi.x - lo.x) * 0.5
	var cx := (lo.x + hi.x) * 0.5
	var zl := hi.z - lo.z
	var zf := lo.z + zl * 0.72   # windscreen base
	var zr := lo.z + zl * 0.18   # rear window base
	var zf2 := lo.z + zl * 0.55
	var zr2 := lo.z + zl * 0.30
	var w1 := hw * 0.88
	hull.points = PackedVector3Array([
		Vector3(cx - hw, belt, zf), Vector3(cx + hw, belt, zf), Vector3(cx - hw, belt, zr), Vector3(cx + hw, belt, zr),
		Vector3(cx - w1, hi.y, zf2), Vector3(cx + w1, hi.y, zf2), Vector3(cx - w1, hi.y, zr2), Vector3(cx + w1, hi.y, zr2)])
	cab.shape = hull
	body.add_child(cab)
	_add_part_shapes(body, y_low)
	# wheel mounts (car space): hub height when the springs carry the car = WHEEL_R, so the tyres touch y = 0
	var hz := real_wheelbase * 0.5
	var my := WHEEL_R + p_spring_len - SuspensionModel.rest_compression(p_mass * 0.25, SPRING_K * p_k)   # = tyre radius + free length - static compression
	for i in 4:
		_wheel_pts.append(Vector3(half_track if i % 2 == 0 else -half_track, my, hz if i < 2 else -hz))


## Own collision shape for each breakable part (convex hull of the part's real meshes): the bumper / step / hood no longer share the
## big body box. CarDamage switches a part's shape off when it breaks, so a bullet or the player then passes where the part was.
func _add_part_shapes(body: RigidBody3D, floor_y: float = 0.30) -> void:
	var made := {}
	for pn in CarDamage.shape_keys(car_id):
		var pnode := _model.find_child(CarDamage.pattern_of(pn, CarDamage.CFG[car_id][pn]), true, false) as Node3D
		if pnode == null:
			continue
		var list: Array = pnode.find_children("*", "MeshInstance3D", true, false)
		if pnode is MeshInstance3D:
			list.append(pnode)
		var pts := PackedVector3Array()
		for n in list:
			var mi := n as MeshInstance3D
			if mi == null or mi.mesh == null:
				continue
			var hull := mi.mesh.create_convex_shape(true, true) as ConvexPolygonShape3D
			if hull == null:
				continue
			var xf := _rel(mi)
			for v in hull.points:
				var pv: Vector3 = xf * v
				pv.y = maxf(pv.y, maxf(floor_y, _belly_floor(pv.z)))   # nothing of a part's shape hangs below the belly line (which rises at the nose / tail): it would hit the ground / bumps where there is no model
				pts.append(pv)
		if pts.size() < 4:
			continue
		var y_lo := INF
		var y_hi := -INF
		for pv in pts:
			y_lo = minf(y_lo, pv.y)
			y_hi = maxf(y_hi, pv.y)
		if y_hi - y_lo < 0.05:
			continue   # the whole part sits under the belly line: no collision shape for it at all
		var shp := ConvexPolygonShape3D.new()
		shp.points = pts
		var cs := CollisionShape3D.new()
		cs.name = "Shape_" + String(pn)
		cs.shape = shp
		body.add_child(cs)
		made[String(pn)] = cs
	body.set_meta("part_shapes", made)


## Real body bounds in car space: every mesh of the model except the wheels (tyre / rim / disc / caliper) = the exact car outline.
func _body_bounds() -> AABB:
	var out := AABB()
	var first := true
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		var skip := false
		var n: Node = mi
		while n != null and n != self:
			var nm := String(n.name)
			if nm.begins_with("tire") or nm.begins_with("Rim") or nm.begins_with("brake") or nm.begins_with("Brake") or nm.begins_with("Wheel") or nm.begins_with("Part_") or CarDamage.skips_body(car_id, nm):   # Part_* (bumper / step / hood / mirrors) get their own shapes
				skip = true
				break
			n = n.get_parent()
		if skip:
			continue
		var bx := _aabb_of(mi as Node3D)
		if bx.size == Vector3.ZERO:
			continue
		out = bx if first else out.merge(bx)
		first = false
	if first or out.size.x < 1.0 or out.size.z < 2.0:   # model not found: the old fixed size
		return AABB(Vector3(-0.9, 0.3, -2.25) * SIZE_MULT, Vector3(1.8, 1.08, 4.5) * SIZE_MULT)
	return out


func _add_box(body: Node, size: Vector3, pos: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = size
	cs.shape = bx
	cs.position = pos
	body.add_child(cs)


## on-screen check for the first seconds: size / scale / position of the car (set show_debug = false to remove)
func _debug_overlay(s: float) -> void:
	var all := _aabb_of(_model)
	var l := Label.new()
	l.text = "CAR  scale=%.4f  size=%.2f x %.2f x %.2f m  pos=%s  hull=%s" % [s, all.size.x, all.size.y, all.size.z, str(global_position.snapped(Vector3.ONE * 0.1)), str(collision_rid.is_valid())]
	l.add_theme_font_size_override("font_size", 20)
	l.add_theme_color_override("font_color", Color.YELLOW)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.position = Vector2(120, 8)
	_layer.add_child(l)
	get_tree().create_timer(12.0).timeout.connect(l.queue_free)
