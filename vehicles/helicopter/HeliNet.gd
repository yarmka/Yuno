extends "res://vehicles/helicopter/HeliApi.gd"


func net_pack(force: bool = false) -> Array:
	if net_puppet or chassis == null or not visible:
		return []
	if piloted:
		_net_final = 3
		_net_flown = true
	elif _net_final > 0:
		_net_final -= 1
	elif not (force and _net_flown):
		return []
	var hp := PackedFloat32Array()
	for j in BLADE_COUNT:
		hp.append(_blade_hp[j] if _blade_alive[j] else 0.0)   # 0 = this blade is gone
	return [chassis.global_transform, rotor_power, engine_on, piloted, wrecked, hp, tail_broken, exploded, _burning, NetInterp.clock(), chassis.linear_velocity]


func net_apply(d: Array) -> void:
	if not net_puppet or chassis == null or d.size() < 5:
		return
	if not (d[0] is Transform3D) or not is_finite(float(d[1])):
		return
	var xf: Transform3D = d[0]
	if not (xf.origin.is_finite() and xf.basis.determinant() > 0.01):
		return
	var first := not _net_have
	_net_tgt = xf
	var hts: float = float(d[9]) if d.size() >= 11 else -1.0
	var hv: Vector3 = d[10] if (d.size() >= 11 and d[10] is Vector3) else Vector3.ZERO
	_net_buf.push(hts if hts >= 0.0 else NetInterp.clock(), xf, hv)
	_net_rotor = clampf(float(d[1]), 0.0, 1.0)
	engine_on = bool(d[2])
	net_piloted = bool(d[3])
	net_age = 0.0
	# damage: the same blades are missing / bent as on the pilot's device (first packet = silently, later = the blade flies off)
	var wr := bool(d[4])
	if wr and not wrecked:
		if first:
			wrecked = true
			for j in BLADE_COUNT:
				_blade_alive[j] = false
				if not _blade_mi.is_empty():
					_blade_mi[j].visible = false
		else:
			_fail_rotor(chassis.global_transform)
	if d.size() >= 6 and d[5] is PackedFloat32Array and (d[5] as PackedFloat32Array).size() == BLADE_COUNT:
		var hp: PackedFloat32Array = d[5]
		for j in BLADE_COUNT:
			if hp[j] <= 0.0:
				if _blade_alive[j]:
					if first:
						_blade_alive[j] = false
						if not _blade_mi.is_empty():
							_blade_mi[j].visible = false
					else:
						_break_blade(j, chassis.global_transform)
			elif _blade_alive[j]:
				_blade_hp[j] = hp[j]
	if d.size() >= 7 and bool(d[6]) and not tail_broken:
		_break_tail()
	if d.size() >= 9 and bool(d[8]) and not _burning and not exploded:
		_start_burn()
	if d.size() >= 8 and bool(d[7]) and not exploded:
		_explode()
		return
	if not _net_have:
		_net_have = true
		chassis.global_transform = xf
		global_transform = xf
		visible = true


func _puppet_physics(delta: float) -> void:
	net_age += delta
	if not _net_have:
		return
	var cur: Transform3D = _net_buf.sample() if _net_buf.has_data() else _net_tgt
	if delta > 0.0:
		var jump: Vector3 = cur.origin - chassis.global_position
		chassis.linear_velocity = Vector3.ZERO if jump.length() > 15.0 else (jump / delta).limit_length(60.0)   # a lag spike / teleport must not turn into a huge push   # kinematic body with a real velocity: it pushes players / objects aside
	chassis.global_transform = cur
	global_transform = cur
	rotor_power = move_toward(rotor_power, _net_rotor, 2.0 * delta)
	_main_ang = fposmod(_main_ang + rotor_power * ROTOR_MAX_RAD * delta, TAU)
	_tail_ang = fposmod(_tail_ang + rotor_power * ROTOR_MAX_RAD * TAIL_RATIO * delta, TAU)
	if _rotor != null:
		_rotor.rotation.y = _main_ang
	elif _main_rotor != null:
		_main_rotor.rotation.y = _main_ang
	if _tail_rotor != null:
		_tail_rotor.rotation.x = _tail_ang
	_blade_kill_check(cur)
	_update_sound(delta)
func _blade_kill_check(xf: Transform3D) -> void:
	var da := fposmod(_main_ang - _kill_prev_ang, TAU)
	var a0 := _kill_prev_ang
	_kill_prev_ang = _main_ang
	if wrecked or rotor_power < 0.25 or not visible:
		return
	var p := _player()
	if p == null or p.is_dead() or p.car_busy:
		return
	var hub_w := xf * Vector3(0.0, HUB_Y, 0.0)
	var feet := p.global_position
	if feet.distance_to(hub_w) > 6.5:
		return
	var head := feet + Vector3.UP * 1.75
	if da > 1.5:
		da = 1.5
	var steps := int(ceil(da / 0.12)) + 1
	for i in BLADE_COUNT:
		if not _blade_alive[i]:
			continue
		for s in steps:
			var ang := a0 + da * float(s) / float(maxi(steps - 1, 1))
			var axis := Basis(Vector3.UP, ang) * _blade_dir[i]
			var root := xf * (Vector3(0.0, HUB_Y, 0.0) + axis * BLADE_ROOT)
			var tip := xf * (Vector3(0.0, HUB_Y, 0.0) + axis * BLADE_SAMPLES[BLADE_SAMPLES.size() - 1])
			if _seg_seg_dist(root, tip, feet, head) < 0.45:
				var away := feet - hub_w
				p.vehicle_hit(100000.0, away, 12.0)
				return


## Shortest distance between the segments p1-q1 and p2-q2.
func _seg_seg_dist(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> float:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	var s := 0.0
	var t := 0.0
	if a <= 0.000001 and e <= 0.000001:
		return r.length()
	if a <= 0.000001:
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= 0.000001:
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var den := a * e - b * b
			if den > 0.000001:
				s = clampf((b * f - c * e) / den, 0.0, 1.0)
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	return (p1 + d1 * s).distance_to(p2 + d2 * t)
