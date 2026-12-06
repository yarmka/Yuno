extends "res://player/parts/PlayerSetup.gd"


## A bullet from another player hit this (local) player: damage (already scaled by the zone), then a bleeding wound.
func bullet_hit(amount: float, hit_direction: Vector3, zone: String = "chest") -> void:
	if _dead or health == null or is_puppet:
		return
	take_damage(amount, hit_direction)
	if health.is_dead:
		return
	if _mv_hub != null:
		_mv_hub.on_hit(zone, hit_direction, amount)   # new movement modules: body reaction (synced) + balance / stumble
	if zone == "leg":
		leg_hits += 1
		if leg_hits > LIMP_LEG_HITS:
			limping = true
	var b: Array = BULLET_BLEED.get(zone, BULLET_BLEED["chest"])
	health.start_bleeding(float(b[0]), float(b[1]))
	BulletFx.blood(get_tree().current_scene, global_position + Vector3(0.0, float(BULLET_BLOOD_Y.get(zone, 1.2)), 0.0), hit_direction)


# ───────────────────────────── hit by a car (section 3) ─────────────────────────────
## A car hit THIS (local) player. Called by LanNet._car_hit (another player's car / the host's traffic car) or by VehicleImpact (host traffic car, local).
## Authority: this device decides the result for its own body (damage, ragdoll, control lock) and tells everybody with LanNet.send_fall().
## amount = damage the attacker calculated, impulse = push direction * strength, speed = car speed (m/s).
func vehicle_hit(amount: float, impulse: Vector3, speed: float) -> void:
	if _dead or health == null or is_puppet or car_busy or health.invulnerable:
		return
	var now := Time.get_ticks_msec()
	if now - _car_hit_ms < 400:                # the same contact is never counted twice
		return
	_car_hit_ms = now
	var sev: float = clampf(pow(clampf((amount - 12.0) / 148.0, 0.0, 1.0), 1.0 / 1.15), 0.0, 1.0)
	var flat := Vector3(impulse.x, 0.0, impulse.z)
	var dir: Vector3 = flat.normalized() if flat.length() > 0.01 else -global_basis.z
	var launch: Vector3 = dir * speed * lerpf(0.45, 0.9, sev) + Vector3.UP * (1.5 + 4.5 * sev)
	var push: Vector3 = dir * (40.0 + 260.0 * sev)
	var lan: Node = get_tree().get_first_node_in_group("lan_net")
	BulletFx.blood(get_tree().current_scene, global_position + Vector3(0.0, 1.1, 0.0), dir)
	if amount >= health.health:                 # lethal: the death ragdoll flies with the car's speed
		if lan != null:
			lan.call("send_fall", 1, launch, push)
		velocity = launch
		take_damage(amount, dir * 3.0)
		return
	take_damage(amount, dir)
	if health.is_dead:
		return
	health.start_bleeding(10.0 + 20.0 * sev, 0.3 + 0.5 * sev)
	if not _knocked:
		_begin_knock(launch, push, lerpf(2.5, 5.0, sev))


func is_down() -> bool:
	return _knocked


func _begin_knock(launch: Vector3, push: Vector3, secs: float) -> void:
	_knocked = true
	_knock_t = secs
	_knock_wait = 0.0
	_rolling = false
	_knock_fp = _first_person
	if not controls_locked:
		controls_locked = true
		_knock_locked = true
	velocity = Vector3.ZERO
	_blast_vel = Vector3.ZERO
	collision_shape.set_deferred("disabled", true)
	_stop_fall_scream(0.05)
	GameSfx.play(self, "player_scream", -3.0)
	if _anim_tree != null:
		_anim_tree.active = false
	if _head_look != null:
		_head_look.active = false
	_first_person = false
	_camera_transition_active = false
	_update_first_person_fade()
	_target_spring_length = clampf(_cam_distance * 1.3, 1.3, DEATH_CAMERA_DISTANCE)   # knocked down: the camera stays close
	if _ragdoll != null:
		_ragdoll.start(launch, push)
	get_tree().call_group("lan_net", "send_fall", 1, launch, push)   # everybody sees the same fall


