extends "res://player/movement/MovementModule.gd"
## Section 1: Foot IK. Keeps the feet on uneven ground (stairs, slopes, kerbs, rocks) while standing, walking and running.
##
## This module only MEASURES: every rendered frame it drops one ray under the body and one under each ankle, and hands the height
## differences and ground slopes to FootIKModifier.gd, which bends the legs (see that file). Nothing here touches the movement of the body:
## the capsule, the camera and the speed stay exactly as they were.
##
## IK fades out (it never switches off with a pop) while the body is not walking on the ground: jump, fall, roll, ragdoll, swimming,
## vehicles, climb, cover, slide, curb step-up. Remote players (puppets) have no IK: they are cheap on purpose.
## All numbers: MovementTuning.gd, section 1.

const T = preload("res://player/movement/MovementTuning.gd")
const FootIKModifier = preload("res://player/movement/FootIKModifier.gd")

var _mod: SkeletonModifier3D = null
var _w: float = 0.0
var _delta_s: Array[float] = [0.0, 0.0]
var _normal_s: Array[Vector3] = [Vector3.UP, Vector3.UP]


func _on_setup() -> void:
	if _flag("is_puppet"):
		enabled = false
		return
	var sk: Skeleton3D = _p.get("_target_skeleton") as Skeleton3D
	if sk == null:
		push_warning("FootIK: the player has no skeleton yet; foot IK is off.")
		enabled = false
		return
	_mod = FootIKModifier.new()
	_mod.name = "FootIK"
	sk.add_child(_mod)
	# before PoseCache (which stores the final pose for the visible body); PoseCache also moves itself to the end every frame
	for i in sk.get_child_count():
		if sk.get_child(i) is PoseCache:
			sk.move_child(_mod, sk.get_child(i).get_index())
			break


func reset() -> void:
	_w = 0.0
	_delta_s = [0.0, 0.0]
	_normal_s = [Vector3.UP, Vector3.UP]
	if _mod != null:
		_mod.set("weight", 0.0)
		_mod.call("reset_state")


func on_disabled() -> void:
	reset()


func is_active() -> bool:
	return _w > 0.01


func frame_step(delta: float) -> void:
	if _mod == null or not is_instance_valid(_mod) or delta <= 0.0:
		return
	var allowed: bool = _allowed()
	var goal: float = 1.0 if allowed else 0.0
	_w = move_toward(_w, goal, delta * (T.IK_WEIGHT_IN if goal > _w else T.IK_WEIGHT_OUT))
	_mod.set("weight", _w)
	var basis: Basis = (_p.get("visual_root") as Node3D).global_basis if _p.get("visual_root") != null else Basis.IDENTITY
	_mod.set("char_forward", (-basis.z).normalized())
	if _w <= 0.0 and not allowed:
		_delta_s = [0.0, 0.0]
		_normal_s = [Vector3.UP, Vector3.UP]
		_mod.set("delta_y", _delta_s)
		_mod.set("normal", _normal_s)
		return
	if not bool(_mod.get("ready_ok")):
		return   # the modifier has not measured the legs yet (first frame)

	var leg: float = float(_mod.get("leg_length"))
	var space: PhysicsDirectSpaceState3D = (_p as Node3D).get_world_3d().direct_space_state
	var body_pos: Vector3 = (_p as Node3D).global_position
	var body_hit: Dictionary = _ray(space, body_pos, body_pos.y + T.IK_RAY_UP * leg, body_pos.y - T.IK_RAY_DOWN * leg)
	var body_y: float = body_pos.y
	if not body_hit.is_empty():
		body_y = (body_hit["position"] as Vector3).y
	var ankles: Array = _mod.get("anim_ankle")
	var rate: float = 1.0 - exp(-T.IK_OFFSET_SMOOTH * delta)
	for s in 2:
		var a: Vector3 = ankles[s]
		var hit: Dictionary = _ray(space, a, body_y + T.IK_RAY_UP * leg, body_y - T.IK_RAY_DOWN * leg)
		var want_delta: float = 0.0
		var want_normal: Vector3 = Vector3.UP
		if not hit.is_empty():
			want_delta = (hit["position"] as Vector3).y - body_y
			want_normal = hit["normal"]
		_delta_s[s] = lerpf(_delta_s[s], want_delta, rate)
		_normal_s[s] = _normal_s[s].lerp(want_normal, rate).normalized()
	_mod.set("delta_y", _delta_s)
	_mod.set("normal", _normal_s)


func _ray(space: PhysicsDirectSpaceState3D, at: Vector3, top_y: float, bottom_y: float) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(Vector3(at.x, top_y, at.z), Vector3(at.x, bottom_y, at.z), T.IK_RAY_MASK)
	q.exclude = [(_p as CollisionObject3D).get_rid()]
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty() or (hit["normal"] as Vector3).y < T.IK_MIN_NORMAL_Y:
		return {}
	return hit


## True while the body is standing / walking / running on the ground on its own legs.
func _allowed() -> bool:
	if _flag("_rolling") or _flag("_knocked") or _flag("_dead") or _flag("swimming") or _flag("car_busy"):
		return false
	var on_floor: bool = (_p as CharacterBody3D).is_on_floor() or int(_p.get("_ground_lock_frames")) > 0
	if not on_floor:
		return false
	var ms: Object = _p.get("_move_sys") as Object
	if ms != null and (ms.call("is_climbing") == true or ms.call("is_covering") == true or ms.call("is_sliding") == true):
		return false
	var step_fx: Object = _p.get("_step_up_fx") as Object
	if step_fx != null and step_fx.call("is_playing") == true:
		return false
	return true


func _flag(var_name: String) -> bool:
	return _p.get(var_name) == true
