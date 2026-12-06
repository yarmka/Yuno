extends SkeletonModifier3D
class_name PoseCache
## Always the LAST modifier of the invisible Y Bot skeleton: it stores the final pose (after HeadLook lean / spine arch,
## knee dip, head scale and the arm IK) so SwatRetarget copies the finished pose to the visible SWAT body.
## Without it the SWAT body copied the pose from before those procedural layers, so the back never arched.

var gp: Array[Transform3D] = []   # final global bone poses (skeleton space)
var hips_pos: Vector3 = Vector3.ZERO
var head_scale: Dictionary = {}   # bone id -> Vector3
var valid: bool = false


func _process_modification_with_delta(_d: float) -> void:
	var sk: Skeleton3D = get_skeleton()
	if sk == null:
		return
	if get_index() != sk.get_child_count() - 1:
		sk.move_child.call_deferred(self, sk.get_child_count() - 1)   # stay behind any modifier added later
	var n: int = sk.get_bone_count()
	if gp.size() != n:
		gp.resize(n)
	for i in n:
		gp[i] = sk.get_bone_global_pose(i)
	valid = true


func pose(id: int) -> Transform3D:
	return gp[id] if valid and id < gp.size() else Transform3D.IDENTITY
