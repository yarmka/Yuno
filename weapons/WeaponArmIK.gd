extends SkeletonModifier3D
class_name WeaponArmIK
## يجعل يدَي Y Bot هما اللي تمسك السلاح: الموديل (بدون ذراعيه) يتموضع عند كتفي اللاعب،
## وكل ذراع تتبع يد الموديل الأصلية (IK بعظمتين) + دوران الكف + انحناء الأصابع. لا يحتاج أي أنميشن إضافي.

var gun_skel: Skeleton3D      # هيكل موديل السلاح (عظام الذراعين فيه مخفية/بدون ميش وتُستعمل كأهداف فقط)
var rig: Node3D               # جذر السلاح (top_level)
var aim_basis := Basis.IDENTITY
var pos_offset := Vector3.ZERO   # بالمتر، في فضاء التصويب
var rot_offset := Basis.IDENTITY
var scale_mul := 1.0
var weight := 0.0
var shoulder_mid := Vector3.ZERO  # منتصف كتفي اللاعب (عالمي)
## 0 = حمل بلا تصويب: مؤخرة/قبضة البندقية تُثبَّت على كف اليد اليمنى كما في أنميشن Rifle_Idle (اليد اليسرى تتبع المقدمة بالـ IK).
## 1 = تصويب: السلاح مثبّت على الكتف كما كان. يُضبط من WeaponController. (RPG يبقى على الكتف دائماً.)
var aim_blend := 1.0
## true = اللاعب واقف: نلتقط مكان السلاح من كف أنميشن Rifle_Idle. false = يمشي/يجري: نجمّد المكان ونثبّته على عظمة الصدر (Spine2)،
## فلا يتأرجح السلاح واليدان مع يدي أنميشن المشي. يُضبط من WeaponController.
var hold_live := true
## true while the player limps with a weapon: the weapon and both hands stay rigid with the body (no sway from the injured_walk torso/shoulders).
var steady := false
var _steady_had := false
var _spine_frz := Transform3D.IDENTITY   # Spine2 pose (skeleton space) frozen when the limp started
var _mid_frz := Vector3.ZERO             # shoulder midpoint (skeleton space) frozen when the limp started
var _rest_local := Transform3D.IDENTITY   # مكان السلاح بالنسبة لعظمة الصدر
var _rest_have := false
## Crouch handling (see _process_modification): the standing shoulder height measured above the feet, and how far the anchor is pulled down now.
const CROUCH_SHOULDER_RATIO := 0.72   # a crouched player's shoulders are at most this share of the standing shoulder height (raise = weapon stays higher)
var _stand_h := 0.0
var _crouch_drop := 0.0
var _spine := -2
var _st_cur: Dictionary = {}              # تمديد الذراع الحالي (مُنعَّم) لكل ذراع
## مؤخرة البندقية (stock) تُثبَّت عند صدر/كتف اللاعب ويدور السلاح حولها؛ pos_offset = مكان المؤخرة بالنسبة لمنتصف الكتفين (فضاء التصويب).
## نقطة المؤخرة والفوهة بإحداثيات عظمة Main_j (وحدات الهيكل = سم). محسوبة من ميش M4 نفسه.
const BUTT_LOCAL := Vector3(0.316, -3.67, -34.315)
const MUZZLE_LOCAL := Vector3(0.344, 1.766, 51.8)   # barrel tip is z = 51.39 (measured on the mesh); flash starts 0.4 cm in front of it (was 52.97)
## حجم السلاح بالنسبة لـ Y Bot: طول ذراع Y Bot 0.55م، ومسافة اليد اليسرى عن المؤخرة 0.48م → 0.92 يجعل اليدين تصلان بدون مد الذراع فوق طاقتها.
const BASE_SCALE := 1.0
var main_bone := -1
## Weapons without a Main_j bone (Beretta): muzzle position in the rig's local space (m). INF = not used.
var muzzle_local := Vector3.INF
## Grip mode (RPG): the model has no arm bones, so the hands go to fixed poses given by RpgGrip.gd (all in the model's local space).
var grip_mode := false
var body: Node3D                 # the player: the weapon is never allowed to go inside his body
var rest_tilt_deg := 30.0        # carried (not aiming) RPG/sniper: muzzle tilts down by this much
var rest_pull := 0.12            # carried RPG/sniper: moved this many metres towards the body
var grip_scale := 1.0
var grip_anchor := Vector3.ZERO
var grip_muzzle := Vector3.ZERO
var grip_hands: Dictionary = {}
## وميض الفوهة: يُحدَّث هنا بعد حل الذراعين مباشرة ليبقى ملتصقاً بالفوهة بلا تأخير إطار.
var flash: Node3D
var flash_scale := 1.0
var flash_roll := 0.0

const PREFIXES: Array[String] = ["mixamorig_", "mixamorig:", "mixamorig", ""]
const FINGERS: Array[String] = ["Index", "Middle", "Ring", "Pinky"]
var _y := {}   # "R"/"L" -> ids عند Y Bot
var _g := {}   # "R"/"L" -> ids عند موديل السلاح
var _k := BASE_SCALE
var _ready_ids := false
var _k_locked := false

