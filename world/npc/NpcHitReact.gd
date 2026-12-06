extends SkeletonModifier3D
class_name NpcHitReact
## Procedural flinch of a citizen that was shot, applied after the animation (same world-space method as player/HeadLookModifier.gd,
## so the bone axes of the file do not matter). One reaction per hit zone:
##   head    : head and neck snap back, a short stagger
##   chest   : upper body thrown back, arms jerk out
##   abdomen : doubles over (hands to the belly), held for a while
##   arm     : the hit arm is pulled in and bent, the body turns away a little
##   leg     : the hit leg buckles (knee gives way, hips drop), held while limping
## Assumes the model faces +Z, Y up (as NpcCatalog documents). Call trigger(); everything else is automatic.

const PREFIXES: Array[String] = ["mixamorig_", "mixamorig:", "mixamorig", ""]
const BONES: Array[String] = ["Hips", "Spine", "Spine1", "Spine2", "Neck", "Head",
	"LeftArm", "LeftForeArm", "RightArm", "RightForeArm", "LeftUpLeg", "LeftLeg", "LeftFoot", "RightUpLeg", "RightLeg", "RightFoot"]

var _ids: Dictionary = {}
var _resolved: bool = false
var _zone: String = ""
var _side: float = 1.0        # +1 = hit on the character's left (+X), -1 = right
var _t: float = 99.0
var _tau: float = 0.35
var _hold: float = 0.0
var _last_ms: int = 0


func trigger(zone: String, side: float) -> void:
	_zone = zone
	_side = 1.0 if side >= 0.0 else -1.0
	_t = 0.0
	_last_ms = Time.get_ticks_msec()
	match zone:
		"head":
			_tau = 0.30
			_hold = 0.05
		"chest":
			_tau = 0.35
			_hold = 0.05
		"abdomen":
			_tau = 0.7
			_hold = 0.5
		"arm":
			_tau = 0.45
			_hold = 0.15
		_:
			_tau = 0.9
			_hold = 1.2
	active = true


## 0..1 strength of the flinch now.
func _amount() -> float:
	var ramp: float = clampf(_t / 0.06, 0.0, 1.0)
	var over: float = maxf(_t - _hold, 0.0)
	return ramp * exp(-over / _tau)


