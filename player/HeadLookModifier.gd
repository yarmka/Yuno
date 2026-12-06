extends SkeletonModifier3D
class_name HeadLookModifier
## Procedural upper-body layer applied after the animation each frame:
##  - head / neck / spine look (keeps the head aimed where the camera looks)
##  - spine lean (tilts forward when accelerating / running, rolls into side acceleration)
## Rotations are computed in world space and converted per bone, so it does not depend on the
## FBX bone-axis orientation. Player.gd feeds the values below every physics frame.

var yaw: float = 0.0            # radians, + = head turns left (relative to the character's facing)
var look_pitch: float = 0.0     # radians, + = look up
var lean_forward: float = 0.0   # radians, + = lean forward
var lean_roll: float = 0.0      # radians, + = lean to the character's right
var char_right: Vector3 = Vector3.RIGHT
var char_forward: Vector3 = Vector3.FORWARD
## Uniform scale of the Head bone (0.65 = head at 65% size). Set by Player.gd.
var head_scale: float = 1.0
## Knee-bend amount in radians of thigh flexion (0 = standing). The hips drop so the feet stay planted.
var squat: float = 0.0

# [bone, yaw weight, look-pitch weight, lean weight] — each column sums to 1.0
const CHAIN: Array = [
	["Spine", 0.10, 0.05, 0.30],
	["Spine1", 0.15, 0.10, 0.30],
	["Spine2", 0.20, 0.15, 0.40],
	["Neck", 0.25, 0.30, 0.0],
	["Head", 0.30, 0.40, 0.0],
]
const PREFIXES: Array[String] = ["mixamorig_", "mixamorig:", "mixamorig", ""]

var _bone_ids: Array[int] = []
var _bone_weights: Array = []
var _head_id: int = -1
var _squat_ids: Array[int] = [] # Hips, L/R UpLeg, Leg, Foot (7 ids) or empty when a bone is missing
const SQUAT_BONES: Array[String] = ["Hips", "LeftUpLeg", "LeftLeg", "LeftFoot", "RightUpLeg", "RightLeg", "RightFoot"]
var _resolved: bool = false
var _last_frame: int = -1


func _process_modification_with_delta(_delta: float) -> void:
	_apply()


func _process_modification() -> void:
	_apply()


func _resolve(skeleton: Skeleton3D) -> void:
	_resolved = true
	_bone_ids.clear()
	_bone_weights.clear()
	_head_id = -1
	_squat_ids.clear()
	for bone_name in SQUAT_BONES:
		var bone_id: int = -1
		for prefix in PREFIXES:
			bone_id = skeleton.find_bone(prefix + bone_name)
			if bone_id >= 0:
				break
		if bone_id < 0:
			_squat_ids.clear()
			break
		_squat_ids.append(bone_id)
	for prefix in PREFIXES:
		_head_id = skeleton.find_bone(prefix + "Head")
		if _head_id >= 0:
			break
	for entry in CHAIN:
		var id: int = -1
		for prefix in PREFIXES:
			id = skeleton.find_bone(prefix + String(entry[0]))
			if id >= 0:
				break
		if id >= 0:
			_bone_ids.append(id)
			_bone_weights.append([float(entry[1]), float(entry[2]), float(entry[3])])
	if _bone_ids.is_empty():
		push_warning("HeadLookModifier: no spine/neck/head bones were found; upper-body layer is idle.")


