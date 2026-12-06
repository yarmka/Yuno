extends SkeletonModifier3D
class_name GetUpBlend
## Smooth hand-over ragdoll -> get-up clip: capture() remembers the pose the body has (world space) while the ragdoll still runs,
## arm() starts a short blend from that pose into whatever the animation gives, so there is no jump when the physics stops.

var _world: Array[Transform3D] = []
var _rot: Array[Quaternion] = []
var _hips_pos: Vector3 = Vector3.ZERO
var _hips: int = -1
var _t0: int = 0
var _dur: float = 0.0
var _armed: bool = false
## The get-up clip is sampled HERE, straight onto the bones every frame (like PoseOverlay), so the get-up shows even if the AnimationPlayer /
## AnimationTree does not drive the skeleton while the ragdoll hands over. The ragdoll -> clip blend runs on top of it.
var _clip: Animation = null
var _clip_t0: int = 0
var _clip_speed: float = 1.0
var _tracks: Array = []   # [bone id, track, is_rot]
var _exit_valid: Array[bool] = []   # exit blend: which bones have a stored end pose


## `rag` = the running ragdoll. The pose is read from its PHYSICAL BODIES (the skeleton pose is not reliable while the physics drives it:
## reading it gave the upright animation pose and the hand-over popped from standing to lying). Bones without a physical body
## (spine, neck, shoulders, fingers, toes) follow their parent with their own local pose.
func capture(sk: Skeleton3D, rag: RagdollController = null) -> void:
	_world.clear()
	for pr in ["mixamorig_", "mixamorig:", "mixamorig", ""]:
		_hips = sk.find_bone(pr + "Hips")
		if _hips >= 0:
			break
	var n: int = sk.get_bone_count()
	var gb: Basis = sk.global_transform.basis
	var from_rag: Array[bool] = []
	var tf: Array[Transform3D] = []
	tf.resize(n)
	from_rag.resize(n)
	from_rag.fill(false)
	if rag != null and rag.active:
		for b in n:
			var nm: String = sk.get_bone_name(b)
			for pr in ["mixamorig_", "mixamorig:", "mixamorig", ""]:
				if pr != "" and nm.begins_with(pr):
					nm = nm.substr(pr.length())
					break
			var t: Variant = rag.bone_transform(nm)
			if t is Transform3D:
				tf[b] = t as Transform3D
				from_rag[b] = true
	var done: Array[bool] = []
	done.resize(n)
	done.fill(false)
	var skel_g: Array[Transform3D] = []
	skel_g.resize(n)
	for pass_i in n:   # parents first (bone order is not guaranteed): repeat until every bone is placed
		var any: bool = false
		for b in n:
			if done[b]:
				continue
			var par: int = sk.get_bone_parent(b)
			if from_rag[b]:
				skel_g[b] = tf[b]
			elif par < 0:
				skel_g[b] = sk.get_bone_global_pose(b)
			elif done[par]:
				skel_g[b] = skel_g[par] * sk.get_bone_pose(b)
			else:
				continue
			done[b] = true
			any = true
		if not any:
			break
	for b in n:
		_world.append(sk.global_transform * (skel_g[b] if done[b] else sk.get_bone_global_pose(b)))


## Call after the body was turned / moved into place and the ragdoll stopped.
func arm(sk: Skeleton3D, dur: float, clip: Animation = null, speed: float = 1.0) -> void:
	_exit_valid.clear()
	_set_clip(sk, clip, speed)
	# this modifier must run BEFORE PoseCache (which stores the final pose the SWAT body copies): PoseCache goes last
	for c in sk.get_children():
		if c is PoseCache:
			sk.move_child(c, sk.get_child_count() - 1)
	if _world.size() != sk.get_bone_count():
		active = _clip != null
		return
	var inv: Transform3D = sk.global_transform.affine_inverse()
	var g: Array[Transform3D] = []
	_rot.clear()
	for b in sk.get_bone_count():
		g.append(inv * _world[b])
		var par: int = sk.get_bone_parent(b)
		var l: Transform3D = g[b] if par < 0 else g[par].affine_inverse() * g[b]
		_rot.append(l.basis.orthonormalized().get_rotation_quaternion())
		if b == _hips:
			_hips_pos = l.origin
	_dur = maxf(dur, 0.05)
	_t0 = Time.get_ticks_msec()
	_armed = true
	active = true