func _process_modification() -> void:
	var sk: Skeleton3D = get_skeleton()
	if sk == null or _zone == "":
		return
	var now: int = Time.get_ticks_msec()
	_t += float(now - _last_ms) * 0.001
	_last_ms = now
	var a: float = _amount()
	if a < 0.01 and _t > _hold + 0.2:
		_zone = ""
		active = false
		queue_free.call_deferred()
		return
	if not _resolved:
		_resolve(sk)
	var basis_sk: Basis = sk.global_basis.orthonormalized()
	var inv: Basis = basis_sk.inverse()
	var side_axis: Vector3 = basis_sk.x          # character lateral axis (world); + rotation about it = lean FORWARD for a +Z facing model
	var fwd_axis: Vector3 = basis_sk.z
	match _zone:
		"head":
			_rot(sk, inv, basis_sk, "Head", side_axis, deg_to_rad(-32.0) * a)
			_rot(sk, inv, basis_sk, "Neck", side_axis, deg_to_rad(-18.0) * a)
			_rot(sk, inv, basis_sk, "Spine2", side_axis, deg_to_rad(-10.0) * a)
			_rot(sk, inv, basis_sk, "Head", fwd_axis, deg_to_rad(12.0) * a * _side)
		"chest":
			_rot(sk, inv, basis_sk, "Spine2", side_axis, deg_to_rad(-22.0) * a)
			_rot(sk, inv, basis_sk, "Spine1", side_axis, deg_to_rad(-12.0) * a)
			_rot(sk, inv, basis_sk, "Spine", side_axis, deg_to_rad(-6.0) * a)
			_rot(sk, inv, basis_sk, "Head", side_axis, deg_to_rad(-10.0) * a)
			_rot(sk, inv, basis_sk, "LeftArm", fwd_axis, deg_to_rad(-22.0) * a)
			_rot(sk, inv, basis_sk, "RightArm", fwd_axis, deg_to_rad(22.0) * a)
		"abdomen":
			_rot(sk, inv, basis_sk, "Spine", side_axis, deg_to_rad(28.0) * a)
			_rot(sk, inv, basis_sk, "Spine1", side_axis, deg_to_rad(24.0) * a)
			_rot(sk, inv, basis_sk, "Spine2", side_axis, deg_to_rad(16.0) * a)
			_rot(sk, inv, basis_sk, "Head", side_axis, deg_to_rad(14.0) * a)
			_rot(sk, inv, basis_sk, "LeftArm", side_axis, deg_to_rad(40.0) * a)
			_rot(sk, inv, basis_sk, "RightArm", side_axis, deg_to_rad(40.0) * a)
			_rot(sk, inv, basis_sk, "LeftForeArm", side_axis, deg_to_rad(55.0) * a)
			_rot(sk, inv, basis_sk, "RightForeArm", side_axis, deg_to_rad(55.0) * a)
		"arm":
			var arm: String = "LeftArm" if _side > 0.0 else "RightArm"
			var fore: String = "LeftForeArm" if _side > 0.0 else "RightForeArm"
			_rot(sk, inv, basis_sk, arm, fwd_axis, deg_to_rad(38.0) * a * _side)
			_rot(sk, inv, basis_sk, arm, side_axis, deg_to_rad(-20.0) * a)
			_rot(sk, inv, basis_sk, fore, side_axis, deg_to_rad(60.0) * a)
			_rot(sk, inv, basis_sk, "Spine2", Vector3.UP, deg_to_rad(12.0) * a * _side)
			_rot(sk, inv, basis_sk, "Spine1", fwd_axis, deg_to_rad(-6.0) * a * _side)
		_:
			var s: String = "Left" if _side > 0.0 else "Right"
			var ang: float = deg_to_rad(38.0) * a
			_drop_hips(sk, inv, 0.16 * a)
			_rot(sk, inv, basis_sk, s + "UpLeg", side_axis, ang)
			_rot(sk, inv, basis_sk, s + "Leg", side_axis, -2.0 * ang)
			_rot(sk, inv, basis_sk, s + "Foot", side_axis, ang)
			_rot(sk, inv, basis_sk, "Spine", side_axis, deg_to_rad(14.0) * a)
			_rot(sk, inv, basis_sk, "Spine1", side_axis, deg_to_rad(10.0) * a)


func _resolve(sk: Skeleton3D) -> void:
	_resolved = true
	_ids.clear()
	for b in BONES:
		for pr in PREFIXES:
			var id: int = sk.find_bone(pr + b)
			if id >= 0:
				_ids[b] = id
				break


## Rotate bone `short` by `angle` about the WORLD axis `axis` (on top of the animated pose).
func _rot(sk: Skeleton3D, inv: Basis, basis_sk: Basis, short: String, axis: Vector3, angle: float) -> void:
	if not _ids.has(short) or absf(angle) < 0.0001:
		return
	var id: int = int(_ids[short])
	var parent: int = sk.get_bone_parent(id)
	if parent < 0:
		return
	var rot_sk: Basis = inv * Basis(axis.normalized(), angle) * basis_sk
	var bone_b: Basis = sk.get_bone_global_pose(id).basis.orthonormalized()
	var parent_b: Basis = sk.get_bone_global_pose(parent).basis.orthonormalized()
	var local_b: Basis = parent_b.inverse() * (rot_sk * bone_b)
	sk.set_bone_pose_rotation(id, local_b.get_rotation_quaternion())


func _drop_hips(sk: Skeleton3D, inv: Basis, metres: float) -> void:
	if not _ids.has("Hips"):
		return
	var hips: int = int(_ids["Hips"])
	var unit: float = maxf(sk.global_basis.get_scale().y, 0.000001)
	var drop: Vector3 = inv * (Vector3.DOWN * metres) / unit
	var par: int = sk.get_bone_parent(hips)
	if par >= 0:
		drop = sk.get_bone_global_pose(par).basis.orthonormalized().inverse() * drop
	sk.set_bone_pose_position(hips, sk.get_bone_pose_position(hips) + drop)
