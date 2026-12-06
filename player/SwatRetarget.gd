extends SkeletonModifier3D
class_name SwatRetarget
## ينسخ وضعية هيكل Y Bot (المحرّك غير المرئي) إلى هيكل SWAT الأصلي كل إطار. يُضاف كابن لهيكل SWAT.
##   Q = Gy_pose * Gy_rest^-1          (دلتا عالمية لكل عظمة، بفضاء الهيكل)
##   Rt = Corr * G_swat_rest           (تصحيح اتجاه العظمة: وضعية A عند SWAT -> اتجاه T عند Y Bot؛ على الوضعية فقط، الميش لا يُمَس)
##   G_swat_pose = Q * Rt              ثم يُحوَّل لدوران محلي نسبةً لأب العظمة.
## Hips: إزاحة (pose - rest) عند Y Bot مقسومة على ratio (نسبة ارتفاع Hips Y Bot/SWAT). scale الرأس يُنسخ (لإخفاء الرأس في الشخص الأول).

var source: Skeleton3D          # هيكل Y Bot
var ratio: float = 1.0          # ارتفاع Hips عند Y Bot / ارتفاع Hips عند SWAT
## بيانات عظام السكن (تضبطها CharacterSkin قبل الإضافة للشجرة). فارغة = بيانات SWAT. الترتيب هرمي (الأب قبل الابن).
var bone_names: Array = []
var bone_parents: Array = []

var _cache: PoseCache = null   # final pose of the Y Bot skeleton (after lean / arch / arm IK)
var _ready_ok: bool = false
var _failed: bool = false
var _ragdoll_logged: bool = false
var _ids_s: Array[int] = []
var _ids_y: Array[int] = []
var _par: Array[int] = []
var _rt: Array[Quaternion] = []
var _yrest: Array[Quaternion] = []
var _head: int = -1
var _s_hips_rest: Vector3 = Vector3.ZERO
var _y_hips_rest: Vector3 = Vector3.ZERO
var _shift: Vector3 = Vector3.ZERO   # توسيط جسم SWAT على محور Y Bot (كان مزاحاً ~3سم لليمين)


func _setup(skel: Skeleton3D) -> void:
	_failed = true
	if bone_names.is_empty() or bone_parents.size() != bone_names.size():
		bone_names = CharacterSkin.BoneData.NAMES
		bone_parents = CharacterSkin.BoneData.PARENT
	var names: Array = bone_names
	var parents: Array = bone_parents
	var n: int = names.size()
	_ids_s.clear()
	_ids_y.clear()
	_par.clear()
	_rt.clear()
	_yrest.clear()
	for i in n:
		var si: int = CharacterSkin._find_bone(skel, String(names[i]))
		var yi: int = CharacterSkin._find_bone(source, String(names[i]))
		if si < 0 or yi < 0:
			push_warning("SwatRetarget: العظمة %s غير موجودة في أحد الهيكلين." % String(names[i]))
			return
		_ids_s.append(si)
		_ids_y.append(yi)
		_par.append(int(parents[i]))
	# العظمة الابن الرئيسية لكل عظمة (أول ابن، والكف -> أوسط الأصابع)
	var child: Array[int] = []
	child.resize(n)
	child.fill(-1)
	for i in n:
		var p: int = _par[i]
		if p >= 0 and child[p] < 0:
			child[p] = i
	for side in ["Left", "Right"]:
		var h: int = names.find(side + "Hand")
		var m: int = names.find(side + "HandMiddle1")
		if h >= 0 and m >= 0:
			child[h] = m
	var corr: Array[Quaternion] = []
	var delta: Array[Quaternion] = []
	for i in n:
		var c: Quaternion = Quaternion.IDENTITY
		var sq: Quaternion = skel.get_bone_global_rest(_ids_s[i]).basis.orthonormalized().get_rotation_quaternion()
		var yq: Quaternion = source.get_bone_global_rest(_ids_y[i]).basis.orthonormalized().get_rotation_quaternion()
		var rt: Quaternion
		var dl: Quaternion = Quaternion.IDENTITY
		if child[i] >= 0:
			var ds: Vector3 = skel.get_bone_global_rest(_ids_s[child[i]]).origin - skel.get_bone_global_rest(_ids_s[i]).origin
			var dy: Vector3 = source.get_bone_global_rest(_ids_y[child[i]]).origin - source.get_bone_global_rest(_ids_y[i]).origin
			rt = c * sq
			if ds.length() > 0.000001 and dy.length() > 0.000001:
				c = Quaternion(ds.normalized(), dy.normalized())
				rt = c * sq
				# إزالة التواء (roll) الباقي: أصغر دوران بين محاور العظمتين المحليين بدل الالتواء المتراكم (كان ~22° في الكف)
				var a_s: Vector3 = sq.inverse() * ds.normalized()
				var a_y: Vector3 = yq.inverse() * dy.normalized()
				var fixed: Quaternion = yq * Quaternion(a_s, a_y)
				dl = fixed * rt.inverse()
				rt = fixed
		else:
			if _par[i] >= 0:
				c = corr[_par[i]]
				dl = delta[_par[i]]
			rt = dl * (c * sq)
		corr.append(c)
		delta.append(dl)
		_rt.append(rt)
		_yrest.append(yq)
	_head = names.find("Head")
	_s_hips_rest = skel.get_bone_rest(_ids_s[0]).origin
	var lu: int = names.find("LeftUpLeg")
	var ru: int = names.find("RightUpLeg")
	if lu >= 0 and ru >= 0:
		_shift = Vector3(-(skel.get_bone_global_rest(_ids_s[lu]).origin.x + skel.get_bone_global_rest(_ids_s[ru]).origin.x) * 0.5, 0.0, 0.0)
	_y_hips_rest = source.get_bone_rest(_ids_y[0]).origin
	_failed = false
	_ready_ok = true


