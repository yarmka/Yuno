extends SkeletonModifier3D
## The spring layer of the body reaction (see MovementTuning.gd, section 4). Runs after the animation, before FootIK and PoseCache.
## Each reacting bone has a rotation vector theta (world space) and an angular velocity omega:
##     alpha = -k * s * theta - 2 * zeta * sqrt(k * s) * omega          (s = how stiff the springs are: loose right after a hit)
## A hit adds an angular kick  omega += weight * strength * IMPULSE * (lever x push_direction)  to the bones of the struck zone.
## The result is applied as a world-space rotation per bone (same method as HeadLookModifier: FBX bone axes do not matter).

const T = preload("res://player/movement/MovementTuning.gd")
const PREFIXES: Array[String] = ["mixamorig_", "mixamorig:", "mixamorig", ""]

## bone -> [spring stiffness k (1/s^2), max angle (rad), child bone that gives the lever direction ("" = from its parent)]
const BONES: Dictionary = {
	"Hips": [80.0, 0.20, "Spine"],
	"Spine": [70.0, 0.35, "Spine1"],
	"Spine1": [62.0, 0.40, "Spine2"],
	"Spine2": [55.0, 0.45, "Neck"],
	"Neck": [48.0, 0.45, "Head"],
	"Head": [42.0, 0.55, ""],
	"LeftArm": [30.0, 0.90, "LeftForeArm"],
	"RightArm": [30.0, 0.90, "RightForeArm"],
	"LeftUpLeg": [70.0, 0.45, "LeftLeg"],
	"RightUpLeg": [70.0, 0.45, "RightLeg"],
}
## parents first: a bone is rotated on top of its already rotated parent
const ORDER: Array[String] = ["Hips", "Spine", "Spine1", "Spine2", "Neck", "Head", "LeftArm", "RightArm", "LeftUpLeg", "RightUpLeg"]
const ZONES: Dictionary = {
	"head": [["Head", 1.0], ["Neck", 0.7], ["Spine2", 0.35], ["Spine1", 0.15]],
	"chest": [["Spine2", 1.0], ["Spine1", 0.7], ["Spine", 0.4], ["Neck", 0.35], ["Head", 0.35], ["LeftArm", -0.35], ["RightArm", -0.35]],
	"abdomen": [["Spine", 1.0], ["Spine1", 0.6], ["Hips", 0.4], ["Spine2", -0.35], ["Head", -0.2], ["LeftArm", -0.25], ["RightArm", -0.25]],
	"arm": [["@Arm", 1.0], ["Spine2", 0.35], ["Spine1", 0.2]],     # "@" = the arm / leg on the side the bullet came from
	"leg": [["@UpLeg", 1.0], ["Hips", 0.35], ["Spine", 0.2]],
	"stumble": [["Spine", 0.8], ["Spine1", 0.8], ["Spine2", 0.8], ["Head", 0.5], ["Hips", 0.4], ["LeftArm", -1.2], ["RightArm", -1.2]],
}

## inputs
var char_right: Vector3 = Vector3.RIGHT          # the character's right side in world space (set by BodyReaction.gd)

var _ids: Dictionary = {}        # short name -> bone id
var _child_ids: Dictionary = {}  # short name -> bone id of the lever child (-1 = use the parent)
var _resolved: bool = false
var _theta: Dictionary = {}      # short name -> Vector3
var _omega: Dictionary = {}
var _pending: Array = []         # [zone, dir, strength, char_right]
var _since_hit: float = 99.0
var _t_last: int = 0
var _guard_bone: String = ""
var _guard_q: Quaternion = Quaternion.IDENTITY


func is_reacting() -> bool:
	return (not _pending.is_empty()) or (_since_hit < 3.0 and _energy() > 0.0005)


func add_hit(zone: String, dir: Vector3, strength: float) -> void:
	if not ZONES.has(zone) or not dir.is_finite() or dir.length() < 0.001:
		return
	_pending.append([zone, dir.normalized(), clampf(strength, 0.0, T.REACT_MAX_STRENGTH), char_right])
	if _pending.size() > 6:
		_pending.pop_front()


func clear() -> void:
	_theta.clear()
	_omega.clear()
	_pending.clear()
	_since_hit = 99.0
	_guard_bone = ""


func _energy() -> float:
	var e: float = 0.0
	for k in _theta.keys():
		e += (_theta[k] as Vector3).length_squared() + 0.01 * (_omega.get(k, Vector3.ZERO) as Vector3).length_squared()
	return e


func _process_modification_with_delta(_delta: float) -> void:
	apply_now()


func _process_modification() -> void:
	apply_now()


func _resolve(sk: Skeleton3D) -> void:
	_resolved = true
	_ids.clear()
	_child_ids.clear()
	for short in BONES.keys():
		var id: int = _find(sk, String(short))
		if id >= 0:
			_ids[short] = id
			var c: String = String((BONES[short] as Array)[2])
			_child_ids[short] = _find(sk, c) if c != "" else -1


func _find(sk: Skeleton3D, short: String) -> int:
	for p in PREFIXES:
		var id: int = sk.find_bone(p + short)
		if id >= 0:
			return id
	return -1


