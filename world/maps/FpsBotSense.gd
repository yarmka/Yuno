extends RefCounted
class_name FpsBotSense
## القسم 8: إدراك روبوت الـFPS (يملكه FpsBot ويستدعي tick كل إطار فيزياء).
##
## الرؤية:  مجال (زاوية fov + مدى view_range) + خط نظر بأشعة لـ3 نقاط من الجسم (رأس/صدر/ركبة).
##          ما "يلاحظ" العدو فوراً: يحتاج زمن تعرّف يطول مع المسافة (spot_scale يضبطه المستوى).
##          فيه وعي قريب (near_range) يحس بالعدو القريب حتى لو من وراه، إذا في خط نظر.
## السمع:   الطلقات (FpsBotSense.report_noise من WeaponController) والخطوات (تُحسب من سرعة العدو:
##          الجري يُسمع أبعد من المشي، والوقوف/الجلوس صامت). الحيطان تقلّل المدى، والموقع المسموع فيه هامش خطأ يكبر مع المسافة.
## الذاكرة: لكل عدو: آخر موقع شافه فيه + اتجاه حركته + آخر صوت سمعه، وتبقى memory_time ثانية.
##
## الاستعلام (للقسم 9):
##   sense.best_target() -> Node   أقرب عدو ظاهر ومتعرَّف عليه (أو null)
##   sense.rec_of(node)  -> Dictionary  فيه aim_pos (أفضل نقطة تصويب ظاهرة)، dist، visible...
##   sense.freshest_memory() -> Dictionary  أحدث معلومة عن عدو غير ظاهر (فاضية لو ما في)
## الإشارات: enemy_spotted(node), enemy_lost(node), heard(pos, kind, source)

signal enemy_spotted(node: Node)
signal enemy_lost(node: Node)
signal heard(pos: Vector3, kind: String, source: Node)

const MASK_WORLD: int = 1
const SCAN_EVERY: float = 0.1
const HEAD_H: float = 1.55
const CHEST_H: float = 1.15
const KNEE_H: float = 0.5

## فريق اللاعب المحلي (يضبطه القسم 10): "" = اللاعب عدو لكل الروبوتات.
static var local_team: String = ""

var bot: Node3D = null

# مستوى الإدراك (apply_level)
var fov_deg: float = 110.0
var view_range: float = 55.0
var near_range: float = 2.5
var hearing_mul: float = 1.0
var spot_scale: float = 1.0
var memory_time: float = 20.0

## آخر من ضربني: يلتفت له فوراً ويشوفه بدون تأخير التعرّف (وإلا يوقف ويقعد ينضرب لين يلاحظه).
const HIT_AWARE_TIME: float = 3.0
var hit_t: float = -100.0
var hit_by: Node = null

var records: Dictionary = {}     # instance_id -> Dictionary
var _scan_t: float = 0.0
var _current: Node = null        # الهدف الحالي (ثبات: ما يقفز بين هدفين قريبين)


func _init(p_bot: Node3D) -> void:
	bot = p_bot


## مستوى: 0 سهل، 1 متوسط، 2 صعب.
func apply_level(level: int) -> void:
	match level:
		0:
			fov_deg = 90.0
			view_range = 35.0
			hearing_mul = 0.6
			spot_scale = 1.8
			memory_time = 10.0
		2:
			fov_deg = 130.0
			view_range = 75.0
			hearing_mul = 1.4
			spot_scale = 0.5
			memory_time = 40.0
		_:
			fov_deg = 110.0
			view_range = 55.0
			hearing_mul = 1.0
			spot_scale = 1.0
			memory_time = 20.0


# ------------------------------------------------------------------ ضجيج (ثابت: يُستدعى من الأسلحة)

## مدى سماع طلقة السلاح بالمتر (الماب صغير ~120م).
static func weapon_radius(weapon_id: String) -> float:
	match weapon_id:
		"sniper":
			return 80.0
		"pistol":
			return 32.0
		"uzi":
			return 42.0
		"shotgun", "akm":
			return 58.0
	return 55.0   # m4 وغيره


## src = جسم اللاعب (Player) اللي سوّى الصوت. يوصل لكل الروبوتات الحيّة.
static func report_noise(src: Node, pos: Vector3, kind: String, radius: float) -> void:
	if src == null or not src.is_inside_tree():
		return
	src.get_tree().call_group("fps_bot", "hear_noise", pos, kind, radius, src)