## ===== تمريرة SWAT =====
## ذراعا SWAT أقصر من ذراعي Y Bot (~26%) وصدره أسمك (واجهة الصدر ~0.20م أمام منتصف الكتفين)، فكانت المؤخرة واليدان داخل الجسم.
## الحل: نسخة ثانية من هذا المعدّل تعمل على هيكل SWAT نفسه (master = الأساسي):
##  - تحل ذراعيه هو (IK + دوران الكف + الأصابع).
##  - تمدّ الذراع عند الحاجة فقط (تزيح الكوع والرسغ على امتداد العظمة) حتى تصل اليد إلى مكان الإمساك، بحد أقصى STRETCH_MAX.
##  - تُبعد السلاح للأمام بمقدار CHEST_CLEARANCE (م) ليخرج من سُمك الصدر.
## الضبط: CHEST_CLEARANCE أكبر = السلاح أبعد عن الجسم. STRETCH_MAX أكبر = يسمح بمد أطول للذراع. ARM_BEND أقل = ذراع أكثر انحناءً.
const CHEST_CLEARANCE := 0.09
const STRETCH_MAX := 1.32   # مد الذراع (كان 1.7 ثم 1.35 ثم 1.12): أقل = أقل تشوهاً، أكثر = اليد اليسرى تصل للسلاح أثناء الحركة
const ARM_BEND := 0.9
const SWAT_RIG_NODE := &"SwatOriginalRig"
const SLAVE_NAME := &"WeaponArmIKSwat"
var master: WeaponArmIK          # != null => هذه تمريرة SWAT
var arm_len := 0.0               # طول الذراع (كتف -> رسغ) بالمتر العالمي، يُقاس مرة
var _stretched: Array = []       # [[bone, rest_pos], ...] لإرجاعها عند نزول السلاح
var _slave: WeaponArmIK


func _find(sk: Skeleton3D, base: String, exact_prefixes: bool) -> int:
	if exact_prefixes:
		for p in PREFIXES:
			var i := sk.find_bone(p + base)
			if i >= 0:
				return i
		return -1
	for i in sk.get_bone_count():
		if sk.get_bone_name(i).begins_with(base + "_"):
			return i
	return -1


## Beretta naming: R_arm_025 / R_forearm_027 / R_wrist_028 / R_point1_033 (index) / R_middle1 / R_ring1 / R_pink1.
func _ids_beretta(sk: Skeleton3D, side: String) -> Dictionary:
	var s := side + "_"
	var d := {"arm": _find(sk, s + "arm", false), "fore": _find(sk, s + "forearm", false), "hand": _find(sk, s + "wrist", false)}
	var nm := {"Index": "point", "Middle": "middle", "Ring": "ring", "Pinky": "pink"}
	for f in FINGERS:
		d[f] = [_find(sk, s + nm[f] + "1", false), _find(sk, s + nm[f] + "2", false),
				_find(sk, s + nm[f] + "3", false), _find(sk, s + nm[f] + "4", false)]
	return d


func _ids(sk: Skeleton3D, side: String, exact: bool) -> Dictionary:
	var s := "Right" if side == "R" else "Left"
	if not exact and _find(sk, s + "Arm", false) < 0 and _find(sk, side + "_arm", false) >= 0:
		return _ids_beretta(sk, side)
	var d := {"arm": _find(sk, s + "Arm", exact), "fore": _find(sk, s + "ForeArm", exact), "hand": _find(sk, s + "Hand", exact)}
	for f in FINGERS:
		d[f] = [_find(sk, s + "Hand" + f + "1", exact), _find(sk, s + "Hand" + f + "2", exact),
				_find(sk, s + "Hand" + f + "3", exact), _find(sk, s + "Hand" + f + "4", exact)]
	return d


func _valid(d: Dictionary) -> bool:
	if d["arm"] < 0 or d["fore"] < 0 or d["hand"] < 0:
		return false
	for f in FINGERS:
		for k in 3: # عظمة طرف الإصبع (4) اختيارية: بعض الشخصيات (Ch18) بلا عظام نهاية
			if d[f][k] < 0:
				return false
	return true


## موضع عظمة في سلسلة الإصبع؛ إن كانت (4) غير موجودة يُستكمل الطرف بمدّ آخر مقطع بنفس الاتجاه والطول.
func _tip(sk: Skeleton3D, ids: Array, k: int) -> Vector3:
	if ids[k] >= 0:
		return _wp(sk, ids[k])
	var a: Vector3 = _wp(sk, ids[k - 1])
	return a + (a - _wp(sk, ids[k - 2]))


## معرّف السكن المركّب على هيكل تمريرة SWAT (من meta على عقدة الهيكل الأصلي).
func _slave_skin() -> StringName:
	var n: Node = _slave
	while n != null:
		if n.name == SWAT_RIG_NODE and n.has_meta("skin_id"):
			return n.get_meta("skin_id")
		n = n.get_parent()
	return &"swat"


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


## إطار الكف من مواقع الأصابع (مستقل عن اتجاه محاور العظام في كل ملف).
func _hand_frame(sk: Skeleton3D, d: Dictionary) -> Basis:
	var h := _wp(sk, d["hand"])
	var y := (_wp(sk, d["Middle"][0]) - h).normalized()
	var a := _wp(sk, d["Index"][0]) - _wp(sk, d["Pinky"][0])
	var x := (a - y * a.dot(y)).normalized()
	return Basis(x, y, x.cross(y))


func _rotate_to(sk: Skeleton3D, id: int, from_dir: Vector3, to_dir: Vector3) -> void:
	if from_dir.length() < 0.0001 or to_dir.length() < 0.0001:
		return
	var q := Quaternion(from_dir.normalized(), to_dir.normalized())
	_set_wb(sk, id, Basis(q) * _wb(sk, id))


