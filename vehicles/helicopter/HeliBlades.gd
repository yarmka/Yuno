extends "res://vehicles/helicopter/HeliSound.gd"


# ───────────────────────────────────────────── visuals ─────────────────────────────────────────────

func _process(delta: float) -> void:
	var ix := Transform3D.IDENTITY
	var has_ix := false
	if chassis != null and not exploded:
		var pf := Engine.get_physics_frames()
		if pf != _hi_pf:
			_hi_pf = pf
			_hi_prev = _hi_curr
			_hi_curr = chassis.global_transform
			if _hi_prev.origin.distance_squared_to(_hi_curr.origin) > 100.0 or _hi_pf <= 1:
				_hi_prev = _hi_curr   # teleport / first frame: no streak
		ix = _hi_prev.interpolate_with(_hi_curr, Engine.get_physics_interpolation_fraction())
		has_ix = true
		global_transform = ix   # the visual helicopter follows the smoothed pose (the physics body is untouched)
	if not net_puppet:
		_boarding(delta)
		_enter_tick(delta)
	if _seat_ok and _pilot != null and is_instance_valid(_pilot) and chassis != null and not exploded:
		var sx := (ix if has_ix else chassis.global_transform) * _seat_xf
		sx.basis = sx.basis.orthonormalized() * Basis.from_scale(_seat_scale)   # keep the player's own body scale
		_pilot.visual_root.global_transform = sx   # the pilot sits in the cockpit, visible to everyone
		_pilot.visual_root.visible = true          # visual only: the drawn body has no collision and no weight, the real player node stays frozen outside
	if _puppet_seat != null:
		if is_instance_valid(_puppet_seat) and chassis != null and not exploded:
			var px := (ix if has_ix else chassis.global_transform) * _puppet_seat_xf
			px.basis = px.basis.orthonormalized() * Basis.from_scale(_puppet_scale)
			_puppet_seat.visual_root.global_transform = px
			_puppet_seat.visual_root.visible = true    # other players see the remote pilot sitting in the cockpit
		else:
			_puppet_seat = null
	if exploded:
		return
	if _blade_mat == null:
		_fx_tick(delta)
		return
	var blur := smoothstep(0.35, 0.9, rotor_power)
	var intact := 0.0 if wrecked else _lift_factor()
	var disc_s := blur * intact
	_disc_mat.set_shader_parameter("strength", disc_s)   # the disc fades out as the rotor is destroyed
	_disc.visible = disc_s > 0.01 and _opt("disc")
	# the blades give way to the disc: while the disc shows they are hidden (fade, then off)
	var ba := (1.0 - smoothstep(0.03, 0.4, disc_s)) if _disc.visible else lerpf(1.0, 0.6, blur)
	_blade_mat.albedo_color.a = ba
	for j in BLADE_COUNT:
		_blade_mi[j].visible = _blade_alive[j] and ba > 0.02
	_fx_tick(delta)
	for j in BLADE_COUNT:
		if _blade_alive[j]:
			# a damaged blade droops: it tips down about the horizontal axis across its root (through the mast, at blade height)
			var pv := Vector3(0.0, HUB_Y - ROTOR_Y, 0.0)
			var rb := Basis(_blade_dir[j].cross(Vector3.UP).normalized(), (1.0 - _blade_hp[j] / BLADE_HP) * 0.5)
			_blade_mi[j].transform = Transform3D(rb, pv - rb * pv)


# ───────────────────────────────────────────── blades: contact, damage, failure ─────────────────────────────────────────────

func _lift_factor() -> float:
	var f := 0.0
	for j in BLADE_COUNT:
		if _blade_alive[j]:
			f += clampf(_blade_hp[j] / BLADE_HP, 0.0, 1.0)   # a worn blade gives less and less lift: zero when it breaks
	return f / float(BLADE_COUNT)