# ------------------------------------------------------------------ الدورة

func tick(delta: float) -> void:
	if bot == null or not bot.alive:
		return
	_scan_t -= delta
	if _scan_t > 0.0:
		return
	_scan_t = SCAN_EVERY
	_scan(SCAN_EVERY)


func clear() -> void:
	records.clear()
	_current = null
	hit_by = null
	hit_t = -100.0


func _scan(dt: float) -> void:
	var now: float = _now()
	var eye: Vector3 = bot.eye()
	var fwd := Vector3(-sin(float(bot.facing)), 0.0, -cos(float(bot.facing)))
	var half_fov: float = deg_to_rad(fov_deg * 0.5)
	var enemies: Array = _enemy_nodes()
	# نظّف سجلات أعداء ماتوا / اختفوا
	for id in records.keys():
		var rn: Node = (records[id] as Dictionary)["node"]
		if rn == null or not is_instance_valid(rn) or not enemies.has(rn):
			records.erase(id)
	for n in enemies:
		var r: Dictionary = _rec(n)
		var feet: Vector3 = (n as Node3D).global_position
		# سرعة العدو من فرق الموضع
		var prev_t: float = float(r["prev_t"])
		if prev_t > 0.0 and now > prev_t:
			var v: Vector3 = (feet - (r["prev_pos"] as Vector3)) / (now - prev_t)
			v.y = 0.0
			r["vel"] = (r["vel"] as Vector3).lerp(v, 0.5)
		r["prev_pos"] = feet
		r["prev_t"] = now
		var chest: Vector3 = feet + Vector3.UP * CHEST_H
		var flat := Vector3(chest.x - eye.x, 0.0, chest.z - eye.z)
		var d: float = flat.length()
		r["dist"] = d

		var in_view: bool = false
		var aim_pos: Vector3 = chest
		var hit_me: bool = n == hit_by and now - hit_t < HIT_AWARE_TIME   # ضربني قبل شوي: يحس فيه حتى لو من ورا
		if d <= view_range:
			var in_fov: bool = d < 0.01 or fwd.angle_to(flat) <= half_fov
			if in_fov or d <= near_range or hit_me:
				var res: Array = _los(eye, n, feet)
				in_view = bool(res[0])
				aim_pos = res[1]
		r["in_view"] = in_view
		var was_spotted: bool = bool(r["spotted"])
		if in_view:
			var delay: float = 0.02 if hit_me else _spot_delay(d, (r["vel"] as Vector3).length()) * spot_scale
			r["aware"] = minf(1.0, float(r["aware"]) + dt / maxf(delay, 0.02))
			if float(r["aware"]) >= 1.0:
				r["spotted"] = true
				r["aim_pos"] = aim_pos
				r["last_pos"] = feet
				r["last_vel"] = r["vel"]
				r["last_seen_t"] = now
				if not was_spotted:
					enemy_spotted.emit(n)
		else:
			r["aware"] = maxf(0.0, float(r["aware"]) - dt * 0.6)
			if was_spotted:
				r["spotted"] = false
				enemy_lost.emit(n)
		# خطوات
		if not in_view:
			_hear_footsteps(n, r, feet, d, now)

	# ثبات الهدف
	if _current != null and (not is_instance_valid(_current) or not bool(_rec_or_empty(_current).get("spotted", false))):
		_current = null


func _spot_delay(d: float, speed: float) -> float:
	var t: float = lerpf(0.10, 0.50, clampf(d / maxf(view_range, 1.0), 0.0, 1.0))
	if speed > 4.0:
		t *= 0.8     # الحركة السريعة تلفت النظر
	elif speed < 0.4:
		t *= 1.25    # الواقف يصعب ملاحظته
	return t


## خط نظر: [visible: bool, أفضل نقطة تصويب]. الأشعة تتجاهل جسم الهدف نفسه (لاعب بكبسولة على طبقة 1).
func _los(eye: Vector3, n: Node, feet: Vector3) -> Array:
	var space := bot.get_world_3d().direct_space_state
	var ex: Array[RID] = []
	if n is CollisionObject3D:
		ex.append((n as CollisionObject3D).get_rid())
	for h in [HEAD_H, CHEST_H, KNEE_H]:
		var p: Vector3 = feet + Vector3.UP * float(h)
		var q := PhysicsRayQueryParameters3D.create(eye, p, MASK_WORLD)
		q.exclude = ex
		if space.intersect_ray(q).is_empty():
			return [true, p]
	return [false, feet + Vector3.UP * CHEST_H]


