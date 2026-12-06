extends SkeletonModifier3D
class_name CarPoseModifier
## Runs after the animation. For the car sequences it
##   * puts the PALM of a hand exactly on a world point (door handle, steering wheel) with a closed-fingers grip (two-bone arm IK,
##     the hand keeps the orientation the animation gave it),
##   * keeps the feet on the car floor while the hips are lowered into the low seat (two-bone leg IK),
##   * blends from the last pose of the sequence into the normal animation (blend_out) so nothing pops.
## Everything is driven by vehicles/Car.gd through the public variables below. Weight 0 = the modifier does nothing.

const PREFIXES: Array[String] = ["mixamorig_", "mixamorig:", "mixamorig", ""]
const FINGERS: Array[String] = ["Index", "Middle", "Ring", "Pinky"]
## closed-hand joint angles (radians) taken from the RPG pistol grip (same Y Bot hand)
const CURL := {
	"R": [[0.0668, 0.1991, 1.4421], [0.9306, 1.2061, 1.0174], [0.9749, 1.0834, 1.0685], [0.8745, 1.1524, 1.1191]],
	"L": [[-0.3344, -1.3327, -0.844], [-1.1685, -0.8222, -0.5013], [-1.1255, -0.809, -0.7028], [-1.3787, -0.5423, -0.5987]],
}
const PALM_OFFSET := 0.055   # wrist -> palm centre (metres, along the middle finger)

var arm_target := {"L": Vector3.INF, "R": Vector3.INF}   # world position the palm must reach
var arm_curl := {"L": 1.0, "R": 1.0}                     # how closed the fingers are at full arm weight (1 = fist on the wheel, less = a hand resting on a knee)
var arm_w := {"L": 0.0, "R": 0.0}                         # 0..1 how much the hand is on the target (also the finger closing)
var leg_offset := {"L": Vector3.ZERO, "R": Vector3.ZERO}  # world offset added to the animated foot
var leg_w := {"L": 0.0, "R": 0.0}
var blend_out := 0.0                                      # 1 -> 0: from the stored snapshot into the live pose
var _snap_rot: Array = []
var _snap_pos: Array = []
var _built := false
var _arm: Dictionary = {}
var _leg: Dictionary = {}


func _process(delta: float) -> void:
	if blend_out > 0.0:
		blend_out = maxf(0.0, blend_out - delta / 0.30)


func clear_targets() -> void:
	for s in ["L", "R"]:
		arm_w[s] = 0.0
		arm_curl[s] = 1.0
		leg_w[s] = 0.0
		arm_target[s] = Vector3.INF
		leg_offset[s] = Vector3.ZERO


func take_snapshot() -> void:
	var sk := get_skeleton()
	_snap_rot.clear()
	_snap_pos.clear()
	if sk == null:
		return
	for i in sk.get_bone_count():
		_snap_rot.append(sk.get_bone_pose_rotation(i))
		_snap_pos.append(sk.get_bone_pose_position(i))


func find_bone(sk: Skeleton3D, base: String) -> int:
	for p in PREFIXES:
		var i := sk.find_bone(p + base)
		if i >= 0:
			return i
	return -1


func bone_world(sk: Skeleton3D, base: String) -> Vector3:
	var i := find_bone(sk, base)
	return sk.global_transform * sk.get_bone_global_pose(i).origin if i >= 0 else Vector3.ZERO


func _build(sk: Skeleton3D) -> void:
	_built = true
	for s in ["L", "R"]:
		var n := "Left" if s == "L" else "Right"
		var a := {"arm": find_bone(sk, n + "Arm"), "fore": find_bone(sk, n + "ForeArm"), "hand": find_bone(sk, n + "Hand")}
		for f in FINGERS:
			a[f] = [find_bone(sk, n + "Hand" + f + "1"), find_bone(sk, n + "Hand" + f + "2"), find_bone(sk, n + "Hand" + f + "3"), find_bone(sk, n + "Hand" + f + "4")]
		_arm[s] = a
		_leg[s] = [find_bone(sk, n + "UpLeg"), find_bone(sk, n + "Leg"), find_bone(sk, n + "Foot")]


func _wp(sk: Skeleton3D, id: int) -> Vector3:
	return sk.global_transform * sk.get_bone_global_pose(id).origin


func _wb(sk: Skeleton3D, id: int) -> Basis:
	return (sk.global_transform.basis * sk.get_bone_global_pose(id).basis).orthonormalized()


func _set_wb(sk: Skeleton3D, id: int, wb: Basis) -> void:
	var par := sk.get_bone_parent(id)
	var pb := sk.global_transform.basis
	if par >= 0:
		pb = pb * sk.get_bone_global_pose(par).basis
	sk.set_bone_pose_rotation(id, (pb.orthonormalized().inverse() * wb.orthonormalized()).get_rotation_quaternion())


func _rotate_to(sk: Skeleton3D, id: int, from_dir: Vector3, to_dir: Vector3) -> void:
	if from_dir.length() < 0.0001 or to_dir.length() < 0.0001:
		return
	_set_wb(sk, id, Basis(Quaternion(from_dir.normalized(), to_dir.normalized())) * _wb(sk, id))


