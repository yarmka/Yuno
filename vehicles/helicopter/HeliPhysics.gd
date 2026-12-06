extends "res://vehicles/helicopter/HeliControls.gd"


## Smooth, continuous vibration (two sines per axis) instead of a new random kick every tick.
func _shake_noise() -> Vector3:
	var t := Time.get_ticks_msec() * 0.001
	return Vector3(sin(t * 37.0) * 0.6 + sin(t * 23.1) * 0.4, 0.0, cos(t * 31.0) * 0.6 + cos(t * 17.3) * 0.4)


func _physics_process(delta: float) -> void:
	if chassis == null:
		return
	if net_puppet:
		_puppet_physics(delta)
		return
	# pose of this node = pose of the chassis
	global_transform = chassis.global_transform
	_update_agl()
	_blade_kill_check(chassis.global_transform)
	var tcn := _tc()
	if tcn != null:
		_opts = tcn.heli_settings
	_apply_body_opts()

	_grace = maxf(_grace - delta, 0.0)
	if exploded:
		return
	if _fuse >= 0.0:
		_fuse -= delta
		if _fuse <= 0.0:
			_explode()
			return
	if chassis is HeliBody and _grace <= 0.0:
		var dv := (_prev_v - chassis.linear_velocity).length()   # real speed lost in the last step
		if (chassis as HeliBody).total_impulse / MASS >= EXPLODE_SPEED and dv >= EXPLODE_SPEED * 0.7:
			hull_hp = 0.0
			_explode()   # a hard crash or a fall
			return
		if not tail_broken and (chassis as HeliBody).tail_impulse / MASS >= TAIL_BREAK_SPEED and dv >= 3.5:
			_break_tail()
	_prev_v = chassis.linear_velocity
	_pilot_controls()
	# ── inputs (only the pilot) ──
	var pitch := 0.0
	var roll := 0.0
	var yaw := 0.0
	var lift := false
	var descend := false
	if piloted:
		pitch = float(_key(KEY_W)) - float(_key(KEY_S))         # forward / back (relative to the camera)
		roll = float(_key(KEY_D)) - float(_key(KEY_A))          # right / left (relative to the camera)
		yaw = float(_key(KEY_E)) - float(_key(KEY_Q))           # turn the nose by hand
		lift = _key(KEY_SPACE)
		descend = _key(KEY_C) or _key(KEY_CTRL)
		pitch = clampf(pitch + float(_ext["pitch"]), -1.0, 1.0)
		roll = clampf(roll + float(_ext["roll"]) + float(_ext["yaw"]), -1.0, 1.0)   # touch stick left / right = move left / right (camera-relative)
		yaw = 0.0 if tail_broken else clampf(yaw, -1.0, 1.0)   # no tail rotor: no yaw control
		lift = lift or bool(_ext["lift"])
		descend = descend or bool(_ext["descend"])
		# the engine starts ONLY when the lift button is pressed
		if lift and not engine_on and not wrecked:
			_start_engine()

	# ── rotor speed: slow spin-up / spin-down ──
	var rate := (1.0 / SPIN_UP_TIME) if engine_on else (1.0 / SPIN_DOWN_TIME)
	rotor_power = move_toward(rotor_power, 1.0 if engine_on else 0.0, rate * delta)
	if engine_on and not _opt("spin_up"):
		rotor_power = 1.0                    # setting off: no slow spin-up
	_main_ang = fposmod(_main_ang + rotor_power * ROTOR_MAX_RAD * delta, TAU)
	_tail_ang = fposmod(_tail_ang + rotor_power * ROTOR_MAX_RAD * TAIL_RATIO * delta, TAU)
	if _rotor != null:
		_rotor.rotation.y = _main_ang
	elif _main_rotor != null:
		_main_rotor.rotation.y = _main_ang        # fallback: the one-piece original rotor
	if _tail_rotor != null and not tail_broken:
		_tail_rotor.rotation.x = _tail_ang

	# parked: freeze the body when nobody flies it, the rotor stopped and it stands still
	if not piloted and not engine_on and rotor_power <= 0.0 and _agl < 0.6 \
			and chassis.linear_velocity.length() < 0.2 and chassis.angular_velocity.length() < 0.15:
		_parked_t += delta
		if _parked_t > 1.0 and not chassis.freeze:
			chassis.freeze = true
	else:
		_parked_t = 0.0
	if chassis.freeze:
		_update_sound(delta)
		return

	var xf := chassis.global_transform
	var bas := xf.basis.orthonormalized()
	var g := float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))

	# ── lift: thrust along the body's UP axis, grows with rotor speed squared ──
	var target_col := COLLECTIVE_HOVER
	if engine_on:
		if lift:
			target_col = COLLECTIVE_UP
		elif descend:
			target_col = COLLECTIVE_DOWN
	_collective = move_toward(_collective, target_col, COLLECTIVE_RATE * (2.4 if target_col < _collective else 1.0) * delta)   # drops the lift faster than it adds it
	if rotor_power > 0.01 and not wrecked and _opt("rotor_hit"):
		_blade_collisions(delta, xf, g)
	var lift_eff := _lift_factor()
	var up_dot := bas.y.dot(Vector3.UP)
	var lc_on := _opt("lift_cut")
	if lc_on and up_dot < LIFT_CUT_DOT:
		lift_cut = true
		_lift_gate = 0.0                     # upside down: the lift stops at once
	elif (up_dot > LIFT_BACK_DOT or not lc_on) and lift_cut:
		lift_cut = false
	if not lift_cut:
		_lift_gate = move_toward(_lift_gate, 1.0, LIFT_RESTORE_RATE * delta)
	var tilt_comp := 1.0 / clampf(up_dot, 0.7, 1.0) if (up_dot > 0.5 and _opt("tilt_comp")) else 1.0   # the collective compensates the lost vertical lift while tilted
	var thrust := MASS * g * rotor_power * rotor_power * _collective * lift_eff * tilt_comp * _lift_gate
	chassis.apply_central_force(bas.y * thrust)
	if lift_eff < 1.0 and rotor_power > 0.3 and _opt("shake"):   # damaged / missing blade: the rotor is out of balance and shakes the body
		chassis.apply_torque(bas * (_shake_noise() * INERTIA * 1.2 * (1.0 - lift_eff) * rotor_power))

	# ── drag: smooth speeds, nothing is capped by hand ──
	var v := chassis.linear_velocity
	var vh := Vector3(v.x, 0.0, v.z)
	var kh := DRAG_H_LIN + DRAG_H_ROTOR * rotor_power * _lift_gate
	# braking: stick against the motion (full) or released (half) = extra drag + a faster swing to the braking tilt
	_brake_k = 0.0
	if vh.length() > 3.0 and _agl > GROUND_AGL:
		var cf0 := _camera_forward(bas)
		var mv0 := cf0 * pitch + cf0.cross(Vector3.UP) * roll
		if mv0.length() < 0.1:
			_brake_k = 0.5
		elif mv0.normalized().dot(vh.normalized()) < -0.2:
			_brake_k = 1.0
	if _brake_k > 0.0:
		kh += (BRAKE_DRAG if _brake_k >= 1.0 else RELEASE_DRAG) * rotor_power * _lift_gate
	var fh := -(vh * kh + vh * vh.length() * DRAG_H_QUAD) if _opt("drag_h") else Vector3.ZERO
	var kv := DRAG_V_LIN + DRAG_V_ROTOR * rotor_power * _lift_gate * (0.3 if v.y < 0.0 else 1.0)   # sinking: the rotor disc brakes much less (fast descent possible)   # no rotor-disc air cushion while the lift is cut: a natural fall
	var fv := -(v.y * kv + v.y * absf(v.y) * DRAG_V_QUAD) if _opt("drag_v") else 0.0
	chassis.apply_central_force(Vector3(fh.x, fv, fh.z) * MASS)

	# ── turning: torque-limited, heavy ──
	var auth := clampf((rotor_power - 0.3) / 0.7, 0.0, 1.0)   # no control without a running rotor
	if _agl < GROUND_AGL and _opt("ground_lock"):
		pitch = 0.0
		roll = 0.0
	var w_loc := bas.inverse() * chassis.angular_velocity
	# local axes: x = pitch (nose down +), y = yaw, z = roll (right side down +)
	var tgt: Vector3
	if bas.y.angle_to(Vector3.UP) < LEVEL_MAX_TILT:
		# camera-relative steering: the stick gives a world direction, the body tilts its rotor axis towards it (attitude control)
		var cf := _camera_forward(bas)
		var cr := cf.cross(Vector3.UP)
		var mv := (cf * pitch + cr * roll) * STICK_GAIN
		if mv.length() > 1.0:
			mv = mv.normalized()
		var u_t := (Vector3.UP + mv * TILT_TAN).normalized()
		var w_w := bas.y.cross(u_t) * TILT_GAIN
		var brk := 1.0 + (BRAKE_TILT_BOOST - 1.0) * _brake_k
		if w_w.length() > TILT_RATE * brk:
			w_w = w_w.normalized() * TILT_RATE * brk
		if mv.length() > 0.05 and _opt("yaw_align") and not tail_broken:
			var hf := Vector3(bas.z.x, 0.0, bas.z.z)
			if hf.length() > 0.1:
				w_w += Vector3.UP * clampf(hf.normalized().signed_angle_to(cf, Vector3.UP) * YAW_ALIGN_GAIN, -RATE_YAW, RATE_YAW)
		w_w += bas.y * (-yaw * RATE_YAW)
		tgt = bas.inverse() * w_w
	else:
		tgt = Vector3(pitch * RATE_PITCH, -yaw * RATE_YAW, roll * RATE_ROLL)   # tilted a lot: plain body-rate control so it can be recovered by hand
	var err := tgt - w_loc
	var bk := 1.0 + (BRAKE_TILT_BOOST - 1.0) * _brake_k
	var acc := Vector3(
		clampf(err.x * GAIN_PITCH, -ACC_PITCH * bk, ACC_PITCH * bk),
		clampf(err.y * GAIN_YAW, -ACC_YAW, ACC_YAW),
		clampf(err.z * GAIN_ROLL, -ACC_ROLL * bk, ACC_ROLL * bk))
	chassis.apply_torque(bas * (acc * INERTIA * auth * (RECOVER_TORQUE if lift_cut else 1.0)))
	if tail_broken and _agl > GROUND_AGL:
		chassis.apply_torque(bas.y * (-INERTIA.y * TAIL_SPIN * rotor_power))   # the rotor's torque is no longer cancelled: the body spins

	if DIAG:
		_diag(delta, pitch, roll)
	_update_sound(delta)