## التمريرة الثانية تنسخ كل معاملات الأساسي كل إطار (ويتوقف عملها تلقائياً حين يصير وزن الأساسي صفراً).
func _sync_from_master() -> bool:
	if master == null or not is_instance_valid(master) or not master.is_inside_tree():
		return false
	# The weapon skeleton changed (M4 <-> Beretta): the bone ids found for the old one are garbage for the new one, so re-resolve them.
	# (Without this the SWAT arms kept the first weapon's ids and every later grip was wrong.)
	if gun_skel != master.gun_skel or main_bone != master.main_bone:
		_ready_ids = false
	gun_skel = master.gun_skel
	rig = master.rig
	main_bone = master.main_bone
	aim_basis = master.aim_basis
	rot_offset = master.rot_offset
	weight = master.weight
	flash = master.flash
	flash_roll = master.flash_roll
	flash_scale = master.flash_scale
	muzzle_local = master.muzzle_local   # (was missing: the Beretta muzzle point never reached the SWAT pass, which then moved the flash ~1.5 m away every frame)
	shoulder_mid = master.shoulder_mid
	grip_mode = master.grip_mode
	grip_scale = master.grip_scale
	grip_anchor = master.grip_anchor
	grip_muzzle = master.grip_muzzle
	grip_hands = master.grip_hands
	pos_offset = master.pos_offset
	scale_mul = master.scale_mul
	return true


## يبحث عن هيكل SWAT الأصلي (إن كان السكن الحالي swat) ويركّب عليه تمريرة ثانية. يُستدعى مؤجّلاً.
func _ensure_slave(sk: Skeleton3D) -> void:
	if _slave != null and is_instance_valid(_slave) and _slave.is_inside_tree():
		return
	_slave = null
	var holder: Node = sk.get_parent()
	if holder == null:
		return
	var rn: Node = holder.get_node_or_null(NodePath(String(SWAT_RIG_NODE)))
	if rn == null:
		return
	var ss: Skeleton3D = null
	for n in rn.find_children("*", "Skeleton3D", true, false):
		ss = n as Skeleton3D
		break
	if ss == null:
		return
	var ex: Node = ss.get_node_or_null(NodePath(String(SLAVE_NAME)))
	if ex != null:
		_slave = ex as WeaponArmIK
		if _slave != null:
			_slave.master = self
		return
	_make_slave.call_deferred(ss)


func _make_slave(ss: Skeleton3D) -> void:
	if ss == null or not is_instance_valid(ss) or not ss.is_inside_tree():
		return
	if ss.get_node_or_null(NodePath(String(SLAVE_NAME))) != null:
		return
	var m := WeaponArmIK.new()
	m.name = String(SLAVE_NAME)
	m.master = self
	ss.add_child(m) # بعد SwatRetarget في الترتيب: يكتب فوق نسخة الذراعين
	_slave = m


## حمل بلا تصويب: كف السلاح اليمنى (الأصلية في موديل M4) تنطبق على كف اليد اليمنى في أنميشن Rifle_Idle (مكاناً واتجاهاً)،
## ثم يُحفظ المكان بالنسبة لعظمة الصدر. أثناء المشي/الجري لا نلتقط من اليد (تتأرجح) بل نبقي السلاح ثابتاً على الصدر.
func _rest_transform(sk: Skeleton3D, inv: Transform3D, kk: float, clear: float) -> Transform3D:
	var yr: Dictionary = _y["R"]
	var gr: Dictionary = _g["R"]
	if _spine == -2:
		_spine = _find(sk, "Spine2", true)
	var sx := Transform3D(sk.global_transform.basis.orthonormalized(), sk.global_transform.origin)
	if _spine >= 0:
		var gp: Transform3D = sk.get_bone_global_pose(_spine)
		if steady:
			if not _steady_had:
				_spine_frz = gp
			gp = _spine_frz
		sx = Transform3D((sk.global_transform.basis * gp.basis).orthonormalized(), sk.global_transform * gp.origin)
	if (hold_live and not steady) or not _rest_have:
		var fy: Basis = _hand_frame(sk, yr)
		var fg_local: Basis
		var pg_local: Vector3
		if grip_mode:
			# RPG / sniper: the right-hand grip pose is already in model space, so the weapon rides on the animated right hand (same as the M4)
			fg_local = (grip_hands["R"]["frame"] as Basis).orthonormalized()
			pg_local = grip_hands["R"]["pos"] as Vector3
		else:
			fg_local = inv.basis.orthonormalized() * _hand_frame(gun_skel, gr)
			pg_local = inv * _wp(gun_skel, gr["hand"])
		var tilt := Basis(Vector3.RIGHT, deg_to_rad(rest_tilt_deg)) if grip_mode else Basis()
		var bb: Basis = ((fy * fg_local.inverse()).orthonormalized() * tilt).scaled(Vector3.ONE * kk)
		var cap := Transform3D(bb.orthonormalized(), _wp(sk, yr["hand"]) - bb * pg_local)
		var want: Transform3D = sx.affine_inverse() * cap
		if not _rest_have:
			_rest_local = want
			_rest_have = true
		else:
			var w: float = 1.0 - exp(-10.0 * get_process_delta_time())
			_rest_local = Transform3D(Basis(_rest_local.basis.get_rotation_quaternion().slerp(want.basis.get_rotation_quaternion(), w)), _rest_local.origin.lerp(want.origin, w))
	var t: Transform3D = sx * _rest_local
	var out := Transform3D(t.basis.orthonormalized().scaled(Vector3.ONE * kk), t.origin)
	if grip_mode and rest_pull > 0.0:
		var dd: Vector3 = sx.origin - out.origin
		dd.y = 0.0
		if dd.length() > 0.01:
			out.origin += dd.normalized() * minf(rest_pull, dd.length())
	if clear > 0.0:
		var f: Vector3 = aim_basis * Vector3(0.0, 0.0, -1.0)
		f.y = 0.0
		if f.length() > 0.001:
			out.origin += f.normalized() * clear
	return out