func _ygp(id: int) -> Transform3D:
	if _cache == null or not is_instance_valid(_cache):
		_cache = null
		for c in source.get_children():
			if c is PoseCache:
				_cache = c
				break
		if _cache == null:
			_cache = PoseCache.new()
			_cache.name = "PoseCache"
			source.add_child(_cache)
	if _cache.valid:
		return _cache.pose(id)
	return source.get_bone_global_pose(id)


func _process_modification() -> void:
	var skel: Skeleton3D = get_skeleton()
	if skel == null or source == null or _failed:
		return
	if not _ready_ok:
		_setup(skel)
		if _failed:
			return
	var n: int = _ids_s.size()
	var gs: Array[Quaternion] = []
	gs.resize(n)
	# while the ragdoll runs (death) the pose comes from the physical bones themselves, not from the Y Bot skeleton pose
	var rd: RagdollController = null
	var rd_meta: Variant = source.get_meta("ragdoll", null) if is_instance_valid(source) and source.has_meta("ragdoll") else null
	if rd_meta is RagdollController and (rd_meta as RagdollController).active:
		rd = rd_meta as RagdollController
	var names: Array = bone_names
	var gys: Array[Quaternion] = []
	gys.resize(n)
	var hips_t: Variant = null
	if rd != null:
		hips_t = rd.bone_transform(String(names[0]))
		if not _ragdoll_logged:
			_ragdoll_logged = true
			print("SwatRetarget: ragdoll on, pose taken from the physical bones")
	elif _ragdoll_logged:
		_ragdoll_logged = false
	for i in n:
		var gy: Quaternion
		var bt: Variant = rd.bone_transform(String(names[i])) if rd != null else null
		if bt is Transform3D:
			gy = (bt as Transform3D).basis.orthonormalized().get_rotation_quaternion()
		elif rd != null and _par[i] >= 0:
			# a bone without a physical body (Spine, Neck, shoulders, fingers, toes) follows its parent with its own local pose
			gy = gys[_par[i]] * source.get_bone_pose_rotation(_ids_y[i])
		else:
			gy = _ygp(_ids_y[i]).basis.orthonormalized().get_rotation_quaternion()
		gys[i] = gy
		var g: Quaternion = (gy * _yrest[i].inverse()) * _rt[i]
		gs[i] = g
		var local: Quaternion = g
		if _par[i] >= 0:
			local = gs[_par[i]].inverse() * g
		skel.set_bone_pose_rotation(_ids_s[i], local.normalized())
	var dp: Vector3 = source.get_bone_pose_position(_ids_y[0]) - _y_hips_rest
	if hips_t is Transform3D:
		dp = (hips_t as Transform3D).origin - _y_hips_rest   # the hips fall to the floor with the physical body
	skel.set_bone_pose_position(_ids_s[0], _s_hips_rest + _shift + dp / maxf(ratio, 0.000001))
	if _head >= 0:
		skel.set_bone_pose_scale(_ids_s[_head], source.get_bone_pose_scale(_ids_y[_head]))
	if rd == null:
		_fix_hands(skel)   # no arm IK on a dead body
	_normalize_hand_scale(skel)