func _occluded(from: Vector3, to: Vector3, src: Node) -> bool:
	var space := bot.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to, MASK_WORLD)
	if src is CollisionObject3D:
		q.exclude = [(src as CollisionObject3D).get_rid()]
	return not space.intersect_ray(q).is_empty()


# ------------------------------------------------------------------ السمع

## يستدعيها FpsBot.hear_noise (طلقة من لاعب أو روبوت).
func hear(pos: Vector3, kind: String, radius: float, source: Node) -> void:
	if bot == null or not bot.alive or source == null:
		return
	var n: Node = _canon(source)
	if n == bot or not _is_enemy(n):
		return
	var eye: Vector3 = bot.eye()
	var d: float = eye.distance_to(pos)
	var eff: float = radius * hearing_mul
	if d > eff:
		return
	if d > 6.0 and _occluded(eye, pos + Vector3.UP * 1.2, source):
		if d > eff * 0.65:
			return   # الحيطان تكتم الصوت
	_register_heard(n, pos, kind, d, 0.10)


## انضرب من مصدر (رصاصة): يعرف مكانه تقريباً حتى لو ما شافه. source = WeaponController أو روبوت أو لاعب.
func alert(source: Node) -> void:
	if bot == null or not bot.alive or source == null or not is_instance_valid(source):
		return
	var s: Node = source
	var pl = s.get("player") if s.has_method("puppet_fire") else null
	if pl is Node:
		s = pl
	var n: Node = _canon(s)
	if n == bot or not (n is Node3D) or not _is_enemy(n):
		return
	hit_by = n
	hit_t = _now()
	_register_heard(n, (n as Node3D).global_position, "hit", 0.0, 0.0)


func _hear_footsteps(n: Node, r: Dictionary, feet: Vector3, d: float, now: float) -> void:
	var speed: float = (r["vel"] as Vector3).length()
	var radius: float = 0.0
	if speed > 3.6:
		radius = 16.0       # جري سريع
	elif speed > 2.0:
		radius = 10.0
	elif speed > 1.0:
		radius = 5.0        # مشي
	if radius <= 0.0:
		return
	radius *= hearing_mul
	if d > radius or now - float(r["heard_t"]) < 0.45:
		return
	if d > 5.0 and _occluded(bot.eye(), feet + Vector3.UP * 0.2, n):
		if d > radius * 0.65:
			return
	_register_heard(n, feet, "step", d, 0.08)


func _register_heard(n: Node, pos: Vector3, kind: String, d: float, err_per_m: float) -> void:
	var r: Dictionary = _rec(n)
	var err: float = 0.5 + d * err_per_m           # هامش خطأ في تحديد المصدر يكبر مع المسافة
	var a: float = randf() * TAU
	var p: Vector3 = pos + Vector3(cos(a), 0.0, sin(a)) * randf() * err
	r["heard_pos"] = p
	r["heard_kind"] = kind
	r["heard_t"] = _now()
	heard.emit(p, kind, n)


# ------------------------------------------------------------------ استعلام

## أقرب عدو ظاهر ومتعرَّف عليه (يثبت على هدفه الحالي ما دام ظاهر).
func best_target() -> Node:
	if _current != null and is_instance_valid(_current):
		var cr: Dictionary = _rec_or_empty(_current)
		if bool(cr.get("spotted", false)) and bool(cr.get("in_view", false)):
			return _current
	var best: Node = null
	var best_d: float = INF
	for id in records:
		var r: Dictionary = records[id]
		if bool(r["spotted"]) and bool(r["in_view"]) and float(r["dist"]) < best_d:
			best_d = float(r["dist"])
			best = r["node"]
	_current = best
	return best


func visible_targets() -> Array:
	var out: Array = []
	for id in records:
		var r: Dictionary = records[id]
		if bool(r["spotted"]) and bool(r["in_view"]):
			out.append(r["node"])
	return out


func rec_of(n: Node) -> Dictionary:
	return _rec_or_empty(n)