## Safety net: samples along the barrel must stay outside a simple body volume (legs/hips wider, chest, head). Pushes the whole weapon out horizontally.
func _keep_out(local_anchor: Vector3) -> void:
	if body == null or rig == null:
		return
	var a: Vector3 = rig.global_transform * local_anchor
	var m: Vector3 = muzzle_xf().origin
	var c: Vector3 = body.global_position
	var push := Vector3.ZERO
	for f in [0.3, 0.5, 0.7, 0.85, 1.0]:
		var w: Vector3 = a.lerp(m, f)
		var h: float = w.y - c.y
		if h < -0.1 or h > 1.9:
			continue
		var rad: float = 0.24 if h < 1.05 else (0.18 if h < 1.6 else 0.12)
		var r := Vector3(w.x - c.x, 0.0, w.z - c.z)
		var d := r.length()
		if d >= rad:
			continue
		var dir := r / d if d > 0.001 else Vector3(m.x - a.x, 0.0, m.z - a.z).normalized()
		var cand := dir * (rad - d)
		if cand.length() > push.length():
			push = cand
	if push != Vector3.ZERO:
		var t := rig.global_transform
		t.origin += push
		rig.global_transform = t


func _unstretch(sk: Skeleton3D) -> void:
	if _stretched.is_empty() or sk == null:
		return
	for e in _stretched:
		sk.set_bone_pose_position(int(e[0]), e[1])
	_stretched.clear()
	_st_cur.clear()


## يمدّ الذراع (كوع + رسغ) على امتداد العظمة بقدر ما يحتاجه الوصول إلى الهدف، بوزن الإمساك.
func _stretch_arm(sk: Skeleton3D, y: Dictionary, target: Vector3) -> void:
	var fa: int = y["fore"]
	var ha: int = y["hand"]
	var rf: Vector3 = sk.get_bone_rest(fa).origin
	var rh: Vector3 = sk.get_bone_rest(ha).origin
	var sc: float = sk.global_transform.basis.get_scale().x
	var base: float = (rf.length() + rh.length()) * sc
	if base < 0.0001:
		return
	var need: float = (target - _wp(sk, y["arm"])).length()
	var st: float = clampf(need / (ARM_BEND * base), 1.0, STRETCH_MAX)
	st = lerpf(1.0, st, clampf(weight, 0.0, 1.0))
	var prev: float = float(_st_cur.get(fa, 1.0))
	st = lerpf(prev, st, 1.0 - exp(-16.0 * get_process_delta_time()))
	_st_cur[fa] = st
	var known := false
	for e in _stretched:
		if int(e[0]) == fa:
			known = true
	if not known:
		_stretched.append([fa, rf])
		_stretched.append([ha, rh])
	sk.set_bone_pose_position(fa, rf * st)
	sk.set_bone_pose_position(ha, rh * st)


## ===== مانع دخول السلاح في الجسم (كل الأسلحة) =====
## الجذع = قطع ناقص أفقي حول محور (الحوض -> الرقبة). أي نقطة من جسم السلاح (بعد منطقة المؤخرة) تدخل فيه تُدفع للأمام حتى تخرج.
## BODY_FRONT: سماكة الصدر للأمام (م). BODY_SIDE: نصف العرض. BODY_SKIP: طول المؤخرة المسموح لها تلمس الكتف. BODY_MAX_PUSH: أقصى دفع.
const BODY_BLOCK := true
const BODY_FRONT := 0.20
const BODY_SIDE := 0.26
const BODY_SKIP := 0.24
const BODY_MAX_PUSH := 0.14
var _hips := -2
var _neck := -2
var _push_cur := 0.0


func _body_block(sk: Skeleton3D, local_anchor: Vector3) -> void:
	if not BODY_BLOCK:
		return
	if _hips == -2:
		_hips = _find(sk, "Hips", true)
		_neck = _find(sk, "Neck", true)
	if _hips < 0 or _neck < 0:
		return
	var fwd: Vector3 = aim_basis * Vector3(0.0, 0.0, -1.0)
	fwd.y = 0.0
	if fwd.length() < 0.001:
		return
	fwd = fwd.normalized()
	var side: Vector3 = fwd.cross(Vector3.UP)
	var hp := _wp(sk, _hips)
	var np := _wp(sk, _neck)
	if np.y - hp.y < 0.05:
		return
	var butt: Vector3 = rig.global_transform * local_anchor
	var tip: Vector3 = muzzle_xf().origin
	var length: float = (tip - butt).length()
	var need := 0.0
	if length > BODY_SKIP + 0.02:
		var dir: Vector3 = (tip - butt) / length
		for i in 9:
			var p: Vector3 = butt + dir * lerpf(BODY_SKIP, length, float(i) / 8.0)
			if p.y > np.y or p.y < hp.y:
				continue
			var c: Vector3 = hp.lerp(np, inverse_lerp(hp.y, np.y, p.y))
			var rel: Vector3 = p - c
			var f: float = rel.dot(fwd)
			if f < 0.0:
				continue
			var sx: float = rel.dot(side) / BODY_SIDE
			if absf(sx) >= 1.0:
				continue
			need = maxf(need, BODY_FRONT * sqrt(1.0 - sx * sx) - f)
	need = clampf(need, 0.0, BODY_MAX_PUSH)
	_push_cur = lerpf(_push_cur, need, 1.0 - exp(-20.0 * get_process_delta_time()))
	if _push_cur > 0.0005:
		rig.global_position += fwd * _push_cur


