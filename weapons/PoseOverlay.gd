extends SkeletonModifier3D
class_name PoseOverlay
## يدمج مقطع أنميشن (Mixamo) فوق وضعية الجسم الحالية بوزن weight (0..1) ووقت t، مستقلاً عن AnimationTree.
## يُستعمل لأنميشن التوقف بعد الجري ولإطلاق النار. الحوض: الارتفاع (Y) فقط كي لا ينزاح اللاعب.

var anim: Animation
var t := 0.0
var weight := 0.0
## true = only spine / neck / head / shoulders / arms are blended (legs and hips are left alone), so the firing pose
## never makes the legs "walk". Set it BEFORE set_clip(); the track list is rebuilt when the clip changes.
var upper_body_only := false
var _built: Animation
var _built_upper := false

const LOWER_BONES: Array[String] = ["hips", "upleg", "leg", "foot", "toe"]
var _tracks: Array = []   # [bone_id, track, is_rot]

## Crossfade: fade_from_current() remembers the pose shown RIGHT NOW (upper body only) and blends from it to whatever the animation gives next,
## so a hard clip swap (Rifle_Idle <-> Rifle_Aiming_Idle) no longer pops.
var _snap: Dictionary = {}   # bone id -> Quaternion
var _fade := 0.0
var _fade_dur := 0.3


func fade_from_current(dur := 0.3) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	_snap.clear()
	for i in sk.get_bone_count():
		if _is_lower(sk.get_bone_name(i)):
			continue
		_snap[i] = sk.get_bone_pose_rotation(i)
	_fade = 1.0
	_fade_dur = maxf(dur, 0.05)


func set_clip(a: Animation) -> void:
	anim = a


func _is_lower(bone: String) -> bool:
	var b := bone.to_lower()
	for k in LOWER_BONES:
		if b.contains(k):
			return true
	return false


func _build(sk: Skeleton3D) -> void:
	_built = anim
	_built_upper = upper_body_only
	_tracks.clear()
	for i in anim.get_track_count():
		var ty := anim.track_get_type(i)
		if ty != Animation.TYPE_ROTATION_3D and ty != Animation.TYPE_POSITION_3D:
			continue
		var path := String(anim.track_get_path(i))
		var bone := path.get_slice(":", path.get_slice_count(":") - 1)
		if ty == Animation.TYPE_POSITION_3D and not bone.to_lower().ends_with("hips"):
			continue
		if upper_body_only and _is_lower(bone):
			continue
		var id := sk.find_bone(bone)
		if id >= 0:
			_tracks.append([id, i, ty == Animation.TYPE_ROTATION_3D])


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk != null and _fade > 0.0:
		_fade = maxf(0.0, _fade - get_process_delta_time() / _fade_dur)
		var fw := smoothstep(0.0, 1.0, _fade)
		for id in _snap:
			sk.set_bone_pose_rotation(id, sk.get_bone_pose_rotation(id).slerp(_snap[id], fw))
		if _fade <= 0.0:
			_snap.clear()
	if sk == null or anim == null or weight <= 0.001:
		return
	if _built != anim or _built_upper != upper_body_only:
		_build(sk)
	var tt := clampf(t, 0.0, anim.length)
	for e in _tracks:
		var id: int = e[0]
		if e[2]:
			var q: Quaternion = anim.rotation_track_interpolate(e[1], tt)
			sk.set_bone_pose_rotation(id, sk.get_bone_pose_rotation(id).slerp(q, weight))
		else:
			var p: Vector3 = anim.position_track_interpolate(e[1], tt)
			var cur := sk.get_bone_pose_position(id)
			cur.y = lerpf(cur.y, p.y, weight)
			sk.set_bone_pose_position(id, cur)