## يثبّت حجم الكفّين والأصابع على حجمهما الأصلي، ويصغّر الكف اليمنى قليلاً وقت حمل السلاح
## (قريبة من الكاميرا فتبدو أكبر من اليسرى). RIGHT_HAND_SCALE = 1.0 يلغي التصغير.
const RIGHT_HAND_SCALE := 0.80
func _normalize_hand_scale(skel: Skeleton3D) -> void:
	var rs := 1.0
	if _ik != null and is_instance_valid(_ik) and _ik.active:
		rs = lerpf(1.0, RIGHT_HAND_SCALE, clampf(_ik.weight, 0.0, 1.0))
	var names: Array = bone_names
	for i in names.size():
		var nm: String = String(names[i])
		if nm.contains("Hand") and not nm.contains("Arm"):
			var id: int = _ids_s[i]
			var sc: Vector3 = skel.get_bone_rest(id).basis.get_scale()
			if nm == "RightHand":
				sc *= rs
			skel.set_bone_pose_scale(id, sc)


## بعد نسخ الوضعية: أطوال/أكتاف SWAT تختلف عن Y Bot فتبتعد يداه عن السلاح. هنا نحرّك ذراعي SWAT (IK بعظمتين)
## ليصل كفّاه إلى مكان كفّي Y Bot الذي ثبّته WeaponArmIK على السلاح، بنفس وزن الإمساك.
func _fix_hands(skel: Skeleton3D) -> void:
	if _ik == null:
		for c in source.get_children():
			if c is WeaponArmIK:
				_ik = c
				break
	if _ik == null or not _ik.active or _ik.weight <= 0.001:
		return
	var names: Array = bone_names
	for side in ["Left", "Right"]:
		var ia: int = names.find(side + "Arm")
		var iff: int = names.find(side + "ForeArm")
		var ih: int = names.find(side + "Hand")
		if ia < 0 or iff < 0 or ih < 0:
			continue
		var a: int = _ids_s[ia]
		var f: int = _ids_s[iff]
		var h: int = _ids_s[ih]
		var hand_before: Basis = _swb(skel, h)
		var target: Vector3 = source.global_transform * _ygp(_ids_y[ih]).origin
		var pole: Vector3 = source.global_transform * _ygp(_ids_y[iff]).origin
		var r: Vector3 = _swp(skel, a)
		var m: Vector3 = _swp(skel, f)
		var e: Vector3 = _swp(skel, h)
		target = e.lerp(target, clampf(_ik.weight, 0.0, 1.0))
		var l1: float = (m - r).length()
		var l2: float = (e - m).length()
		var to_t: Vector3 = target - r
		var d: float = clampf(to_t.length(), absf(l1 - l2) + 0.01, l1 + l2 - 0.001)
		var u: Vector3 = to_t.normalized()
		var pd: Vector3 = (pole - r) - u * (pole - r).dot(u)
		if pd.length() < 0.0001:
			pd = Vector3.DOWN
		pd = pd.normalized()
		var ca: float = clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
		var elbow: Vector3 = r + u * (l1 * ca) + pd * (l1 * sqrt(maxf(0.0, 1.0 - ca * ca)))
		_srot(skel, a, m - r, elbow - r)
		m = _swp(skel, f)
		e = _swp(skel, h)
		_srot(skel, f, e - m, (r + u * d) - m)
		_sset(skel, h, hand_before)


var _ik: WeaponArmIK


func _swp(sk: Skeleton3D, id: int) -> Vector3:
	return sk.global_transform * sk.get_bone_global_pose(id).origin


func _swb(sk: Skeleton3D, id: int) -> Basis:
	return (sk.global_transform.basis * sk.get_bone_global_pose(id).basis).orthonormalized()


func _sset(sk: Skeleton3D, id: int, wb: Basis) -> void:
	var par: int = sk.get_bone_parent(id)
	var pb: Basis = sk.global_transform.basis
	if par >= 0:
		pb = pb * sk.get_bone_global_pose(par).basis
	sk.set_bone_pose_rotation(id, (pb.orthonormalized().inverse() * wb.orthonormalized()).get_rotation_quaternion())


func _srot(sk: Skeleton3D, id: int, from_dir: Vector3, to_dir: Vector3) -> void:
	if from_dir.length() < 0.0001 or to_dir.length() < 0.0001:
		return
	_sset(sk, id, Basis(Quaternion(from_dir.normalized(), to_dir.normalized())) * _swb(sk, id))