func _process_modification() -> void:
	var sk := get_skeleton()
	if master != null and not _sync_from_master():
		_unstretch(sk)
		return
	if sk == null or (gun_skel == null and not grip_mode) or rig == null or weight <= 0.001:
		_steady_had = false
		_unstretch(sk)
		return
	if master == null:
		_ensure_slave(sk)
	if not _ready_ids:
		_ready_ids = true
		for s in ["R", "L"]:
			_y[s] = _ids(sk, s, true)
			_g[s] = _ids(gun_skel, s, false) if gun_skel != null else {}
		var g_ok: bool = grip_mode or (_valid(_g["R"]) and _valid(_g["L"]))
		if not (_valid(_y["R"]) and _valid(_y["L"]) and g_ok):
			push_warning("WeaponArmIK: عظام الذراعين/الأصابع ناقصة (Y Bot أو موديل السلاح)")
			_y.clear()
		else:
			var y0: Dictionary = _y["R"]
			arm_len = (_wp(sk, y0["fore"]) - _wp(sk, y0["arm"])).length() + (_wp(sk, y0["hand"]) - _wp(sk, y0["fore"])).length()
	if _y.is_empty():
		return
	var yr: Dictionary = _y["R"]
	var gr: Dictionary = _g["R"]
	var k_now := grip_scale if grip_mode else _k
	var inv := rig.global_transform.affine_inverse()
	# نقطة التثبيت: مؤخرة البندقية (تتبع عظمة Main فتتحرك مع أنميشن الارتداد/التلقيم). مقاسة بفضاء الجذر المحلي حتى لا يتأثر بحجم الجذر الحالي → لا رعشة.
	var local_anchor: Vector3
	if grip_mode:
		local_anchor = grip_anchor
	elif main_bone >= 0:
		local_anchor = inv * (gun_skel.global_transform * (gun_skel.get_bone_global_pose(main_bone) * BUTT_LOCAL))
	else:
		local_anchor = inv * ((_wp(gun_skel, gr["arm"]) + _wp(gun_skel, _g["L"]["arm"])) * 0.5)
	if master == null:
		# الأساسي فقط يضع جذر السلاح؛ تمريرة SWAT تحل ذراعيها نحو نفس المكان.
		var mid := (_wp(sk, yr["arm"]) + _wp(sk, _y["L"]["arm"])) * 0.5
		if steady:
			if not _steady_had:
				_mid_frz = sk.global_transform.affine_inverse() * mid
			mid = sk.global_transform * _mid_frz
		# Crouch: the weapon hangs on the shoulders. If the animated shoulders stay higher than a crouched body can have them
		# (standing pose leaking through), the anchor is pulled down by the difference, so the weapon goes down WITH the player.
		# Self-correcting: when the crouch animation already lowers the shoulders enough, the drop stays 0.
		if body != null and is_instance_valid(body):
			var crouched := bool(body.get("_is_crouched"))
			var h_now: float = mid.y - body.global_position.y
			if not crouched and not bool(body.get("_rolling")):
				_stand_h = h_now if _stand_h <= 0.0 else lerpf(_stand_h, h_now, 0.05)
			var drop_goal := 0.0
			if crouched and _stand_h > 0.0:
				drop_goal = clampf(h_now - _stand_h * CROUCH_SHOULDER_RATIO, 0.0, 0.6)
			_crouch_drop = lerpf(_crouch_drop, drop_goal, 1.0 - exp(-12.0 * get_process_delta_time()))
			mid.y -= _crouch_drop
		shoulder_mid = mid
		var clear := 0.0
		if _slave != null and is_instance_valid(_slave) and _slave.is_inside_tree():
			clear = CharacterSkin.ik_value(_slave_skin(), "chest_clear", CHEST_CLEARANCE) # صدر SWAT أسمك: أبعد مؤخرة السلاح عنه وقت التصويب
		var b := aim_basis * Basis(Vector3.UP, PI) * rot_offset
		b = b.scaled(Vector3.ONE * k_now * scale_mul)
		var t_aim := Transform3D(b, mid + aim_basis * (pos_offset + Vector3(0.0, 0.0, -clear)) - b * local_anchor)
		var blend: float = 1.0 if gun_skel == null else clampf(aim_blend, 0.0, 1.0)
		if blend >= 0.999:
			rig.global_transform = t_aim
		else:
			var t_rest := _rest_transform(sk, inv, k_now * scale_mul, clear)
			var q: Quaternion = t_rest.basis.orthonormalized().get_rotation_quaternion().slerp(t_aim.basis.orthonormalized().get_rotation_quaternion(), blend)
			rig.global_transform = Transform3D(Basis(q).scaled(Vector3.ONE * k_now * scale_mul), t_rest.origin.lerp(t_aim.origin, blend))
		_keep_out(local_anchor)
		_body_block(sk, local_anchor)
	if master == null:
		_steady_had = steady
		_clear_hands_with_weapon(sk)
	if grip_mode and master == null:
		_fit_grip(sk)
	if master == null:
		_clear_head_shoulders(sk)
		_fit_reach(sk)   # last word on placement: both palms must be able to touch their grip points (no gun floating in the air)
	for s in ["R", "L"]:
		if grip_mode:
			_solve_grip(sk, _y[s], grip_hands[s], _l_pos if (s == "L" and _l_pos.is_finite()) else Vector3.INF)
		else:
			_solve_arm(sk, _y[s], _g[s], s == "L")
	if master == null and flash != null and flash.visible:
		flash.global_transform = muzzle_xf(flash_roll, flash_scale)   # only the main pass places the flash (the SWAT pass runs later and must not overwrite it)