func apply_now() -> void:
	var sk: Skeleton3D = get_skeleton()
	if sk == null or influence <= 0.0:
		return
	if not _resolved:
		_resolve(sk)
	if _ids.is_empty():
		return
	# a pass that starts from a pose we already rotated (the engine did not reset it): do not rotate it twice
	if _guard_bone != "" and _ids.has(_guard_bone) and sk.get_bone_pose_rotation(_ids[_guard_bone]).is_equal_approx(_guard_q):
		return
	var sk_basis: Basis = sk.global_basis.orthonormalized()
	var sk_inv: Basis = sk_basis.inverse()

	var now: int = Time.get_ticks_usec()
	var dt: float = 0.0
	if _t_last != 0:
		dt = float(now - _t_last) / 1000000.0
	if dt > 0.25:
		clear()      # the modifier did not run for a while (muted by a ragdoll, hidden body): start from rest
		dt = 0.0
	if dt >= 0.0005:   # a second pass in the same frame must not integrate again
		_t_last = now
		_integrate(minf(dt, 0.05))
	elif _t_last == 0:
		_t_last = now

	_consume_hits(sk, sk_basis)

	var wrote: bool = false
	for short in ORDER:
		if not _ids.has(short) or not _theta.has(short):
			continue
		var th: Vector3 = _theta[short]
		var ang: float = th.length()
		if ang < 0.0002:
			continue
		var id: int = _ids[short]
		var parent: int = sk.get_bone_parent(id)
		if parent < 0:
			continue
		var q := Quaternion(th / ang, ang * influence)
		var rot_skeleton: Basis = sk_inv * Basis(q) * sk_basis
		var bone_basis: Basis = sk.get_bone_global_pose(id).basis.orthonormalized()
		var parent_basis: Basis = sk.get_bone_global_pose(parent).basis.orthonormalized()
		var local_basis: Basis = parent_basis.inverse() * (rot_skeleton * bone_basis)
		var lq: Quaternion = local_basis.get_rotation_quaternion()
		sk.set_bone_pose_rotation(id, lq)
		if not wrote:
			_guard_bone = String(short)
			_guard_q = lq
			wrote = true
	if not wrote:
		_guard_bone = ""


func _integrate(dt: float) -> void:
	_since_hit += dt
	var stiff: float = lerpf(T.REACT_LOOSE, 1.0, smoothstep(0.0, T.REACT_RECOVER, _since_hit))
	var steps: int = maxi(1, int(ceil(dt / (1.0 / 120.0))))
	var h: float = dt / float(steps)
	for s in steps:
		for short in _theta.keys():
			var k: float = float((BONES[short] as Array)[0]) * stiff
			var maxa: float = float((BONES[short] as Array)[1]) * T.REACT_ANGLE_SCALE
			var th: Vector3 = _theta[short]
			var om: Vector3 = _omega.get(short, Vector3.ZERO)
			var acc: Vector3 = -k * th - 2.0 * T.REACT_DAMPING_RATIO * sqrt(k) * om
			om += acc * h
			th += om * h
			if th.length() > maxa:
				th = th.limit_length(maxa)
				om *= 0.5
			_theta[short] = th
			_omega[short] = om
	# forget bones that came to rest
	for short in _theta.keys():
		if (_theta[short] as Vector3).length() < 0.0003 and (_omega.get(short, Vector3.ZERO) as Vector3).length() < 0.003:
			_theta.erase(short)
			_omega.erase(short)


func _consume_hits(sk: Skeleton3D, sk_basis: Basis) -> void:
	if _pending.is_empty():
		return
	var xf: Transform3D = sk.global_transform
	for hit in _pending:
		var zone: String = hit[0]
		var d: Vector3 = hit[1]
		var strength: float = hit[2]
		var right: Vector3 = hit[3]
		var side: String = "Right" if (-d).dot(right) >= 0.0 else "Left"   # the side the bullet came from
		for entry in (ZONES[zone] as Array):
			var short: String = String((entry as Array)[0])
			var w: float = float((entry as Array)[1])
			if short.begins_with("@"):
				short = side + short.substr(1)
			if not _ids.has(short):
				continue
			var id: int = _ids[short]
			var lever: Vector3 = _lever(sk, xf, short, id)
			var kick: Vector3 = lever.cross(d) * (w * strength * T.REACT_IMPULSE)
			_omega[short] = (_omega.get(short, Vector3.ZERO) as Vector3) + kick
			if not _theta.has(short):
				_theta[short] = Vector3.ZERO
		_since_hit = 0.0
	_pending.clear()


## unit vector along the bone (joint -> next joint) in world space
func _lever(sk: Skeleton3D, xf: Transform3D, short: String, id: int) -> Vector3:
	var here: Vector3 = xf * sk.get_bone_global_pose(id).origin
	var cid: int = int(_child_ids.get(short, -1))
	var v: Vector3
	if cid >= 0:
		v = (xf * sk.get_bone_global_pose(cid).origin) - here
	else:
		var parent: int = sk.get_bone_parent(id)
		v = here - (xf * sk.get_bone_global_pose(parent).origin) if parent >= 0 else Vector3.UP
	return v.normalized() if v.length() > 0.0001 else Vector3.UP