func _hand_frame(sk: Skeleton3D, d: Dictionary) -> Basis:
	var h := _wp(sk, d["hand"])
	var y := (_wp(sk, d["Middle"][0]) - h).normalized()
	var a := _wp(sk, d["Index"][0]) - _wp(sk, d["Pinky"][0])
	var x := (a - y * a.dot(y)).normalized()
	return Basis(x, y, x.cross(y))


## Two-bone IK: root -> mid -> end reaches target; the bend goes towards pole (world point).
func _two_bone(sk: Skeleton3D, root: int, mid: int, end: int, target: Vector3, pole: Vector3) -> void:
	var r := _wp(sk, root)
	var m := _wp(sk, mid)
	var e := _wp(sk, end)
	var l1 := (m - r).length()
	var l2 := (e - m).length()
	var to_t := target - r
	var d := clampf(to_t.length(), absf(l1 - l2) + 0.01, l1 + l2 - 0.005)
	var u := to_t.normalized()
	var pd := (pole - r) - u * (pole - r).dot(u)
	if pd.length() < 0.001:
		pd = Vector3.DOWN
	pd = pd.normalized()
	var ca := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var knee := r + u * (l1 * ca) + pd * (l1 * sqrt(maxf(0.0, 1.0 - ca * ca)))
	_rotate_to(sk, root, m - r, knee - r)
	m = _wp(sk, mid)
	e = _wp(sk, end)
	_rotate_to(sk, mid, e - m, (r + u * d) - m)


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	if not _built:
		_build(sk)
	for s in ["L", "R"]:
		if float(leg_w[s]) > 0.001:
			_do_leg(sk, s)
	for s in ["L", "R"]:
		if float(arm_w[s]) > 0.001 and (arm_target[s] as Vector3).is_finite():
			_do_arm(sk, s)
	if blend_out > 0.001 and _snap_rot.size() == sk.get_bone_count():
		var k := smoothstep(0.0, 1.0, blend_out)
		for i in sk.get_bone_count():
			sk.set_bone_pose_rotation(i, sk.get_bone_pose_rotation(i).slerp(_snap_rot[i], k))
			sk.set_bone_pose_position(i, sk.get_bone_pose_position(i).lerp(_snap_pos[i], k))


func _do_leg(sk: Skeleton3D, s: String) -> void:
	var ids: Array = _leg[s]
	if ids[0] < 0 or ids[1] < 0 or ids[2] < 0:
		return
	var w := float(leg_w[s])
	var orig: Array = []
	for i in ids:
		orig.append(sk.get_bone_pose_rotation(i))
	var foot_b := _wb(sk, ids[2])
	var target := _wp(sk, ids[2]) + (leg_offset[s] as Vector3)
	_two_bone(sk, ids[0], ids[1], ids[2], target, _wp(sk, ids[1]) + Vector3(0, 0.0, 0.0))
	_set_wb(sk, ids[2], foot_b)   # the foot keeps the orientation of the animation
	for k in 3:
		sk.set_bone_pose_rotation(ids[k], (orig[k] as Quaternion).slerp(sk.get_bone_pose_rotation(ids[k]), w))


func _do_arm(sk: Skeleton3D, s: String) -> void:
	var y: Dictionary = _arm[s]
	if y["arm"] < 0 or y["fore"] < 0 or y["hand"] < 0:
		return
	for f in FINGERS:
		for i in y[f]:
			if i < 0:
				return
	var w := float(arm_w[s])
	var wc := w * float(arm_curl[s])
	var ids: Array = [y["arm"], y["fore"], y["hand"]]
	var orig: Array = []
	for i in ids:
		orig.append(sk.get_bone_pose_rotation(i))
	var fy0 := _hand_frame(sk, y)
	var elbow := _wp(sk, y["fore"])
	var wrist_target: Vector3 = (arm_target[s] as Vector3) - fy0.y * PALM_OFFSET
	_two_bone(sk, y["arm"], y["fore"], y["hand"], wrist_target, elbow)
	var fy := _hand_frame(sk, y)
	_set_wb(sk, y["hand"], fy0 * fy.inverse() * _wb(sk, y["hand"]))   # same palm orientation as the animation
	for k in 3:
		sk.set_bone_pose_rotation(ids[k], (orig[k] as Quaternion).slerp(sk.get_bone_pose_rotation(ids[k]), w))
	# closing fingers: the table angles scaled by w
	var axis := _hand_frame(sk, y).x
	var tbl: Array = CURL[s]
	for fi in FINGERS.size():
		var yi: Array = y[FINGERS[fi]]
		for j in 3:
			var pdir: Vector3 = (_wp(sk, yi[0]) - _wp(sk, y["hand"])).normalized() if j == 0 else (_wp(sk, yi[j]) - _wp(sk, yi[j - 1])).normalized()
			var cur := (_wp(sk, yi[j + 1]) - _wp(sk, yi[j])).normalized()
			var delta := pdir.signed_angle_to(cur, axis)
			_set_wb(sk, yi[j], Basis(axis, (float(tbl[fi][j]) - delta) * wc) * _wb(sk, yi[j]))