func _blade_collisions(delta: float, xf: Transform3D, g: float) -> void:
	if not _player_rid.is_valid():
		var pl := get_tree().get_first_node_in_group("player") as CollisionObject3D
		if pl != null:
			_player_rid = pl.get_rid()
	var space := get_world_3d().direct_space_state
	var ex: Array[RID] = [chassis.get_rid()]
	if _player_rid.is_valid():
		ex.append(_player_rid)
	ex.append_array(_pilot_rids)
	var hub := Vector3(0.0, HUB_Y, 0.0)
	var hits := 0
	for i in BLADE_COUNT:
		if not _blade_alive[i]:
			continue
		var axis := Basis(Vector3.UP, _main_ang) * _blade_dir[i]
		var cur: Array[Vector3] = []
		for r in BLADE_SAMPLES:
			cur.append(hub + axis * r)
		var prev: Array = _prev_loc[i]
		# 1) radial ray root -> tip, then 2) the arc each sample swept since the last step (fast blades never skip a wall)
		var hit := _ray(space, ex, xf * (hub + axis * BLADE_ROOT), xf * cur[cur.size() - 1])
		var hit_r := BLADE_SAMPLES[BLADE_SAMPLES.size() - 1]
		if hit.is_empty() and prev.size() == cur.size():
			for k in cur.size():
				hit = _ray(space, ex, xf * prev[k], xf * cur[k])
				if not hit.is_empty():
					hit_r = BLADE_SAMPLES[k]
					break
		_prev_loc[i] = cur
		if hit.is_empty():
			_blade_touch[i] = false
			continue
		hits += 1
		if DIAG:
			var col: Variant = hit.get("collider")
			_diag_hit = str((col as Node).get_path()) if col is Node else str(col)
			_diag_hits += 1
		var pos: Vector3 = hit["position"]
		var n: Vector3 = hit["normal"]
		GameSfx.play_at(self, "heli_blade_hit", pos, -2.0 + 4.0 * rotor_power)   # crackle / clatter of the blade on the object
		CollisionSparks.burst(get_tree().current_scene, pos, n, 0.35 + 0.65 * rotor_power)   # sparks where a blade touches something
		if n.dot(chassis.global_position - pos) < 0.0:
			n = -n                                   # the reaction always pushes the helicopter away from the object
		var k_r := hit_r / BLADE_SAMPLES[BLADE_SAMPLES.size() - 1]
		if _opt("blade_push"):
			chassis.apply_force(n * MASS * g * BLADE_PUSH * rotor_power * (0.4 + 0.6 * k_r), pos - chassis.global_position)
		var dmg := BLADE_DMG_RATE * delta * (0.6 + 0.4 * rotor_power) * (0.5 + 0.5 * k_r)   # the floor keeps a slowed rotor from stalling half-way (a bent blade must finish breaking)
		if not _blade_touch[i]:
			dmg += BLADE_BITE * rotor_power
			_blade_touch[i] = true
		if _opt("blade_dmg"):
			_blade_hp[i] -= dmg
			if _blade_hp[i] <= 0.0:
				_break_blade(i, xf)
	if hits > 0 and _opt("blade_slow"):
		rotor_power = maxf(rotor_power - BLADE_HIT_SLOW * delta * float(mini(hits, 2)), 0.0)
	var broken := 0
	for j in BLADE_COUNT:
		if not _blade_alive[j]:
			broken += 1
	if broken >= BLADES_FAIL_COUNT and not wrecked:
		_fail_rotor(xf)


func _ray(space: PhysicsDirectSpaceState3D, ex: Array[RID], from: Vector3, to: Vector3) -> Dictionary:
	if from.distance_squared_to(to) < 0.0001:
		return {}
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = ex
	return space.intersect_ray(q)


func _break_blade(i: int, xf: Transform3D) -> void:
	if not _blade_alive[i]:
		return
	_blade_alive[i] = false
	_prev_loc[i] = []
	if _blade_mi.is_empty():
		return
	_blade_mi[i].visible = false
	var spin := Basis(Vector3.UP, _main_ang)
	var hub_w := xf * Vector3(0.0, HUB_Y, 0.0)
	var cl: Vector3 = _blade_centre[i]
	var centre := xf * (Vector3(0.0, ROTOR_Y, 0.0) + spin * cl)        # the blade's own centre, in the world
	var rb := RigidBody3D.new()
	rb.mass = 20.0
	rb.collision_layer = 0                      # debris only touches the world, never the player / helicopter
	rb.collision_mask = 1
	rb.add_collision_exception_with(chassis)       # it starts inside / on the helicopter: it must never push or stick to it
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(BLADE_LEN, 0.1, 0.4)
	cs.shape = bs
	var d: Vector3 = _blade_dir[i]
	cs.transform = Transform3D(Basis(d, Vector3.UP, d.cross(Vector3.UP)), Vector3.ZERO)
	rb.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = _blade_mesh[i]                    # the blade's real mesh falls
	mi.material_override = _debris_mat
	mi.transform = Transform3D(Basis(), -cl)
	rb.add_child(mi)
	get_tree().current_scene.add_child(rb)
	rb.global_transform = Transform3D(xf.basis.orthonormalized() * spin, centre)
	var omega := xf.basis.y.normalized() * rotor_power * ROTOR_MAX_RAD
	rb.linear_velocity = chassis.linear_velocity + omega.cross(centre - hub_w) * 0.6
	rb.angular_velocity = omega * 0.5 + Vector3(randf_range(-2.0, 2.0), randf_range(-2.0, 2.0), randf_range(-2.0, 2.0))
	get_tree().create_timer(30.0).timeout.connect(rb.queue_free)
	if _rotor != null:   # smoke + electric sparks from the broken blade base (it turns with the rotor)
		_make_fx(_rotor, Vector3(0.0, HUB_Y - ROTOR_Y, 0.0) + _blade_dir[i] * BLADE_ROOT, Vector3.UP, false, 30.0)


## Rotor system destroyed: the remaining blades fly off, the lift is cut at once, and it can never fly again.
func _fail_rotor(xf: Transform3D) -> void:
	wrecked = true
	for j in BLADE_COUNT:
		_break_blade(j, xf)
	engine_on = false
	rotor_power = 0.0
	_collective = COLLECTIVE_HOVER
	GameSfx.play_at(self, "heli_stop", chassis.global_position)


func is_wrecked() -> bool:
	return wrecked
