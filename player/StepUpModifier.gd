extends SkeletonModifier3D
## Procedural "put a leg over the curb" animation. Player._try_step_up() calls start(rise) when the body is lifted onto a curb;
## for STEP_TIME seconds the lead leg is raised (thigh forward, knee bent, foot flat) and comes back down onto the kerb,
## with a small forward lean. Rotations are world-space about the character's right axis (same method as HeadLookModifier),
## so the FBX bone axes do not matter. Legs alternate on each step.
## Add as a child of the Skeleton3D; Player sets char_right every frame.

const STEP_TIME := 0.8
const PREFIXES: Array[String] = ["mixamorig_", "mixamorig:", "mixamorig", ""]
const BONES: Array[String] = ["LeftUpLeg", "LeftLeg", "LeftFoot", "RightUpLeg", "RightLeg", "RightFoot", "Spine", "Spine1"]

var char_right: Vector3 = Vector3.RIGHT

var _t: float = STEP_TIME
var _amp: float = 1.0
var _side: int = 1
var _ids: Array[int] = []
var _resolved: bool = false
var _last_frame: int = -1


## rise = height of the curb in metres. Ignored while the previous step animation is still playing.
func start(rise: float) -> void:
	if _t < STEP_TIME:
		return
	_t = 0.0
	_amp = clampf(rise / 0.35, 0.55, 1.0)
	_side = 1 - _side


func is_playing() -> bool:
	return _t < STEP_TIME


func _process_modification_with_delta(delta: float) -> void:
	_apply(delta)


func _process_modification() -> void:
	_apply(get_process_delta_time())


func _resolve(sk: Skeleton3D) -> void:
	_resolved = true
	_ids.clear()
	for bone_name in BONES:
		var id := -1
		for prefix in PREFIXES:
			id = sk.find_bone(prefix + bone_name)
			if id >= 0:
				break
		if id < 0:
			_ids.clear()
			return
		_ids.append(id)


func _apply(delta: float) -> void:
	var sk: Skeleton3D = get_skeleton()
	if sk == null or _t >= STEP_TIME:
		return
	var frame: int = Engine.get_process_frames()
	if frame == _last_frame:
		return
	_last_frame = frame
	_t += delta
	if not _resolved:
		_resolve(sk)
	if _ids.size() != BONES.size():
		return
	var u: float = clampf(_t / STEP_TIME, 0.0, 1.0)
	# quick lift, short hold over the kerb, then down
	var w: float = sin(PI * pow(u, 0.8))
	w = clampf(w, 0.0, 1.0) * _amp
	var hip: float = 1.15 * w      # thigh forward
	var knee: float = -1.55 * w    # shin folds back
	var foot: float = 0.45 * w     # toe stays roughly level
	var base: int = 0 if _side == 0 else 3
	var sk_basis: Basis = sk.global_basis.orthonormalized()
	var sk_inv: Basis = sk_basis.inverse()
	_rotate(sk, _ids[base], hip, sk_basis, sk_inv)
	_rotate(sk, _ids[base + 1], knee, sk_basis, sk_inv)
	_rotate(sk, _ids[base + 2], foot, sk_basis, sk_inv)
	# small forward lean while climbing
	_rotate(sk, _ids[6], 0.08 * w, sk_basis, sk_inv)
	_rotate(sk, _ids[7], 0.06 * w, sk_basis, sk_inv)


func _rotate(sk: Skeleton3D, id: int, angle: float, sk_basis: Basis, sk_inv: Basis) -> void:
	var parent: int = sk.get_bone_parent(id)
	if parent < 0:
		return
	var rot_skeleton: Basis = sk_inv * Basis(char_right, angle) * sk_basis
	var bone_basis: Basis = sk.get_bone_global_pose(id).basis.orthonormalized()
	var parent_basis: Basis = sk.get_bone_global_pose(parent).basis.orthonormalized()
	var local_basis: Basis = parent_basis.inverse() * (rot_skeleton * bone_basis)
	sk.set_bone_pose_rotation(id, local_basis.get_rotation_quaternion())
