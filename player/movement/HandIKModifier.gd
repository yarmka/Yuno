extends SkeletonModifier3D
## Hand IK for climb: keeps each hand ON the obstacle (hand-on-surface), whatever the animation does.
## MovementSystem sets, every physics frame: weight[side] (0..1) and target[side] (world position of the wrist).
## Same method as FootIKModifier: everything in world space, converted per bone, so the FBX bone axes do not matter.
## side 0 = left, 1 = right.

const PREFIXES: Array[String] = ["mixamorig_", "mixamorig:", "mixamorig", ""]
const BONES: Array[String] = ["LeftArm", "LeftForeArm", "LeftHand", "RightArm", "RightForeArm", "RightHand"]

var weight: Array[float] = [0.0, 0.0]
var target: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
## surface mode (per side): the hand keeps its animated place but is put ON the surface: height = surf_y, distance along surf_dir clamped
## to [surf_min, surf_max] measured from surf_origin (so a hand never lands beyond the far edge or inside the near wall).
var surf: Array[bool] = [false, false]
var surf_y: float = 0.0
var surf_dir: Vector3 = Vector3.FORWARD
var surf_origin: Vector3 = Vector3.ZERO
var surf_min: float = -10.0
var surf_max: float = 10.0
var char_right: Vector3 = Vector3.RIGHT   # elbow bend hint (elbows point down and outwards)
# outputs (for tests / debugging): world position of the wrists after the correction, and of the animation's own wrists
var wrist_out: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var wrist_anim: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var arm_length: float = 0.6

var _ids: Array[int] = []
var _resolved: bool = false
var _written: Array[Quaternion] = [Quaternion.IDENTITY, Quaternion.IDENTITY]
var _has_written: Array[bool] = [false, false]


func _process_modification() -> void:
	apply_now()


func _resolve(sk: Skeleton3D) -> void:
	_resolved = true
	_ids.clear()
	for bone_name in BONES:
		var id: int = -1
		for prefix in PREFIXES:
			id = sk.find_bone(prefix + bone_name)
			if id >= 0:
				break
		if id < 0:
			_ids.clear()
			return
		_ids.append(id)


func apply_now() -> void:
	var sk: Skeleton3D = get_skeleton()
	if sk == null or influence <= 0.0:
		return
	if not _resolved:
		_resolve(sk)
	if _ids.size() != BONES.size():
		return
	for s in 2:   # the pose already holds our correction (second pass in the same frame): do not apply it twice
		if _has_written[s] and sk.get_bone_pose_rotation(_ids[s * 3]).is_equal_approx(_written[s]):
			return
	var xf: Transform3D = sk.global_transform
	var sk_basis: Basis = sk.global_basis.orthonormalized()
	var sk_inv: Basis = sk_basis.inverse()
	for s in 2:
		var b: int = s * 3
		var shoulder: Vector3 = xf * sk.get_bone_global_pose(_ids[b]).origin
		var elbow: Vector3 = xf * sk.get_bone_global_pose(_ids[b + 1]).origin
		var wrist: Vector3 = xf * sk.get_bone_global_pose(_ids[b + 2]).origin
		wrist_anim[s] = wrist
		wrist_out[s] = wrist
		arm_length = shoulder.distance_to(elbow) + elbow.distance_to(wrist)
		_has_written[s] = false
		if weight[s] <= 0.001:
			continue
		var want_pos: Vector3 = target[s]
		if surf[s]:
			var rel: Vector3 = wrist - surf_origin
			var along: float = clampf(rel.dot(surf_dir), surf_min, surf_max)
			var side_v: Vector3 = rel - surf_dir * rel.dot(surf_dir)
			want_pos = surf_origin + surf_dir * along + side_v
			want_pos.y = surf_y
		target[s] = want_pos
		var goal: Vector3 = wrist.lerp(want_pos, clampf(weight[s], 0.0, 1.0))
		if goal.distance_to(wrist) < 0.0005:
			continue
		_solve_arm(sk, _ids[b], _ids[b + 1], _ids[b + 2], shoulder, elbow, wrist, goal, sk_basis, sk_inv, xf, s)
		_written[s] = sk.get_bone_pose_rotation(_ids[b])
		_has_written[s] = true
		wrist_out[s] = xf * sk.get_bone_global_pose(_ids[b + 2]).origin


func _solve_arm(sk: Skeleton3D, up_id: int, el_id: int, hand_id: int, shoulder: Vector3, elbow: Vector3, wrist: Vector3, goal: Vector3, \
		sk_basis: Basis, sk_inv: Basis, xf: Transform3D, side: int) -> void:
	var upper: float = shoulder.distance_to(elbow)
	var lower: float = elbow.distance_to(wrist)
	if upper < 0.001 or lower < 0.001:
		return
	var to_goal: Vector3 = goal - shoulder
	if to_goal.length() < 0.0001:
		return
	var d: float = clampf(to_goal.length(), absf(upper - lower) + 0.01, (upper + lower) * 0.999)
	var u: Vector3 = to_goal.normalized()
	var cur_axis: Vector3 = (wrist - shoulder).normalized()
	var pole: Vector3 = (elbow - shoulder) - cur_axis * (elbow - shoulder).dot(cur_axis)
	if pole.length() < 0.02 * (upper + lower):
		pole = Vector3.DOWN + char_right * (1.0 if side == 1 else -1.0)
	pole = pole - u * pole.dot(u)
	if pole.length() < 0.0001:
		return
	pole = pole.normalized()
	var a: float = (upper * upper - lower * lower + d * d) / (2.0 * d)
	var h: float = sqrt(maxf(upper * upper - a * a, 0.0))
	var new_elbow: Vector3 = shoulder + u * a + pole * h
	_rotate_world(sk, up_id, Quaternion((elbow - shoulder).normalized(), (new_elbow - shoulder).normalized()), sk_basis, sk_inv)
	var wrist1: Vector3 = xf * sk.get_bone_global_pose(hand_id).origin
	var elbow1: Vector3 = xf * sk.get_bone_global_pose(el_id).origin
	var to_wrist: Vector3 = wrist1 - elbow1
	var want: Vector3 = (shoulder + u * d) - elbow1
	if to_wrist.length() < 0.0001 or want.length() < 0.0001:
		return
	_rotate_world(sk, el_id, Quaternion(to_wrist.normalized(), want.normalized()), sk_basis, sk_inv)


func _rotate_world(sk: Skeleton3D, id: int, q: Quaternion, sk_basis: Basis, sk_inv: Basis) -> void:
	var parent: int = sk.get_bone_parent(id)
	if parent < 0:
		return
	var rot_skeleton: Basis = sk_inv * Basis(q) * sk_basis
	var bone_basis: Basis = sk.get_bone_global_pose(id).basis.orthonormalized()
	var parent_basis: Basis = sk.get_bone_global_pose(parent).basis.orthonormalized()
	sk.set_bone_pose_rotation(id, (parent_basis.inverse() * (rot_skeleton * bone_basis)).get_rotation_quaternion())
