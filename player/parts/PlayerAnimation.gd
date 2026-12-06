extends "res://player/parts/PlayerPhysics.gd"


## World direction the visible body faces (model yaw offset removed).
func _body_forward() -> Vector3:
	var yb: float = visual_root.rotation.y - deg_to_rad(model_yaw_degrees)
	return Vector3(-sin(yb), 0.0, -cos(yb))


func _refresh_touch_reference() -> void:
	if _touch_controls == null or not is_instance_valid(_touch_controls):
		var controls: Array[Node] = get_tree().get_nodes_in_group("touch_controls")
		_touch_controls = controls[0] as TouchControls if not controls.is_empty() else null


func _setup_animation_player() -> void:
	var character_root: Node = visual_root.get_node_or_null("Ch15Character")
	if character_root == null:
		push_error("Ch15Character node was not found under VisualRoot.")
		return
	# Stop any clip embedded in the character FBX; our own library replaces it.
	_disable_embedded_animation_players(character_root)
	_target_skeleton = _find_skeleton(character_root)
	if _target_skeleton == null:
		push_error("No Skeleton3D was found inside Ch15Character.")
		return
	CharacterSkin.apply(_target_skeleton, skin_id)
	_head_look = HeadLookModifier.new()
	_head_look.name = "HeadLook"
	_target_skeleton.add_child(_head_look)
	_step_up_fx = StepUpModifier.new()
	_step_up_fx.name = "StepUpFx"
	_target_skeleton.add_child(_step_up_fx)
	var player := AnimationPlayer.new()
	player.name = "MixamoAnimations"
	character_root.add_child(player)
	player.root_node = NodePath("..") # the character root
	var library: AnimationLibrary = AnimationCatalog.build_library(character_root.get_path_to(_target_skeleton))
	player.add_animation_library(&"", library)
	_anim_player = player
	print("Mixamo animation library ready: ", library.get_animation_list().size(), " clips.")
	_setup_footsteps()


## Footsteps: follow the real foot bones of the animation and play the sound of the surface under each foot
## (see player/FootstepController.gd). Used by the local player and by remote players alike.
func _setup_footsteps() -> void:
	if _target_skeleton == null or get_node_or_null("Footsteps") != null:
		return
	var steps := FootstepController.new()
	steps.name = "Footsteps"
	add_child(steps)
	steps.setup(self, _target_skeleton)


func _disable_embedded_animation_players(root: Node) -> void:
	for child in root.get_children():
		if child is AnimationPlayer:
			var embedded := child as AnimationPlayer
			embedded.stop()
			embedded.set("active", false)
		_disable_embedded_animation_players(child)


func _find_skeleton(root: Node) -> Skeleton3D:
	if root is Skeleton3D:
		return root as Skeleton3D
	for child in root.get_children():
		var result: Skeleton3D = _find_skeleton(child)
		if result != null:
			return result
	return null


func _find_animation_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for child in root.get_children():
		var result: AnimationPlayer = _find_animation_player(child)
		if result != null:
			return result
	return null


func _cache_animation_names() -> void:
	if _anim_player == null:
		return
	for clip_value in _anim_player.get_animation_list():
		var clip_name: String = String(clip_value)
		var short_name: String = clip_name.get_slice("/", clip_name.get_slice_count("/") - 1)
		if short_name.to_upper() == "RESET":
			continue
		_animation_names["path:" + _normalize_clip_name(clip_name)] = clip_name
		var short_key: String = "clip:" + _normalize_clip_name(short_name)
		if _ambiguous_clip_aliases.has(short_key):
			continue
		if not _animation_names.has(short_key):
			_animation_names[short_key] = clip_name
		elif String(_animation_names[short_key]) != clip_name:
			_animation_names.erase(short_key)
			_ambiguous_clip_aliases[short_key] = true


func _normalize_clip_name(value: String) -> String:
	return value.to_lower().replace(" ", "").replace("_", "").replace("-", "").replace("/", "").replace(":", "")


func _gait_to_speed(g: float) -> float:
	# Piecewise-linear: 0 -> 0, 1 -> walk_speed, 2 -> run_speed, 3 -> sprint_speed.
	if g <= 0.0:
		return 0.0
	if g <= 1.0:
		return g * walk_speed
	if g <= 2.0:
		return lerpf(walk_speed, run_speed, g - 1.0)
	return lerpf(run_speed, sprint_speed, minf(g - 2.0, 1.0))


func _speed_to_gait(speed: float) -> float:
	if speed <= 0.0:
		return 0.0
	if speed <= walk_speed:
		return speed / maxf(walk_speed, 0.001)
	if speed <= run_speed:
		return 1.0 + (speed - walk_speed) / maxf(run_speed - walk_speed, 0.001)
	return 2.0 + minf((speed - run_speed) / maxf(sprint_speed - run_speed, 0.001), 1.0)


func _gait_time_scale(g: float) -> float:
	# Playback speed that keeps the feet planted: ground speed / the clips' real foot speed, times the
	# cycle-length factor of the shared synced cycle. Interpolated per quantity (not ratio of ratios) so
	# the blend between two clips stays correct at every gait value.
	var nat: float
	var factor: float
	var speed: float = _gait_to_speed(g)
	if g <= 1.0:
		nat = _gait_natural[0]
		factor = _gait_cycle_factor[0]
		return clampf(maxf(speed, walk_speed * 0.25) / maxf(nat, 0.05) * factor, 0.15, 3.0)
	if g <= 2.0:
		nat = lerpf(_gait_natural[0], _gait_natural[1], g - 1.0)
		factor = lerpf(_gait_cycle_factor[0], _gait_cycle_factor[1], g - 1.0)
	else:
		var t: float = minf(g - 2.0, 1.0)
		nat = lerpf(_gait_natural[1], _gait_natural[2], t)
		factor = lerpf(_gait_cycle_factor[1], _gait_cycle_factor[2], t)
	return clampf(speed / maxf(nat, 0.05) * factor, 0.3, 3.0)


func _compute_gait_time_scales(walk_nat: float, slow_nat: float, fast_nat: float) -> void:
	# natural speeds are the clips' REAL foot speeds (AnimationCatalog.MEASURED_FOOT_SPEEDS for in-place clips).
	# factor = shared cycle length / the clip's own cycle length when AnimationCatalog resampled the clips onto one cycle.
	_gait_natural = [walk_nat, slow_nat, fast_nat]
	var clips: Array[String] = ["walk", "slow_run", "fast_run"]
	for i in range(3):
		var factor: float = 1.0
		if AnimationCatalog.sync_ready:
			var own_length: float = float(AnimationCatalog.cycle_lengths.get(clips[i], AnimationCatalog.sync_length))
			factor = AnimationCatalog.sync_length / maxf(own_length, 0.05)
		_gait_cycle_factor[i] = factor
	var speeds: Array[float] = [walk_speed, run_speed, sprint_speed]
	for i in range(3):
		_gait_time_scales[i] = clampf(speeds[i] / maxf(_gait_natural[i], 0.05) * _gait_cycle_factor[i], 0.3, 3.0)