## The ragdoll is over: pick the get-up clip for the side the body lies on (back / belly), lay the character exactly where the
## ragdoll lies (turn + move so frame 0 of the clip overlaps it), blend the ragdoll pose into the clip, and tell everybody.
## _knocked stays true while the clip plays, so input, damage-knock, camera and movement stay locked.
## Fall ragdoll: the hips velocity is measured every frame; a sudden loss of speed = the body hit the ground (or a wall) -> damage.
## Returns true while the body is still moving fast (he does not get up yet).
func _tick_fall_impacts(delta: float) -> bool:
	var pos: Vector3 = _ragdoll.hips_position()
	var v: Vector3 = (pos - _fk_prev_p) / maxf(delta, 0.001) if _fk_prev_p != Vector3.ZERO else Vector3.ZERO
	_fk_prev_p = pos
	_fk_cool -= delta
	var lost: float = _fk_prev_v.length() - v.length()
	if _fk_cool <= 0.0 and health != null and not health.is_dead and _fk_prev_v.length() > 5.0 and lost > 4.0:
		var dmg: float = clampf((lost - 3.0) * 2.2, 3.0, 30.0)
		if _bail_soft:   # thrown out of a car: sliding / a normal landing = scratches; a sudden stop (pole, wall, car) or a violent tumble = full damage
			var hp_b := _ragdoll.by_short.get("Hips") as PhysicalBone3D
			var spin: float = hp_b.angular_velocity.length() if hp_b != null else 0.0
			if lost < 9.0 and spin < 6.5:
				dmg = clampf((lost - 3.0) * 0.5, 1.0, 5.0)
		_fk_cool = 0.35
		take_damage(dmg, Vector3.ZERO)
		BulletFx.blood(get_tree().current_scene, pos, Vector3.UP)
	_fk_prev_v = v
	return v.length() > 1.5


const GETUP_SPEED: float = 1.9   # get-up clip playback speed (1.0 = original, was too slow)


func _begin_getup() -> void:
	if _dead or _getup_active or not _knocked:
		return
	if _ragdoll == null or not _ragdoll.active or _target_skeleton == null or _anim_player == null:
		_end_knock()
		return
	var up: bool = GetUpData.face_up(_target_skeleton, _ragdoll)
	var clip: StringName = GetUpData.clip_for(up)
	if not _anim_player.has_animation(clip):
		_end_knock()
		return
	var anim: Animation = _anim_player.get_animation(clip)
	var hips_y: float = _ragdoll.hips_position().y
	_ensure_getup_blend()
	_getup_blend.capture(_target_skeleton, _ragdoll)
	var shift: Vector3 = GetUpData.align(_target_skeleton, visual_root, _ragdoll, anim)
	_ragdoll.stop()
	collision_shape.disabled = false             # enabled BEFORE placing so the floor snap finds the ground
	_place_on_ground(Vector3(global_position.x + shift.x, hips_y, global_position.z + shift.z))
	_getup_blend.arm(_target_skeleton, GetUpData.MIX_TIME, anim, 1.0)
	_getup_active = true
	_getup_t = 0.0
	_getup_clip = clip
	_getup_len = anim.length
	_getup_prev = Vector2.ZERO
	_anim_player.speed_scale = GETUP_SPEED
	_anim_player.active = true
	_anim_player.play(clip)
	_anim_player.advance(0.0)                    # the first frame of the clip is applied NOW, not one frame later
	get_tree().call_group("lan_net", "send_fall", 2 if up else 3, Vector3.ZERO, Vector3.ZERO, visual_root.global_rotation.y, anim.length / GETUP_SPEED)


func _tick_getup(delta: float) -> void:
	if _dead:
		_cancel_getup()
		return
	_getup_t += delta * GETUP_SPEED
	velocity = Vector3.ZERO
	var m: Vector2 = GetUpData.motion_at(_getup_clip, minf(_getup_t, _getup_len))
	var d: Vector2 = m - _getup_prev
	_getup_prev = m
	if d != Vector2.ZERO:
		var w: Vector3 = _target_skeleton.global_basis * Vector3(d.x, 0.0, d.y)   # the hips travel of the clip, replayed on the body
		global_position += Vector3(w.x, 0.0, w.z)
	if _getup_t >= _getup_len:
		_end_knock(true)


func _cancel_getup() -> void:
	if not _getup_active:
		return
	_getup_active = false
	if _getup_blend != null:
		_getup_blend.disarm()
	if _anim_player != null:
		_anim_player.stop()


## Stands again. from_getup = the clip finished (the body already stands where the clip left it).
func _end_knock(from_getup: bool = false) -> void:
	if not _knocked:
		return
	_knocked = false
	_fall_knock = false
	_bail_soft = false
	_fk_prev_p = Vector3.ZERO
	_fall_land_t = -1.0
	_getup_active = false
	if _getup_blend != null:
		if from_getup:
			_getup_blend.exit_blend(0.4)   # the last pose of the clip fades into the locomotion pose: no pop
		else:
			_getup_blend.disarm()
	var at: Vector3 = global_position
	if _ragdoll != null and not from_getup:
		at = _ragdoll.hips_position()
		_ragdoll.stop()
	collision_shape.disabled = false             # enabled BEFORE placing so the floor snap finds the ground
	if _knock_locked:
		controls_locked = false
		_knock_locked = false
	if from_getup:
		velocity = Vector3.ZERO
		apply_floor_snap()
		_ctrl_ramp = 0.0                         # control returns gradually
	else:
		_place_on_ground(at)
	_set_crouched_forced(false)
	if _anim_tree != null:
		_anim_tree.active = true
		if _anim_playback != null:
			_anim_playback.start(&"locomotion")
			_last_state = &"locomotion"
	if _head_look != null:
		_head_look.active = true
	_first_person = _knock_fp
	_update_first_person_fade()
	_target_spring_length = _cam_distance
	_refresh_camera_mode_values()
	get_tree().call_group("lan_net", "send_fall", 0, Vector3.ZERO, Vector3.ZERO)


