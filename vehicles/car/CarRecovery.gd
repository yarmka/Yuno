extends "res://vehicles/car/CarHits.gd"
## استعادة السيارة: الانقلاب (تعدل نفسها بعد 5 ثواني) + الغرق في البحيرة / البحر (تطفو ميتة ثم تغوص).

const WaterQ = preload("res://world/WaterQuery.gd")
const FLOOD_DEPTH := 0.35        # m: the water stands this far above the car's origin = water in the cabin / engine
const FLOOD_WET_S := 0.8         # s: it must stay that deep this long (a quick ford does not kill it)
const FLOOD_FLOAT_S := 25.0      # s: it floats on top, dead, then it goes down
const FLOOD_FLOAT_DY := -0.15    # m: the car's origin floats this far above the surface (negative = a bit under)


# ───────────── self-righting: flipped for 5 s -> the car rolls over by itself towards the side with no obstacles ─────────────

func _side_clearance(origin: Vector3, dir: Vector3) -> float:
	var space := get_world_3d().direct_space_state
	var best := 99.0
	for h in [0.0, 0.8, 1.6]:
		var o: Vector3 = origin + Vector3.UP * h
		var q := PhysicsRayQueryParameters3D.create(o, o + dir * 3.6, 1)
		q.exclude = _ex()
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			best = minf(best, o.distance_to(hit["position"] as Vector3))
	return best


func _begin_righting() -> void:
	var xf := chassis.global_transform
	var fwd_h := Vector3(xf.basis.z.x, 0.0, xf.basis.z.z)
	if fwd_h.length() < 0.2:   # nose straight up / down: use the side axis instead
		fwd_h = Vector3(xf.basis.x.x, 0.0, xf.basis.x.z)
	fwd_h = fwd_h.normalized()
	var side := Vector3(xf.basis.x.x, 0.0, xf.basis.x.z).normalized()
	if side.length() < 0.1:
		side = fwd_h.cross(Vector3.UP).normalized()
	var com := chassis.to_global(chassis.center_of_mass)
	var c_a := _side_clearance(com, side)
	var c_b := _side_clearance(com, -side)
	var d_s := side if c_a >= c_b else -side    # the side with more free room (no walls / objects)
	var u := xf.basis.y
	var a1 := u.signed_angle_to(d_s, fwd_h)
	var sg := 1.0 if a1 >= 0.0 else -1.0
	var ang := fposmod(sg * u.signed_angle_to(Vector3.UP, fwd_h), TAU)
	if ang > PI * 1.3:   # (nearly on its side, the free side is the "wrong" way round): the short way is fine
		ang -= TAU
	_right_ang = sg * ang
	_right_axis = fwd_h
	_right_b0 = xf.basis
	_right_p0 = xf.origin
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(com + Vector3.UP * 3.0, com + Vector3.DOWN * 12.0, 1)
	q.exclude = _ex()
	var hit := space.intersect_ray(q)
	var gy: float = (hit["position"] as Vector3).y if not hit.is_empty() else (xf.origin.y - 1.2)
	_right_y1 = gy + 0.55
	_right_t = 0.0
	_righting = true
	chassis.linear_velocity = Vector3.ZERO
	chassis.angular_velocity = Vector3.ZERO
	chassis.freeze = true


func _update_righting(delta: float) -> void:
	_right_t += delta
	var t := clampf(_right_t / RIGHT_DUR, 0.0, 1.0)
	var e := t * t * (3.0 - 2.0 * t)
	var b := Basis(_right_axis, _right_ang * e) * _right_b0
	var p := _right_p0
	p.y = lerpf(_right_p0.y, _right_y1, e) + sin(t * PI) * 0.5
	chassis.global_transform = Transform3D(b.orthonormalized(), p)
	if t >= 1.0:
		_righting = false
		_flipped = false
		_flip_t = 0.0
		chassis.linear_velocity = Vector3.ZERO
		chassis.angular_velocity = Vector3.ZERO
		chassis.freeze = false


# ───────────── lake / sea: the car floats, is ruined, then sinks ─────────────
func _flood_probe_tick(delta: float) -> void:
	if _flooded or _remote or chassis == null:
		return
	_flood_probe -= delta
	if _flood_probe > 0.0:
		return
	_flood_probe = 0.2
	if not visible or chassis.global_position.y < -100.0:   # waiting in the stash (far below the sea level): it is NOT in the water, never flood it there
		_flood_wet_t = 0.0
		_in_water = false
		return
	var surf: float = WaterQ.surface_y(chassis.global_position, false)
	var has: bool = surf > WaterQ.NO_WATER * 0.5
	var dep: float = surf - chassis.global_position.y if has else -1000.0
	_in_water = has and dep > 0.1
	_flood_wet_t = _flood_wet_t + 0.2 if (has and dep > FLOOD_DEPTH) else 0.0
	if _flood_wet_t >= FLOOD_WET_S:
		_start_flood()


func _start_flood() -> void:
	_flooded = true
	_flood_done = false
	_flood_t = 0.0
	_in_water = true
	if _eng != null:
		_eng.stop()
	if _horn != null:
		_horn.stop()
	if _fx != null:
		_fx.stop()
	if _tyre != null:
		_tyre.silence()
	_eng_started = false
	_gas_v = 0.0
	_lights_on = false
	for l in _lights:
		l.visible = false
	_update_lamps()
	chassis.freeze = false


## Dead car in the water: it floats on the surface (upright, slowly drifting to a stop), after FLOOD_FLOAT_S it goes down and rests on the bottom.
func _flood_physics(delta: float) -> void:
	if _flood_done:
		return
	chassis.freeze = false
	_flood_t += delta
	_gas_v = 0.0
	_spin = 0.0
	_slide = 0.0
	_ws = 0.0
	_whl_w[0] = 0.0
	_whl_w[1] = 0.0
	_whf_w[0] = 0.0
	_whf_w[1] = 0.0
	global_transform = chassis.global_transform
	var m: float = chassis.mass
	var vel: Vector3 = chassis.linear_velocity
	var pos: Vector3 = chassis.global_position
	var surf: float = WaterQ.surface_y(pos, false)
	var wet: bool = surf > WaterQ.NO_WATER * 0.5 and pos.y < surf + 0.4
	if wet:
		if _flood_t < FLOOD_FLOAT_S:
			var err: float = (surf + FLOOD_FLOAT_DY) - pos.y
			var a: float = 9.8 + clampf(err * 14.0 - vel.y * 5.0, -6.0, 14.0)   # cancels gravity, spring to the surface
			chassis.apply_central_force(Vector3.UP * m * a)
			var up: Vector3 = chassis.global_transform.basis.y
			chassis.apply_torque(up.cross(Vector3.UP) * m * 5.0)          # it stays (almost) upright on the surface
		else:
			chassis.apply_central_force(Vector3.UP * m * 9.8 * 0.6)         # sinking: part of its weight is held by the air inside
			chassis.apply_central_force(Vector3.UP * (-vel.y) * m * 1.8)    # (the water caps the sinking speed at about 2 m/s)
		chassis.apply_central_force(-Vector3(vel.x, 0.0, vel.z) * m * 0.9)   # the water holds it back
		chassis.angular_velocity *= maxf(1.0 - 1.5 * delta, 0.0)
		_flood_rest_t = _flood_rest_t + delta if (_flood_t > FLOOD_FLOAT_S and vel.length() < 0.15) else 0.0
		if _flood_rest_t > 1.5:   # on the bottom and still: it stays there
			_flood_done = true
			chassis.linear_velocity = Vector3.ZERO
			chassis.angular_velocity = Vector3.ZERO
			chassis.freeze = true
