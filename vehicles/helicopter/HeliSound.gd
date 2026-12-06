extends "res://vehicles/helicopter/HeliPhysics.gd"


## Horizontal direction the active camera looks at (the stick is relative to it); falls back to the nose.
func _camera_forward(bas: Basis) -> Vector3:
	var nose := Vector3(bas.z.x, 0.0, bas.z.z)
	nose = nose.normalized() if nose.length() > 0.01 else Vector3.FORWARD
	var cam := get_viewport().get_camera_3d()
	if cam == null or not _opt("cam_rel"):
		return nose                            # setting off: the stick is relative to the nose, not to the camera
	var cb := cam.global_transform.basis
	var f := Vector3(-cb.z.x, 0.0, -cb.z.z)
	if f.length() < 0.2:                       # looking straight up / down: the screen's up direction is "forward"
		f = Vector3(cb.y.x, 0.0, cb.y.z)
	return f.normalized() if f.length() > 0.05 else nose


func _update_agl() -> void:
	var space := get_world_3d().direct_space_state
	var p := chassis.global_position + Vector3.UP * 0.5
	var q := PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 1200.0, 1)
	var agl_ex: Array[RID] = [chassis.get_rid()]
	agl_ex.append_array(_pilot_rids)
	q.exclude = agl_ex
	var h := space.intersect_ray(q)
	_agl = (p.y - (h["position"] as Vector3).y - 0.5) if not h.is_empty() else 1000.0


func _snd_player(id: String, looped: bool) -> AudioStreamPlayer3D:
	if not GameSfx.has(id):
		return null
	var s: AudioStream = GameSfx.looped(id) if looped else GameSfx.stream(id, 0)
	if s == null:
		return null
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.unit_size = 30.0
	p.max_distance = 400.0
	p.max_db = 0.0
	p.volume_db = -80.0
	p.bus = GameSfx.bus_name()
	add_child(p)
	return p


static func _gdb(g: float) -> float:
	return linear_to_db(maxf(g, 0.0001))


## Pitch of the rotor / turbine for a rotor speed 0..1 (measured on the recording: it spools up fast and flattens near full speed).
static func _rotor_pitch(rp: float) -> float:
	return 0.40 + 0.60 * (1.0 - pow(1.0 - clampf(rp, 0.0, 1.0), 1.8))


## A recording (start / stop): only its volume is driven here, it is started by the state machine.
func _snd_rec(p: AudioStreamPlayer3D, g: float) -> void:
	if g < 0.003:
		if p.playing:
			p.stop()
		return
	p.volume_db = SND_ENGINE_DB + _gdb(g)
	p.pitch_scale = 1.0


## A looped layer: plays while its gain is audible.
func _snd_live(p: AudioStreamPlayer3D, g: float, db: float, pitch: float) -> void:
	if g < 0.003:
		if p.playing:
			p.stop()
		return
	if not p.playing:
		p.play()
	p.volume_db = db + _gdb(g)
	p.pitch_scale = clampf(pitch, 0.3, 1.5)


## 1 = the nose points at the listener, -1 = the tail does (the rotor slap carries forward). Only for a helicopter seen from outside.
func _snd_front() -> float:
	if piloted or chassis == null:
		return 0.0
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return 0.0
	var d := cam.global_position - chassis.global_position
	var l := d.length()
	if l < 2.0:
		return 0.0
	return clampf(chassis.global_transform.basis.z.normalized().dot(d / l), -1.0, 1.0)


func _update_sound(delta: float) -> void:
	if chassis == null:
		return
	var v := chassis.linear_velocity
	if not v.is_finite():
		v = Vector3.ZERO
	var k := 1.0 - exp(-2.5 * delta)
	_snd_spd = lerpf(_snd_spd, clampf(Vector2(v.x, v.z).length() / 30.0, 0.0, 1.0), k)
	_snd_air = lerpf(_snd_air, clampf(v.length() / 32.0, 0.0, 1.0), k)
	_snd_vy = lerpf(_snd_vy, clampf(v.y, -60.0, 60.0), 1.0 - exp(-5.0 * delta))
	_snd_ph += delta
	if _snd_loop != null:
		_snd_engine(delta)
	_update_warning(delta)