## الفوهة الفعلية (من ميش M4): الاتجاه = محور -Z المحلي، المكان = أمام كاتم الوميض بسنتيمترين. roll/scale للوميض فقط.
func muzzle_xf(roll := 0.0, sc := 1.0) -> Transform3D:
	if grip_mode and rig != null:
		var rb := rig.global_transform.basis.orthonormalized()
		var fb := Basis.looking_at(rb * Vector3(0.0, 0.0, 1.0), rb * Vector3.UP) * Basis(Vector3(0.0, 0.0, 1.0), roll) * Basis.from_scale(Vector3.ONE * sc)
		return Transform3D(fb, rig.global_transform * grip_muzzle)
	if muzzle_local.is_finite() and rig != null and main_bone < 0:
		var rb2 := rig.global_transform.basis.orthonormalized()
		var fb2 := Basis.looking_at(rb2 * Vector3(0.0, 0.0, 1.0), rb2 * Vector3.UP) * Basis(Vector3(0.0, 0.0, 1.0), roll) * Basis.from_scale(Vector3.ONE * sc)
		var ml: Vector3 = muzzle_local
		# the Beretta's slide (and the whole gun) recoils in its Fire animation: the flash / bullet start must travel with it, not stay in the air
		if muzzle_follow != null and is_instance_valid(muzzle_follow) and muzzle_follow.is_inside_tree() and rig.is_inside_tree():
			ml += rig.global_transform.affine_inverse() * muzzle_follow.global_position - muzzle_follow_rest
		return Transform3D(fb2, rig.global_transform * ml)
	if gun_skel == null or main_bone < 0:
		return Transform3D(aim_basis.scaled(Vector3.ONE * sc), shoulder_mid + aim_basis * (pos_offset + Vector3(0.0, 0.0, -0.8)))
	var bp := gun_skel.get_bone_global_pose(main_bone)
	var gt := gun_skel.global_transform
	var muzzle_w: Vector3 = gt * (bp * MUZZLE_LOCAL)
	var butt_w: Vector3 = gt * (bp * BUTT_LOCAL)
	# barrel axis = the bone's Z axis, with its sign chosen so it always points from the stock to the muzzle (never backwards)
	var fwd: Vector3 = (gt.basis * bp.basis * Vector3(0.0, 0.0, 1.0)).normalized()
	if fwd.dot(muzzle_w - butt_w) < 0.0:
		fwd = -fwd
	var up: Vector3 = (gt.basis * bp.basis * Vector3(0.0, 1.0, 0.0)).normalized()
	if absf(fwd.dot(up)) > 0.98:
		up = Vector3.UP
	var fb := Basis.looking_at(fwd, up) * Basis(Vector3(0.0, 0.0, 1.0), roll) * Basis.from_scale(Vector3.ONE * sc)
	return Transform3D(fb, muzzle_w)


## LEFT_GRIP_BACK: تُقرَّب اليد اليسرى من المؤخرة على غطاء السلاح (م)، فلا تحتاج مداً فوق طاقة الذراع وتبقى ماسكة أثناء الحركة.
const LEFT_GRIP_BACK := 0.05


## Where a palm has to be so that it really touches the weapon (non-grip weapons: the model's own wrist bones).
func _nongrip_target(g: Dictionary, left: bool) -> Vector3:
	var tgt: Vector3 = _wp(gun_skel, g["hand"])
	if left and main_bone >= 0:
		var bw: Vector3 = gun_skel.global_transform * (gun_skel.get_bone_global_pose(main_bone) * BUTT_LOCAL)
		var back: Vector3 = bw - muzzle_xf().origin
		if back.length() > 0.01:
			tgt += back.normalized() * LEFT_GRIP_BACK
	return tgt


func _solve_arm(sk: Skeleton3D, y: Dictionary, g: Dictionary, left := false) -> void:
	_solve_arm_to(sk, y, _nongrip_target(g, left), _wp(gun_skel, g["fore"]), _hand_frame(gun_skel, g), g, [])


## Palm target of one side for the weapon in use (grip mode or model-bone mode).
func _grip_target(side: String) -> Vector3:
	if grip_mode:
		var p: Vector3 = grip_hands[side]["pos"]
		if side == "L" and _l_pos.is_finite():
			p = _l_pos
		return rig.global_transform * p
	return _nongrip_target(_g[side], side == "L")


## ===== Tube vs head / neck / shoulders (RPG, sniper) =====
## The launcher axis (butt end -> muzzle) must stay at least grip_clear[bone] metres away from these bone centres (= bone radius + tube radius), otherwise the
## tube sinks into the head or the shoulder (worst while running, when the weapon is frozen on the chest). The whole weapon is pushed out (smoothed).
## Set per weapon in RpgGrip.apply / SniperGrip.apply. Tune the numbers there: bigger = further from the body.
var grip_back := Vector3.ZERO      # butt end of the tube (model space)
var grip_clear: Dictionary = {}    # bone name ("Head", "Neck", "LeftShoulder", "RightShoulder") -> minimum axis distance (m)
var _clear_push := Vector3.ZERO


func _render_skeleton(sk: Skeleton3D) -> Skeleton3D:
	if _slave != null and is_instance_valid(_slave) and _slave.is_inside_tree() and not _slave._y.is_empty():
		var ss := _slave.get_skeleton()
		if ss != null:
			return ss
	return sk


func _clear_head_shoulders(sk: Skeleton3D) -> void:
	if not grip_mode or grip_clear.is_empty() or rig == null:
		_clear_push = _clear_push.lerp(Vector3.ZERO, 0.5)
		return
	var rs: Skeleton3D = _render_skeleton(sk)
	var gt := rig.global_transform
	var a: Vector3 = gt * grip_back
	var b: Vector3 = gt * grip_muzzle
	var pts := {}
	for nm in grip_clear:
		var bi := _find(rs, String(nm), true)
		if bi >= 0:
			pts[nm] = _wp(rs, bi)
	var shift := Vector3.ZERO
	for it in 3:
		for nm in pts:
			var pt: Vector3 = pts[nm]
			var cp: Vector3 = Geometry3D.get_closest_point_to_segment(pt, a + shift, b + shift)
			var d: float = pt.distance_to(cp)
			var want: float = float(grip_clear[nm])
			if d < want:
				var dir: Vector3 = (cp - pt) / d if d > 0.001 else Vector3.UP
				shift += dir * (want - d)
	_clear_push = _clear_push.lerp(shift.limit_length(0.25), 1.0 - exp(-18.0 * get_process_delta_time()))
	if _clear_push.length() > 0.0005:
		rig.global_position += _clear_push