## Shove from an explosion or from the RPG's own back-blast (m/s). Horizontal part decays in about half a second.
func add_blast_push(v: Vector3) -> void:
	if _dead or is_puppet:
		return
	_blast_vel += Vector3(v.x, 0.0, v.z)
	if v.y > 0.0:
		velocity.y = maxf(velocity.y, v.y)


## Rocket blast on this (local) player. Lethal blasts kill at once and fling the body (ragdoll flies in `dir`);
## weaker ones hurt, make a wound and push.
func blast_hit(amount: float, dir: Vector3, push: float) -> void:
	if _dead or health == null or is_puppet:
		return
	var d := dir.normalized() if dir.length() > 0.01 else Vector3.UP
	if amount >= health.health:
		velocity = d * push
		take_damage(amount, d * 3.0)
		return
	take_damage(amount, d)
	if health.is_dead:
		return
	health.start_bleeding(8.0, 0.5)
	add_blast_push(d * push)


## Public damage entry point (weapons, hazards, scripts).
func take_damage(amount: float, hit_direction: Vector3 = Vector3.ZERO) -> void:
	if health != null:
		health.take_damage(amount, hit_direction)


func is_dead() -> bool:
	return _dead


## Death camera fixed on a world point (the exploded helicopter) instead of following the flying body.
func hold_death_camera(pos: Vector3, arm: float) -> void:
	if not _dead:
		return
	death_cam_anchor = pos
	_target_spring_length = arm
	camera_pivot.global_position = pos


## Hurt grunt (harder hit = louder and lower; a near-lethal hit also screams). A killing blow plays the death sound instead.
func _on_hurt_sound(amount: float, _hit_direction: Vector3) -> void:
	if is_puppet or _dead or health == null or health.health <= 0.0:
		return
	var heavy: float = clampf(amount / 40.0, 0.0, 1.0)
	GameSfx.play(self, "player_hurt", lerpf(-2.0, 2.0, heavy), lerpf(1.05, 0.95, heavy))
	if amount >= 55.0:
		GameSfx.play(self, "player_scream", -3.0)


func _update_fall_scream() -> void:
	if is_puppet or _dead or _fall_scream_used or _spawn_grace > 0.0 or _intro_active:
		return
	if _air_peak_y - global_position.y < FALL_SCREAM_DROP or velocity.y > -FALL_SCREAM_SPEED:
		return
	_fall_scream_used = true
	_fall_scream = GameSfx.play(self, "scream_fall_long" if randf() < 0.4 else "scream_fall_short")


func _stop_fall_scream(seconds: float = 0.12) -> void:
	if _fall_scream != null and is_instance_valid(_fall_scream):
		GameSfx.stop_fade(_fall_scream, seconds)
	_fall_scream = null


func _on_died(hit_direction: Vector3) -> void:
	if _dead:
		return
	_dead = true
	if not is_puppet:
		Wallet.lose(Wallet.DEATH_PENALTY, "death")   # every death of the local player costs money (never below 0); the HUD shows "-40"
	death_cam_anchor = null
	_cancel_getup()
	_knocked = false
	if _knock_locked:
		controls_locked = false
		_knock_locked = false
	_stop_fall_scream(0.05)
	GameSfx.play(self, "player_death")
	_death_position = global_position
	_has_death_position = true
	_death_floor_y = global_position.y - 0.15
	_death_focus = global_position + Vector3(0.0, 0.9, 0.0)
	_rolling = false
	var carried := velocity
	_blast_vel = Vector3.ZERO
	velocity = Vector3.ZERO
	collision_shape.set_deferred("disabled", true)
	if _anim_tree != null:
		_anim_tree.active = false
	if _head_look != null:
		_head_look.active = false
	_first_person = false
	_camera_transition_active = false
	_pitch = clampf(_pitch, -0.55, -0.2) # a readable angle on the fallen body, even if the player was looking up/down
	camera_pivot.rotation = Vector3(_pitch, _camera_yaw, 0.0)
	_target_spring_length = DEATH_CAMERA_DISTANCE
	_update_first_person_fade()
	if _ragdoll != null:
		_ragdoll.start(carried, hit_direction * 40.0)
	get_tree().call_group("lan_net", "local_died", hit_direction)