func _snd_engine(delta: float) -> void:
	var rp := clampf(rotor_power, 0.0, 1.0)
	var eng := engine_on and not wrecked
	# ── state changes (edges of engine_on) ──
	if eng and not _snd_eng_prev:
		if rp < 0.35:
			_snd_state = SND_STARTING
			if _snd_stop != null:
				_snd_stop.stop()
			if _snd_start != null:
				_snd_start.play()
		else:
			_snd_state = SND_RUNNING               # started again while still spinning: the live loop takes over, the recording fades out
	elif _snd_eng_prev and not eng:
		if rp < 0.05:
			_snd_state = SND_OFF
		else:
			_snd_state = SND_STOPPING
			if _snd_start != null:
				_snd_start.stop()
			if _snd_stop != null:
				_snd_stop.play(clampf((1.0 - rp) * 4.0, 0.0, 6.0))   # stopped while still spooling up: join the spin-down where it matches
	_snd_eng_prev = eng

	# ── cross-fade between the recordings and the live loop ──
	var w_t := 0.0
	var w_rate := 2.5
	match _snd_state:
		SND_STARTING:
			w_t = 1.0 if _snd_start == null else smoothstep(0.9, 1.0, rp)
			w_rate = 4.0
			if _snd_w >= 0.999:
				_snd_state = SND_RUNNING
		SND_RUNNING:
			w_t = 1.0
		SND_STOPPING:
			w_t = 1.0 if _snd_stop == null else 0.0
			if rp <= 0.004 or (_snd_stop != null and not _snd_stop.playing):
				_snd_state = SND_OFF
				w_t = 0.0
		_:
			w_t = 0.0
	_snd_w = move_toward(_snd_w, w_t, w_rate * delta)
	var rec_g := cos(_snd_w * PI * 0.5)
	var live_g := sin(_snd_w * PI * 0.5)
	if _snd_start != null:
		_snd_rec(_snd_start, rec_g if _snd_state == SND_STARTING else 0.0)
	if _snd_stop != null:
		_snd_rec(_snd_stop, rec_g if (_snd_state == SND_STOPPING or (_snd_state == SND_RUNNING and _snd_stop.playing)) else 0.0)

	# ── what the pilot does / what the helicopter does -> the live mix ──
	var coll_k := clampf((_collective - COLLECTIVE_HOVER) / (COLLECTIVE_UP - COLLECTIVE_HOVER), -1.0, 1.0)
	var climb_k := clampf(_snd_vy / 6.0, -1.0, 1.0)
	var load_k := clampf(0.6 * coll_k + 0.4 * climb_k, -1.0, 1.0)     # climbing / pulling lift = the engine works harder
	var sink_k := clampf(-_snd_vy / 14.0, 0.0, 1.0)
	var imb := 1.0 - _lift_factor()                                      # damaged / missing blades: the rotor is out of balance
	var base_pitch := _rotor_pitch(rp)
	var drift := 0.004 * sin(_snd_ph * 1.7) + 0.003 * sin(_snd_ph * 0.61 + 1.3)   # tiny slow drift: the short loop never sounds like a loop
	var wob := imb * 0.035 * sin(_snd_ph * TAU * 9.0)
	var eng_pitch := base_pitch * (1.0 + 0.035 * load_k + 0.025 * _snd_spd - 0.012 * sink_k + drift + wob)
	var eng_db := lerpf(-26.0, 0.0, pow(rp, 0.8)) + 1.8 * load_k + 1.2 * _snd_spd + 0.5 * sin(_snd_ph * 1.1 + 0.4)
	_snd_live(_snd_loop, live_g if rp > 0.01 else 0.0, SND_ENGINE_DB + eng_db, eng_pitch)

	if _snd_blades != null:
		_snd_bl = move_toward(_snd_bl, pow(smoothstep(0.4, 1.0, rp), 1.5), 2.5 * delta)
		var front := _snd_front()
		var bl_db := -7.0 + 4.0 * _snd_spd + 5.0 * sink_k + 4.0 * imb + front * 3.0 * (0.35 + 0.65 * _snd_spd)
		_snd_live(_snd_blades, _snd_bl, bl_db, base_pitch * (1.0 - 0.03 * load_k) * (1.0 + 0.5 * wob))
	if _snd_wind != null:
		_snd_wi = move_toward(_snd_wi, pow(smoothstep(0.05, 0.95, _snd_air), 1.2), 2.0 * delta)
		_snd_live(_snd_wind, _snd_wi, -6.0 if piloted else -14.0, 0.75 + 0.5 * _snd_air)

	# Doppler only for a helicopter seen from outside (the pilot's camera flies with it)
	var dop := AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED if piloted else AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	for sp in [_snd_loop, _snd_blades, _snd_wind, _snd_start, _snd_stop]:
		if sp != null and sp.doppler_tracking != dop:
			sp.doppler_tracking = dop


## Sink-rate warning: the aircraft warning tone loops while the pilot drops fast; higher and louder when the ground is close.
func _update_warning(delta: float) -> void:
	if _snd_warn == null:
		return
	var want := false
	if piloted and not exploded and chassis != null:
		if _warn_active:
			want = _snd_vy < -WARN_SINK_OFF and _agl > 1.5
		else:
			want = _snd_vy < -WARN_SINK_ON and _agl > WARN_MIN_AGL
	_warn_active = want
	var urgent := want and (_agl / maxf(-_snd_vy, 0.5)) < WARN_URGENT_S
	_warn_gain = move_toward(_warn_gain, 1.0 if want else 0.0, (14.0 if want else 9.0) * delta)
	_snd_warn.pitch_scale = lerpf(_snd_warn.pitch_scale, 1.14 if urgent else 1.0, 1.0 - exp(-6.0 * delta))
	if _warn_gain > 0.003:
		if not _snd_warn.playing:
			_snd_warn.play()
		_snd_warn.volume_db = _gdb(_warn_gain) - 1.5 + (2.5 if urgent else 0.0)
	elif _snd_warn.playing:
		_snd_warn.stop()


## Wreck: every engine layer fades out and stays silent.
func _snd_kill() -> void:
	_snd_state = SND_OFF
	_snd_w = 0.0
	_warn_active = false
	_warn_gain = 0.0
	for sp in [_snd_loop, _snd_blades, _snd_wind, _snd_start, _snd_stop]:
		if sp != null and is_instance_valid(sp) and sp.playing:
			GameSfx.stop_fade(sp, 0.3)
	if _snd_warn != null and _snd_warn.playing:
		_snd_warn.stop()