func _set_clip(sk: Skeleton3D, clip: Animation, speed: float) -> void:
	_clip = clip
	_tracks.clear()
	if clip == null:
		return
	_clip_t0 = Time.get_ticks_msec()
	_clip_speed = maxf(speed, 0.05)
	for i in clip.get_track_count():
		var ty: int = clip.track_get_type(i)
		if ty != Animation.TYPE_ROTATION_3D and ty != Animation.TYPE_POSITION_3D:
			continue
		var path: String = String(clip.track_get_path(i))
		var bone: String = path.get_slice(":", path.get_slice_count(":") - 1)
		if ty == Animation.TYPE_POSITION_3D and not bone.to_lower().ends_with("hips"):
			continue
		var id: int = sk.find_bone(bone)
		if id >= 0:
			_tracks.append([id, i, ty == Animation.TYPE_ROTATION_3D])


## Full stop: ends the blend AND the clip sampling.
func disarm() -> void:
	_armed = false
	_clip = null
	_tracks.clear()
	active = false


func _end_blend() -> void:
	_armed = false
	active = _clip != null


func _process_modification() -> void:
	var sk: Skeleton3D = get_skeleton()
	if sk == null:
		return
	if _clip != null:
		var tt: float = clampf(float(Time.get_ticks_msec() - _clip_t0) / 1000.0 * _clip_speed, 0.0, _clip.length)
		for e in _tracks:
			if e[2]:
				sk.set_bone_pose_rotation(int(e[0]), _clip.rotation_track_interpolate(int(e[1]), tt))
			else:
				sk.set_bone_pose_position(int(e[0]), _clip.position_track_interpolate(int(e[1]), tt))
	if not _armed:
		return
	if _rot.size() != sk.get_bone_count():
		return
	var k: float = float(Time.get_ticks_msec() - _t0) / 1000.0 / _dur
	if k >= 1.0:
		_end_blend()
		return
	var w: float = 1.0 - smoothstep(0.0, 1.0, k)   # 1 = still the ragdoll pose
	for b in sk.get_bone_count():
		if not _exit_valid.is_empty() and (b >= _exit_valid.size() or not _exit_valid[b]):
			continue
		sk.set_bone_pose_rotation(b, sk.get_bone_pose_rotation(b).slerp(_rot[b], w))
	if _hips >= 0:
		sk.set_bone_pose_position(_hips, sk.get_bone_pose_position(_hips).lerp(_hips_pos, w))


## The get-up clip is over: stop sampling it, but fade its LAST pose out over `dur` seconds while the AnimationTree takes over,
## so the hand-over to the locomotion idle is not a sudden pop.
func exit_blend(dur: float) -> void:
	var sk: Skeleton3D = get_skeleton()
	if sk == null or _clip == null:
		disarm()
		return
	var n: int = sk.get_bone_count()
	_rot.clear()
	_exit_valid.clear()
	for b in n:
		_rot.append(Quaternion.IDENTITY)
		_exit_valid.append(false)
	var end_t: float = _clip.length
	for e in _tracks:
		var id: int = int(e[0])
		if e[2]:
			_rot[id] = _clip.rotation_track_interpolate(int(e[1]), end_t)
			_exit_valid[id] = true
		elif id == _hips:
			_hips_pos = _clip.position_track_interpolate(int(e[1]), end_t)
	_clip = null
	_tracks.clear()
	_dur = maxf(dur, 0.05)
	_t0 = Time.get_ticks_msec()
	_armed = true
	active = true