## NO AIR GRIPPING (all weapons, every pose, every skin): the arms have a maximum reach (SWAT arms are ~30% shorter than Y Bot's, the pistol / carry poses
## were tuned for the long arms). If a palm target is further from its shoulder than the arm can reach, the WHOLE weapon is moved towards that shoulder
## by exactly the missing distance, so the palm always lands on the weapon. The right hand (trigger / grip) has the last word.
const REACH_SLACK := 0.012
func _fit_reach(sk: Skeleton3D) -> void:
	if rig == null or _y.is_empty() or (gun_skel == null and not grip_mode):
		return
	var asl: WeaponArmIK = _slave if (_slave != null and is_instance_valid(_slave) and _slave.is_inside_tree() and not _slave._y.is_empty()) else null
	var ask: Skeleton3D = asl.get_skeleton() if asl != null else sk
	var ys: Dictionary = asl._y if asl != null else _y
	if ask == null or ys.is_empty():
		return
	for side in ["R", "L", "R"]:
		var yy: Dictionary = ys[side]
		var shoulder: Vector3 = _wp(ask, yy["arm"])
		var reach: float
		if asl != null:
			reach = (asl.arm_len if asl.arm_len > 0.01 else arm_len * 0.7) * (STRETCH_MAX - 0.04)
		else:
			reach = arm_len
		reach -= REACH_SLACK
		var tgt: Vector3 = _grip_target(side)
		var d: float = tgt.distance_to(shoulder)
		if d > reach and reach > 0.05:
			rig.global_position += (shoulder - tgt) / d * (d - reach)


## Grip mode: hand target / elbow hint / palm frame / finger curls come from the data table (RpgGrip.gd), not from model bones.
var muzzle_follow: Node3D = null            # node whose animated movement the muzzle point follows (Beretta slide)
var muzzle_follow_rest := Vector3.ZERO      # its position in rig space at rest
var grip_err := [0.0, 0.0]   # [R, L] metres between each palm and the point of the weapon it should hold
var _l_pos := Vector3.INF   # left-hand grip point actually used (slid back along the weapon when the arm cannot reach)


## No air gripping: if the right hand cannot reach its grip the whole weapon is moved to the hand, and the left hand slides back along the weapon until it is within reach (still on the gun).
func _fit_grip(sk: Skeleton3D) -> void:
	var gt := rig.global_transform
	var yr: Dictionary = _y["R"]
	var yl: Dictionary = _y["L"]
	var r := _wp(sk, yr["arm"])
	var reach_r := (_wp(sk, yr["fore"]) - r).length() + (_wp(sk, yr["hand"]) - _wp(sk, yr["fore"])).length() - 0.02
	var tr: Vector3 = gt * (grip_hands["R"]["pos"] as Vector3)
	var ex := (tr - r).length() - reach_r
	if ex > 0.0:
		gt.origin += (r - tr).normalized() * ex
		rig.global_transform = gt
	var rl := _wp(sk, yl["arm"])
	var reach_l := (_wp(sk, yl["fore"]) - rl).length() + (_wp(sk, yl["hand"]) - _wp(sk, yl["fore"])).length() - 0.02
	var pl: Vector3 = grip_hands["L"]["pos"]
	var z := pl.z
	while z > 0.2 and (gt * Vector3(pl.x, pl.y, z) - rl).length() > reach_l:
		z -= 0.02
	_l_pos = Vector3(pl.x, pl.y, z)


func _solve_grip(sk: Skeleton3D, y: Dictionary, h: Dictionary, pos_override := Vector3.INF) -> void:
	var gt := rig.global_transform
	var fb: Basis = gt.basis.orthonormalized() * (h["frame"] as Basis)
	_solve_arm_to(sk, y, gt * (h["pos"] as Vector3 if not pos_override.is_finite() else pos_override), gt * (h["pole"] as Vector3), fb, {}, h["curl"])


## ===== Hand/elbow protection: the hands (and elbows) can never go inside the player's torso, whatever the weapon or animation =====
## Torso = ellipse around the hips->neck axis, facing taken from the shoulders (works with any model facing). Radii in metres.
## SWAT has a thicker chest, so its front radius is bigger. Increase HAND_* if a hand still sinks in; decrease if hands float off the body.
const HAND_PROTECT := true
const HAND_FRONT := 0.20
const HAND_FRONT_SWAT := 0.25
const HAND_BACK := 0.17
const HAND_SIDE := 0.27
const HAND_MARGIN := 0.03
const ELBOW_FRONT := 0.15
const ELBOW_BACK := 0.12
const ELBOW_SIDE := 0.19


func _push_out_of_torso(sk: Skeleton3D, p: Vector3, front: float, back: float, side: float, margin: float) -> Vector3:
	if not HAND_PROTECT or _y.is_empty():
		return p
	if _hips == -2:
		_hips = _find(sk, "Hips", true)
		_neck = _find(sk, "Neck", true)
	if _hips < 0 or _neck < 0:
		return p
	var hp := _wp(sk, _hips)
	var np := _wp(sk, _neck)
	if np.y - hp.y < 0.05 or p.y > np.y - 0.14 or p.y < hp.y - 0.05:
		return p   # above the shoulder line the arm root is allowed
	var right: Vector3 = _wp(sk, _y["R"]["arm"]) - _wp(sk, _y["L"]["arm"])
	right.y = 0.0
	if right.length() < 0.01:
		return p
	right = right.normalized()
	var fwd: Vector3 = Vector3.UP.cross(right).normalized()
	var c: Vector3 = hp.lerp(np, clampf(inverse_lerp(hp.y, np.y, p.y), 0.0, 1.0))
	var rel: Vector3 = p - c
	var f: float = rel.dot(fwd)
	var s_: float = rel.dot(right)
	var rf: float = (front if f >= 0.0 else back) + margin
	var rs: float = side + margin
	var n: float = sqrt((f / rf) * (f / rf) + (s_ / rs) * (s_ / rs))
	if n >= 1.0:
		return p
	if n < 0.001:
		f = rf
		s_ = 0.0
	else:
		f /= n
		s_ /= n
	return Vector3(c.x, p.y, c.z) + fwd * f + right * s_