## Diagnostics: every 0.5 s while the stick is pushed, one line in user://heli_diag.txt (and the Output): speed, tilt, rotor, blade hits (+ what they hit), body contacts.
func _diag(delta: float, pitch: float, roll: float) -> void:
	_diag_minpow = minf(_diag_minpow, rotor_power)
	_diag_t += delta
	if _diag_t < 0.5 or not piloted or (absf(pitch) < 0.05 and absf(roll) < 0.05):
		return
	_diag_t = 0.0
	if _diag_file == null:
		_diag_file = FileAccess.open("user://heli_diag.txt", FileAccess.WRITE)
		print("Helicopter DIAG file: ", ProjectSettings.globalize_path("user://heli_diag.txt"))
	var bas := chassis.global_transform.basis
	var cf := _camera_forward(bas)
	var contacts: Array[String] = []
	for b in chassis.get_colliding_bodies():
		contacts.append(str(b.get_path()))
	var fwd_speed := chassis.linear_velocity.dot(cf)
	var line := "stick(p=%.2f r=%.2f) speed=%.1fkmh along_cam_fwd=%.1fm/s vy=%.1f tilt=%.0f rotor=%.2f minrotor=%.2f agl=%.1f blade_hits=%d last_hit=%s contacts=%s fps=%d off=%s" % [
		pitch, roll, speed_kmh(), fwd_speed, chassis.linear_velocity.y, rad_to_deg(bas.y.angle_to(Vector3.UP)), rotor_power, _diag_minpow, _agl,
		_diag_hits, _diag_hit, str(contacts), int(Engine.get_frames_per_second()), str(_opts.keys().filter(func(k): return not bool(_opts[k])))]
	print(line)
	if _diag_file != null:
		_diag_file.store_line(line)
		_diag_file.flush()
	_diag_hits = 0
	_diag_minpow = 1.0
