extends "res://vehicles/drone/DroneApi.gd"


func setup(p: Node3D, start: Vector3, cruise_y: float) -> void:
	player = p
	position = start
	_cruise_y = cruise_y
	if p is CollisionObject3D:
		_exclude.append((p as CollisionObject3D).get_rid())


## Section 6: the drone is gone (called by DroneSystem right after the explosion). Safe to call twice.
func destroy() -> void:
	if _dead:
		return
	_dead = true
	visible = false
	_stop_audio()
	set_physics_process(false)
	set_process(false)
	queue_free()


func is_dead() -> bool:
	return _dead


## Section 7: the pilot died. The link is gone: sticks ignored, motors stop, the body tumbles, it falls and explodes on the first contact.
func lose_control() -> void:
	if state != State.PILOT or _lost or _dead:
		return
	_lost = true
	strike_active = false
	_lost_t = 0.0
	set_controls(0.0, 0.0, 0.0, 0.0)
	_lost_spin = Vector3(randf_range(-3.5, 3.5), randf_range(-2.5, 2.5), randf_range(-4.5, 4.5))


## STUNT: one flip / barrel roll in the direction of the move stick (forward = front flip, back = back flip, left / right = barrel roll;
## stick centred = back flip). The whole body turns, so the camera turns with it. Returns false when it cannot start now.
func start_flip(rol: float, thr: float) -> bool:
	if state != State.PILOT or _lost or _dead or strike_active or _flip_t >= 0.0 or _flip_cd > 0.0 or battery <= 0.0:
		return false
	var b := global_transform.basis.orthonormalized()
	var dir := Vector3.ZERO
	if absf(thr) < 0.3 and absf(rol) < 0.3:
		_flip_axis = Vector3(1, 0, 0)       # back flip
		dir = b.z
	elif absf(thr) >= absf(rol):
		if thr > 0.0:
			_flip_axis = Vector3(-1, 0, 0)  # front flip (nose goes down and over)
			dir = -b.z
		else:
			_flip_axis = Vector3(1, 0, 0)
			dir = b.z
	elif rol > 0.0:
		_flip_axis = Vector3(0, 0, -1)      # barrel roll to the right
		dir = b.x
	else:
		_flip_axis = Vector3(0, 0, 1)
		dir = -b.x
	_flip_t = 0.0
	vel += dir * FLIP_IMPULSE + Vector3.UP * FLIP_POP
	battery = maxf(0.0, battery - FLIP_BATTERY)
	return true


func is_flipping() -> bool:
	return _flip_t >= 0.0


func _reset_body_fx() -> void:
	_flip_t = -1.0
	_flip_cd = 0.0
	_bank = 0.0
	_lean = 0.0
	_wob = Vector3.ZERO
	_wob_v = Vector3.ZERO


## Touch aiming: yaw / pitch change in radians (drag right = look right, drag up = look up).
func add_look(dyaw: float, dpitch: float) -> void:
	if state != State.PILOT or _lost or _dead or strike_active:
		return
	_yaw += dyaw
	_pitch_a = clampf(_pitch_a + dpitch, -LOOK_MAX, LOOK_MAX)


func is_lost() -> bool:
	return _lost


func is_hovering() -> bool:
	return state == State.HOVER


func is_piloted() -> bool:
	return state == State.PILOT


## Section 4: the player looks through the drone. Only possible while it hovers.
func enter_pilot() -> void:
	if state != State.HOVER:
		return
	state = State.PILOT
	strike_active = false
	_strike_sent = false
	vel = Vector3.ZERO
	ang_vel = Vector3.ZERO
	thrust_g = 1.0
	_yaw = global_transform.basis.get_euler().y
	_pitch_a = 0.0
	_roll_a = 0.0
	_idle_t = 0.0
	_leveling = false
	_reset_body_fx()
	_tilt.rotation = Vector3.ZERO
	set_controls(0.0, 0.0, 0.0, 0.0)


## Back to hovering above the player (it flies back to the hover point by itself).
func exit_pilot() -> void:
	_track_clear()
	if state != State.PILOT:
		return
	state = State.HOVER
	strike_active = false
	if cam != null:   # the FPV picture effects stop with the flight
		cam.rotation.z = 0.0
		cam.h_offset = 0.0
		cam.v_offset = 0.0
		cam.fov = CAM_FOV
	_fx_roll = 0.0
	_reset_body_fx()
	_leveling = true   # the body turns upright again (the automatic hover takes over)
	ang_vel = Vector3.ZERO
	set_controls(0.0, 0.0, 0.0, 0.0)


func set_controls(pitch: float, roll: float, yaw: float, throttle: float) -> void:
	ctl_pitch = clampf(pitch, -1.0, 1.0)
	ctl_roll = clampf(roll, -1.0, 1.0)
	ctl_yaw = clampf(yaw, -1.0, 1.0)
	ctl_throttle = clampf(throttle, -1.0, 1.0)


## Height above the ground under the drone (metres, updated ~5 times a second).
func height_agl() -> float:
	return _agl


## Compass heading 0..360 (0 = north = -Z, 90 = east = +X).
func heading_deg() -> float:
	var f := -global_transform.basis.z
	return fposmod(rad_to_deg(atan2(f.x, -f.z)), 360.0)