func _apply() -> void:
	var skeleton: Skeleton3D = get_skeleton()
	if skeleton == null or influence <= 0.0:
		return
	# Some engine versions may call both virtuals; only apply once per frame.
	var frame: int = Engine.get_process_frames()
	if frame == _last_frame:
		return
	_last_frame = frame
	if not _resolved:
		_resolve(skeleton)
	_apply_head_scale(skeleton)
	var sk_basis: Basis = skeleton.global_basis.orthonormalized()
	var sk_inv: Basis = sk_basis.inverse()
	_apply_squat(skeleton, sk_basis, sk_inv)
	if _bone_ids.is_empty():
		return

	var amount: float = influence
	for i in _bone_ids.size():
		var id: int = _bone_ids[i]
		var parent: int = skeleton.get_bone_parent(id)
		if parent < 0:
			continue
		var w: Array = _bone_weights[i]
		var rot_world: Basis = Basis(Vector3.UP, yaw * float(w[0]) * amount) \
			* Basis(char_right, (look_pitch * float(w[1]) - lean_forward * float(w[2])) * amount) \
			* Basis(char_forward, lean_roll * float(w[2]) * amount)
		var rot_skeleton: Basis = sk_inv * rot_world * sk_basis
		var bone_basis: Basis = skeleton.get_bone_global_pose(id).basis.orthonormalized()
		var parent_basis: Basis = skeleton.get_bone_global_pose(parent).basis.orthonormalized()
		var local_basis: Basis = parent_basis.inverse() * (rot_skeleton * bone_basis)
		skeleton.set_bone_pose_rotation(id, local_basis.get_rotation_quaternion())


func _apply_head_scale(skeleton: Skeleton3D) -> void:
	# Runs after the AnimationPlayer, so a scale track in a clip cannot undo it. The Head bone's pivot
	# sits at the base of the skull, so the head shrinks toward the neck instead of floating away.
	# Only Head (and its HeadTop_End leaf) is scaled; Neck and Spine keep their proportions.
	if _head_id < 0:
		return
	skeleton.set_bone_pose_scale(_head_id, Vector3.ONE * head_scale)


func _apply_squat(skeleton: Skeleton3D, sk_basis: Basis, sk_inv: Basis) -> void:
	# Knee bend for landings. Thigh flexes by a, shin by -2a, foot by +a (stays flat), and the hips drop by
	# legLength * (1 - cos a), so the feet stay on the ground. All rotations are world-space about the
	# character's right axis, like the spine layer, so FBX bone axes do not matter.
	if squat <= 0.0005 or _squat_ids.size() != SQUAT_BONES.size():
		return
	var unit: float = maxf(skeleton.global_basis.get_scale().y, 0.000001) # world metres per skeleton unit
	var hip_pos: Vector3 = skeleton.get_bone_global_pose(_squat_ids[1]).origin
	var knee_pos: Vector3 = skeleton.get_bone_global_pose(_squat_ids[2]).origin
	var ankle_pos: Vector3 = skeleton.get_bone_global_pose(_squat_ids[3]).origin
	var leg_length: float = (hip_pos.distance_to(knee_pos) + knee_pos.distance_to(ankle_pos)) * unit
	var drop_world: float = leg_length * (1.0 - cos(squat)) * influence

	var hips: int = _squat_ids[0]
	var drop_skeleton: Vector3 = sk_inv * (Vector3.DOWN * drop_world) / unit
	var hips_parent: int = skeleton.get_bone_parent(hips)
	if hips_parent >= 0:
		drop_skeleton = skeleton.get_bone_global_pose(hips_parent).basis.orthonormalized().inverse() * drop_skeleton
	skeleton.set_bone_pose_position(hips, skeleton.get_bone_pose_position(hips) + drop_skeleton)

	var angle: float = squat * influence
	var angles: Array[float] = [angle, -2.0 * angle, angle]
	for side in range(2):
		for j in range(3):
			var id: int = _squat_ids[1 + side * 3 + j]
			var parent: int = skeleton.get_bone_parent(id)
			if parent < 0:
				continue
			var rot_skeleton: Basis = sk_inv * Basis(char_right, angles[j]) * sk_basis
			var bone_basis: Basis = skeleton.get_bone_global_pose(id).basis.orthonormalized()
			var parent_basis: Basis = skeleton.get_bone_global_pose(parent).basis.orthonormalized()
			var local_basis: Basis = parent_basis.inverse() * (rot_skeleton * bone_basis)
			skeleton.set_bone_pose_rotation(id, local_basis.get_rotation_quaternion())
