extends "res://player/parts/PlayerAnimTree.gd"


func _smooth_curve() -> Curve:
	# Ease-in/ease-out crossfade instead of a linear one.
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.0), 0.0, 0.0)
	curve.add_point(Vector2(1.0, 1.0), 0.0, 0.0)
	return curve


func _add_blend_1d_point(space: AnimationNodeBlendSpace1D, alias_name: String, position: float) -> void:
	var clip_name := _find_clip([alias_name])
	if clip_name.is_empty():
		return
	var node := AnimationNodeAnimation.new()
	node.animation = clip_name
	space.add_blend_point(node, position, -1, StringName(alias_name))


func _add_blend_2d_point(space: AnimationNodeBlendSpace2D, alias_name: String, position: Vector2) -> void:
	var clip_name := _find_clip([alias_name])
	if clip_name.is_empty():
		return
	var node := AnimationNodeAnimation.new()
	node.animation = clip_name
	space.add_blend_point(node, position, -1, StringName(alias_name))


func _find_clip(candidates: Array) -> String:
	for candidate in candidates:
		var key: String = _normalize_clip_name(String(candidate))
		var path_key: String = "path:" + key
		if _animation_names.has(path_key):
			return String(_animation_names[path_key])
		var short_key: String = "clip:" + key
		if not _ambiguous_clip_aliases.has(short_key) and _animation_names.has(short_key):
			return String(_animation_names[short_key])
	return ""


func _play_clip(candidates: Array) -> float:
	if _anim_tree == null or _anim_playback == null or _anim_player == null:
		return 0.0
	var clip_name: String = _find_clip(candidates)
	if clip_name.is_empty():
		return 0.0
	var state_name: StringName = StringName(_clip_states.get(clip_name, &""))
	if state_name == &"":
		return 0.0
	if state_name != _last_state:
		var urgent: bool = state_name == &"jump" or state_name == &"run_jump" or state_name == &"land" or state_name == &"fall_loop" or state_name == &"roll" or state_name == &"mine" or SWIM_CLIP_STATES.has(String(state_name)) or MovementSystem.URGENT_STATES.has(String(state_name)) or MoveTransitions.URGENT_STATES.has(String(state_name)) or IdleTurnData.is_state(state_name)
		if _state_hold > 0.0 and not urgent:
			return _anim_player.get_animation(clip_name).length
		_anim_tree.active = true
		if _mv_hub != null:
			_mv_hub.before_travel(_last_state, state_name)   # new movement modules: crossfade time of this transition
		_anim_playback.travel(state_name)
		_last_state = state_name
		_state_hold = 0.18
	return _anim_player.get_animation(clip_name).length


## One pickaxe swing (clip "mine"). Returns the seconds it takes, 0 when it cannot start now (swimming, rolling, knocked, dead,
## in a car, in the air, already swinging or the clip is missing). Called by world/maps/MineGear.gd.
func play_mine_swing() -> float:
	if _mine_t > 0.0 or _rolling or swimming or _knocked or _dead or car_busy or not is_on_floor():
		return 0.0
	if _last_state == &"mine" and _anim_playback != null:
		_anim_playback.start(&"mine", true)   # a second swing right after the first: restart the clip
	var clip_len: float = _play_clip(["mine"])
	if clip_len <= 0.0:
		return 0.0
	var ts: float = clampf(clip_len / MINE_SWING_TIME, 0.5, 3.0)
	_set_time_scale(&"mine", ts)
	_mine_t = clip_len / ts
	return _mine_t


## Multiplayer: the remote player swung his pickaxe (LanNet._mine_swing): the same clip plays on his body here (a second swing restarts it).
func puppet_mine_swing() -> void:
	if not is_puppet or puppet_dead or puppet_fall_state != 0 or _anim_tree == null or _anim_playback == null:
		return
	if _last_state == &"mine":
		_anim_playback.start(&"mine", true)
	var clip_len: float = _play_clip(["mine"])
	if clip_len > 0.0:
		_set_time_scale(&"mine", clampf(clip_len / MINE_SWING_TIME, 0.5, 3.0))