## أحدث معلومة (شوفة أو صوت) عن عدو غير ظاهر حالياً وما انتهت صلاحيتها. فاضية لو ما في.
## {node, pos (أفضل تخمين), kind: "seen"/"step"/"shot"..., age, vel}
func freshest_memory() -> Dictionary:
	var now: float = _now()
	var best: Dictionary = {}
	var best_age: float = INF
	for id in records:
		var r: Dictionary = records[id]
		if bool(r["in_view"]) and bool(r["spotted"]):
			continue
		var seen_age: float = now - float(r["last_seen_t"]) if float(r["last_seen_t"]) > 0.0 else INF
		var heard_age: float = now - float(r["heard_t"]) if float(r["heard_t"]) > 0.0 else INF
		var age: float = minf(seen_age, heard_age)
		if age > memory_time or age >= best_age:
			continue
		best_age = age
		if seen_age <= heard_age:
			best = {"node": r["node"], "pos": r["last_pos"], "kind": "seen", "age": seen_age, "vel": r["last_vel"]}
		else:
			best = {"node": r["node"], "pos": r["heard_pos"], "kind": r["heard_kind"], "age": heard_age, "vel": Vector3.ZERO}
	return best


## يمسح الذاكرة (الشوفات والأصوات) بدون سجلات الحالة الحالية: بعد ما يخلّص بحثه.
func clear_memory() -> void:
	for id in records:
		var r: Dictionary = records[id]
		r["last_seen_t"] = -1.0
		r["heard_t"] = -1.0


func forget(n: Node) -> void:
	records.erase(n.get_instance_id())


# ------------------------------------------------------------------ مساعدات

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _rec(n: Node) -> Dictionary:
	var id: int = n.get_instance_id()
	if not records.has(id):
		records[id] = {
			"node": n, "in_view": false, "spotted": false, "aware": 0.0, "dist": INF,
			"aim_pos": Vector3.ZERO, "last_pos": Vector3.ZERO, "last_vel": Vector3.ZERO, "last_seen_t": -1.0,
			"heard_pos": Vector3.ZERO, "heard_kind": "", "heard_t": -1.0,
			"vel": Vector3.ZERO, "prev_pos": Vector3.ZERO, "prev_t": -1.0,
		}
	return records[id]


func _rec_or_empty(n: Node) -> Dictionary:
	return records.get(n.get_instance_id(), {})


## جسم الروبوت (Player بوضع puppet) يتحول للروبوت نفسه.
func _canon(n: Node) -> Node:
	if n != null and n.has_meta("fps_bot"):
		var p: Node = n.get_parent()
		if p != null:
			return p
	return n


func _team_of(n: Node) -> String:
	if n.has_meta("peer_id"):   # لاعب حقيقي بعيد (مباراة الروم): فريقه من جدول الهوست
		var lan: Node = bot.get_tree().get_first_node_in_group("lan_net")
		if lan != null:
			return String((lan.get("_teams") as Dictionary).get(int(n.get_meta("peer_id")), ""))
		return ""
	if n.is_in_group("fps_bot"):
		return String(n.get("team"))
	if n.is_in_group("player"):
		return local_team
	return ""


func _is_enemy(n: Node) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	var t: String = _team_of(n)
	var mine: String = String(bot.get("team"))
	return t == "" or mine == "" or t != mine


## كل الأعداء الأحياء: الروبوتات بالفريق الثاني + اللاعب المحلي (لو مو مشاهد/ميت وفريقه مختلف).
func _enemy_nodes() -> Array:
	var out: Array = []
	var tree: SceneTree = bot.get_tree()
	for n in tree.get_nodes_in_group("fps_bot"):
		if n != bot and n is Node3D and bool(n.get("alive")) and _is_enemy(n):
			out.append(n)
	for n in tree.get_nodes_in_group("player"):
		if not (n is Node3D) or bool(n.get("is_puppet")):
			continue
		if n.has_method("is_dead") and bool(n.call("is_dead")):
			continue
		if n.has_meta("_spec_layer") or not (n as Node3D).visible:
			continue   # لاعب مشاهد
		if _is_enemy(n):
			out.append(n)
	var lan_n: Node = tree.get_first_node_in_group("lan_net")   # مباراة الروم: اللاعبون الحقيقيون الباقون أعداء محتملون
	if lan_n != null and lan_n.get("room_bots") != null:
		var avs: Dictionary = lan_n.get("_avatars")
		var tms: Dictionary = lan_n.get("_teams")
		for pid in avs:
			var av = avs[pid]
			if int(pid) <= 0 or av == null or not is_instance_valid(av) or not (av is Node3D) or not tms.has(pid):
				continue
			if bool(av.get("puppet_dead")) or bool(av.get_meta("fps_hidden", false)):
				continue
			if _is_enemy(av):
				out.append(av)
	return out