var _hand_push := Vector3.ZERO


## Hands must stay ON the weapon, so when a gripping hand would sink into the torso the whole weapon is moved out (smoothed), not the hand.
func _clear_hands_with_weapon(sk: Skeleton3D) -> void:
	if rig == null or _y.is_empty():
		return
	var front: float = CharacterSkin.ik_value(_slave_skin(), "hand_front", HAND_FRONT_SWAT) if (_slave != null and is_instance_valid(_slave) and _slave.is_inside_tree()) else HAND_FRONT
	var best := Vector3.ZERO
	for s in ["R", "L"]:
		var tgt := Vector3.INF
		if grip_mode:
			if grip_hands.has(s):
				tgt = rig.global_transform * (grip_hands[s]["pos"] as Vector3)
		elif gun_skel != null and _g.has(s):
			tgt = _wp(gun_skel, _g[s]["hand"])
		if not tgt.is_finite():
			continue
		var d: Vector3 = _push_out_of_torso(sk, tgt, front, HAND_BACK, HAND_SIDE, HAND_MARGIN) - tgt
		if d.length() > best.length():
			best = d
	best = best.limit_length(0.2)
	_hand_push = _hand_push.lerp(best, 1.0 - exp(-18.0 * get_process_delta_time()))
	if _hand_push.length() > 0.0005:
		rig.global_position += _hand_push


func _solve_arm_to(sk: Skeleton3D, y: Dictionary, target: Vector3, pole: Vector3, fg: Basis, g: Dictionary, curl: Array) -> void:
	if master != null:
		_stretch_arm(sk, y, target)
	var ids: Array = [y["arm"], y["fore"], y["hand"]]
	var orig: Array = []
	for i in ids:
		orig.append(sk.get_bone_pose_rotation(i))
	var r := _wp(sk, y["arm"])
	var m := _wp(sk, y["fore"])
	var e := _wp(sk, y["hand"])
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
	var elbow := r + u * (l1 * ca) + pd * (l1 * sqrt(maxf(0.0, 1.0 - ca * ca)))
	_rotate_to(sk, y["arm"], m - r, elbow - r)
	m = _wp(sk, y["fore"])
	e = _wp(sk, y["hand"])
	_rotate_to(sk, y["fore"], e - m, (r + u * d) - m)
	# دوران الكف: نطابق إطار الكف مع إطار كف الموديل (بعد حل الذراع)
	var fy := _hand_frame(sk, y)
	var hand_b := _wb(sk, y["hand"])
	_set_wb(sk, y["hand"], fg * fy.inverse() * hand_b)
	if curl.is_empty():
		_curl_fingers(sk, y, g)
	else:
		_curl_table(sk, y, curl)
	grip_err[0 if y == _y.get("R") else 1] = (target - _wp(sk, y["hand"])).length()   # residual after the solve: how far the palm is from its grip point (diagnostics / test)
	for i in ids.size():
		sk.set_bone_pose_rotation(ids[i], (orig[i] as Quaternion).slerp(sk.get_bone_pose_rotation(ids[i]), weight))


## نفس زوايا انحناء أصابع الموديل تُطبَّق على أصابع Y Bot (حول محور عرض الكف).
func _curl_fingers(sk: Skeleton3D, y: Dictionary, g: Dictionary) -> void:
	var fy := _hand_frame(sk, y)
	var axis := fy.x
	var axis_g := _hand_frame(gun_skel, g).x
	for f in FINGERS:
		var gi: Array = g[f]
		var yi: Array = y[f]
		var prev_g := (_wp(gun_skel, gi[0]) - _wp(gun_skel, g["hand"])).normalized()
		for j in 3:
			var dg := (_tip(gun_skel, gi, j + 1) - _wp(gun_skel, gi[j])).normalized()
			var ang := prev_g.signed_angle_to(dg, axis_g)
			prev_g = dg
			# اتجاه المقطع السابق عند Y Bot بعد التحديث
			var pdir: Vector3 = (_wp(sk, yi[0]) - _wp(sk, y["hand"])).normalized() if j == 0 else (_wp(sk, yi[j]) - _wp(sk, yi[j - 1])).normalized()
			var cur := (_tip(sk, yi, j + 1) - _wp(sk, yi[j])).normalized()
			var delta := pdir.signed_angle_to(cur, axis)
			_set_wb(sk, yi[j], Basis(axis, ang - delta) * _wb(sk, yi[j]))


## Same as _curl_fingers, but the joint angles (radians, 4 fingers x 3 joints) come from a table.
func _curl_table(sk: Skeleton3D, y: Dictionary, curl: Array) -> void:
	var axis := _hand_frame(sk, y).x
	for fi in FINGERS.size():
		var yi: Array = y[FINGERS[fi]]
		for j in 3:
			var pdir: Vector3 = (_wp(sk, yi[0]) - _wp(sk, y["hand"])).normalized() if j == 0 else (_wp(sk, yi[j]) - _wp(sk, yi[j - 1])).normalized()
			var cur := (_tip(sk, yi, j + 1) - _wp(sk, yi[j])).normalized()
			var delta := pdir.signed_angle_to(cur, axis)
			_set_wb(sk, yi[j], Basis(axis, float(curl[fi][j]) - delta) * _wb(sk, yi[j]))