func _stop_animation() -> void:
	if _anim_playback != null:
		_anim_playback.stop()
	_last_state = &""


## Legs slow down while the path bends or the body is not yet facing where it travels (a turn at speed): the
## animation follows the slowed body instead of staying at full speed.
func _turn_anim_factor() -> float:
	var by_rate: float = smoothstep(0.5, 3.0, absf(_move_yaw_rate))
	var mismatch: float = 0.0
	if _move_dir != Vector3.ZERO:
		var facing: Vector3 = -_character_basis().z
		mismatch = 1.0 - clampf(facing.dot(_move_dir), -1.0, 1.0)
	var by_facing: float = smoothstep(0.12, 1.2, mismatch)
	return 1.0 - 0.55 * maxf(by_rate, by_facing)


func _apply_gait_to_animation() -> void:
	# Straight from gait: no extra smoothing here, so the animation can neither lead nor lag the body.
	_anim_tree.set("parameters/locomotion/bs/blend_position", _anim_gait)
	_set_time_scale(&"locomotion", _gait_time_scale(_anim_gait) * _turn_anim_factor())
	if _has_idle_blend:
		_anim_tree.set("parameters/locomotion/mix/blend_amount", smoothstep(0.0, 0.95, _anim_gait))


func _update_animation(delta: float, _running: bool, _sprinting: bool) -> void:
	if _anim_player == null or _anim_playback == null:
		return
	_state_hold = maxf(0.0, _state_hold - delta)
	if _mine_t > 0.0:
		return   # the pickaxe swing owns the animation
	var on_floor_now := is_on_floor() or _ground_lock_frames > 0
	var horizontal_velocity := Vector3(velocity.x, 0.0, velocity.z)
	var horizontal_speed := horizontal_velocity.length()

	if _landing_timer > 0.0:
		_landing_timer = maxf(0.0, _landing_timer - delta)
		if _landing_timer > 0.0:
			_was_on_floor = on_floor_now
			return

	if not on_floor_now:
		if _jump_start_timer > 0.0:
			_jump_start_timer = maxf(0.0, _jump_start_timer - delta)
			if _jump_start_timer > 0.0:
				_was_on_floor = false
				return
		# the fall pose starts only after the body has dropped FALL_ANIM_MIN_DROP metres from the highest point
		if velocity.y < -0.15 and (_air_peak_y - global_position.y) >= FALL_ANIM_MIN_DROP:
			_play_clip(["fall_loop"])
		_was_on_floor = false
		return

	if not _was_on_floor and on_floor_now:
		_jump_start_timer = 0.0
		var impact_speed := absf(_pre_move_vertical_speed)
		# Landing strength 0..1 from the fall height AND the impact speed (whichever is stronger).
		_landing_intensity = maxf(smoothstep(LANDING_IGNORE_FALL, LANDING_HARD_FALL, _last_fall_height), smoothstep(4.0, LANDING_HARD_SPEED, impact_speed))
		if _last_fall_height < LANDING_IGNORE_FALL:
			_landing_intensity = minf(_landing_intensity, 0.05)
		if _last_fall_height > 0.12:
			_start_landing_bend(_landing_intensity)
		else:
			_landing_intensity = 0.0
		# Landing while running: keep the run going (the jump clip already ends on the touchdown step) instead of
		# freezing into the standing landing clip. Only a hard fall interrupts a run.
		var landing_on_the_move: bool = horizontal_speed > walk_speed * 0.6
		if _last_fall_height >= LANDING_IGNORE_FALL and impact_speed > 1.0 and (not landing_on_the_move or _landing_intensity > 0.65):
			var land_length := _play_clip(["land"])
			if land_length > 0.0:
				# Light landing: short and quick. Hard landing: deep and slow to recover.
				var hold: float = lerpf(0.30, 0.62, _landing_intensity)
				_set_time_scale(&"land", clampf(land_length / maxf(hold, 0.05), 1.0, 2.8))
				_landing_timer = maxf(LANDING_MIN_HOLD, hold)
				_was_on_floor = true
				return

	# new movement modules (MoveTransitions): a stop clip after a run owns the animation while it plays
	if _mv_hub != null and _mv_hub.animation_step(delta):
		_was_on_floor = true
		return

	if _is_crouched:
		if horizontal_speed > 0.12:
			var crouch_name: String = "sneak_walk"
			if _move_sys != null:   # the clip that matches the travel direction (forward / sideways / backwards)
				crouch_name = _move_sys.crouch_clip(_character_basis().inverse() * horizontal_velocity.normalized())
			_play_clip([crouch_name])
			_set_time_scale(StringName(crouch_name), horizontal_speed / maxf(_natural_speed(crouch_name, crouch_speed) if crouch_name != "sneak_walk" else _crouch_ref_speed, 0.01))
		else:
			_play_clip(["crouch_idle"])
		_was_on_floor = true
		return

	if _turn_lock_timer > 0.0 and _last_state in [&"turn_left", &"turn_180", &"run_turn_right"]:
		_was_on_floor = true
		return

	var injured_now: bool = _move_sys != null and _move_sys.is_injured()
	if horizontal_speed < 0.05 and _anim_gait < 0.05:
		if injured_now and _play_clip(["injured_idle"]) > 0.0:
			_was_on_floor = true
			return
		_play_clip(["walk", "slow_run", "fast_run"]) # "locomotion" state at gait 0 = pure idle
		_apply_gait_to_animation()
		_was_on_floor = true
		return

	# Direction of travel relative to where the character is actually facing.
	var input_local := _character_basis().inverse() * horizontal_velocity.normalized()
	var forward_amount := -input_local.z
	# Hysteresis so the state doesn't flicker between strafe and forward locomotion.
	# In first person the body faces the camera, so sideways/backwards movement needs the strafe clips.
	if not (use_strafe_clips or _first_person or aim_override_t > 0.0 or weapon_aim):
		_in_strafe = false
	elif weapon_aim:
		# Aiming with a weapon: the body faces the aim point, so everything except straight-ahead movement
		# (sideways, diagonal, backwards) must use the strafe clips, otherwise the legs run forward while the body slides.
		_in_strafe = forward_amount < (0.93 if _in_strafe else 0.85)
	elif _in_strafe:
		_in_strafe = forward_amount < 0.62
	else:
		_in_strafe = forward_amount < 0.40

	var blend_rate := 1.0 - exp(-6.0 * delta) # only the optional strafe blend still uses its own smoothing
	# Sprinting straight ahead while aiming a weapon: the dedicated "run_rifle_aim" clip (full body, rifle raised).
	var aim_sprint: bool = weapon_aim and _sprinting and not _in_strafe and horizontal_speed > run_speed * 0.9 and not _find_clip(["run_rifle_aim"]).is_empty()
	if aim_sprint:
		_play_clip(["run_rifle_aim"])
		_set_time_scale(&"run_rifle_aim", horizontal_speed / maxf(_natural_speed("run_rifle_aim", sprint_speed), 0.01))
	elif _in_strafe:
		if _last_state != &"strafe":
			_strafe_blend = Vector2(input_local.x, input_local.z) # start on the right clip at once (no blend from "forward")
		_play_clip(["strafe_left", "strafe_right", "walk_back"])
		_strafe_blend = _strafe_blend.lerp(Vector2(input_local.x, input_local.z), 1.0 - exp(-14.0 * delta) if weapon_aim else blend_rate)
		_anim_tree.set("parameters/strafe/bs/blend_position", _strafe_blend)
		_set_time_scale(&"strafe", horizontal_speed / maxf(_strafe_ref_speed, 0.01))
	elif injured_now and _play_clip(["injured_walk"]) > 0.0:
		_set_time_scale(&"injured_walk", horizontal_speed / maxf(_natural_speed("injured_walk", walk_speed), 0.01))
	else:
		_play_clip(["walk", "slow_run", "fast_run"])
		_apply_gait_to_animation()
	_was_on_floor = true
