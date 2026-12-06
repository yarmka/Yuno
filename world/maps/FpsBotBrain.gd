extends RefCounted
class_name FpsBotBrain
## القسم 8: سلوك الروبوت فوق الحركة (القسم 7) والإدراك (FpsBotSense):
##   ROAM        يتجول بالماب (مشي/جري) مثل لاعب يدوّر على عدو.
##   INVESTIGATE سمع شي (طلقة/خطوات): يروح للمصدر وهو يلتفت له، ثم يتفحص المكان.
##   ENGAGE      شاف عدو: يلتفت له بوضع الاستهداف (أنميشن strafe) ويقترب لمدى معقول.
##               القسم 9 (القتال) يستلم هنا: external_combat = true يوقف حركة ENGAGE الافتراضية (يبقى الإدراك شغال).
##   CHASE       فقد العدو: يروح لآخر مكان شافه فيه + تقدير اتجاه حركته.
##   SEARCH      يزور نقاط حول آخر مكان معروف ويلف ينظر حواليه، لين تنتهي الذاكرة، ثم يرجع ROAM.
## إشارة state_changed(old, new) للقسم 9 ولأي واجهة تتبع الحالة.

signal state_changed(old_state: StringName, new_state: StringName)

const ROAM: StringName = &"roam"
const INVESTIGATE: StringName = &"investigate"
const ENGAGE: StringName = &"engage"
const CHASE: StringName = &"chase"
const SEARCH: StringName = &"search"

const THINK_EVERY: float = 0.15
const ENGAGE_RANGE: float = 14.0      # يقترب من العدو لين هذي المسافة (الافتراضي، قبل القتال الحقيقي)
const SEARCH_POINTS: int = 4

var bot: Node3D = null
var enabled: bool = true
var external_combat: bool = true      # القسم 9: FpsBotCombat يتولى الحركة بالمواجهة (false = سلوك الاقتراب البسيط)
var state: StringName = ROAM
var target: Node = null               # الهدف الحالي بوضع ENGAGE

var _t: float = 0.0
var _state_t: float = 0.0
var _scan_phase: float = 0.0
var _focus: Vector3 = Vector3.ZERO    # مركز البحث / آخر مكان معروف
var _search_left: int = 0
var _waiting: float = 0.0             # وقوف وتلفّت عند نقطة
var _has_goal: bool = false
var _hit_handled: float = -100.0      # آخر ضربة تعاملنا معها (sense.hit_t)


func _init(p_bot: Node3D) -> void:
	bot = p_bot


func reset() -> void:
	state = ROAM
	target = null
	_state_t = 0.0
	_waiting = 0.0
	_has_goal = false
	_search_left = 0
	if bot != null and bot.get("move") != null:
		bot.move.clear_look()


func tick(delta: float) -> void:
	if not enabled or bot == null or not bot.alive:
		return
	_state_t += delta
	if _waiting > 0.0:
		_waiting -= delta
		if _waiting > 0.0:
			_scan_look(delta)
		elif state != ENGAGE and bot.get("move") != null:
			bot.move.clear_look()   # خلّص التلفّت: يرجع الجسم يتجه مع الحركة
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.05 if state == ENGAGE else THINK_EVERY
	_think()


func _sense() -> FpsBotSense:
	return bot.get("sense")


func _move() -> FpsBotMove:
	return bot.get("move")


func _set_state(s: StringName) -> void:
	if s == state:
		return
	var old := state
	state = s
	_state_t = 0.0
	_waiting = 0.0
	_has_goal = false
	state_changed.emit(old, s)


func _think() -> void:
	var sense: FpsBotSense = _sense()
	var mv: FpsBotMove = _move()
	if sense == null or mv == null:
		return

	# 1) شاف عدو: دايماً أولوية
	var t: Node = sense.best_target()
	if t != null:
		target = t
		if state != ENGAGE:
			_set_state(ENGAGE)
		_engage(sense, mv)
		return
	if state == ENGAGE:
		# فقد الهدف: يلاحق آخر مكان
		target = null
		mv.clear_look()
		var mem: Dictionary = sense.freshest_memory()
		if mem.is_empty():
			_set_state(ROAM)
		else:
			_begin_chase(mem, mv)
		return

	# 1ب) انضرب من عدو ما يشوفه: يلتفت له ويروح باتجاهه بسرعة (بدل ما يوقف وينضرب)، والإدراك يعرفه فوراً لما يدخل نظره
	if sense.hit_t > _hit_handled and state != ENGAGE:
		_hit_handled = sense.hit_t
		var att: Node = sense.hit_by
		if att != null and is_instance_valid(att) and att is Node3D and not (att.has_method("is_dead") and bool(att.call("is_dead"))):
			var ap: Vector3 = (att as Node3D).global_position
			var from: Vector3 = bot.global_position
			mv.set_look(atan2(-(ap.x - from.x), -(ap.z - from.z)), true)
			_set_state(CHASE)
			_focus = ap
			mv.go_to(_ground(ap, mv), &"sprint")
			_has_goal = true
			return

	# 2) سمع / عنده ذاكرة (وهو مو ملاحق شي)
	var m: Dictionary = sense.freshest_memory()
	if not m.is_empty() and (state == ROAM or (state == INVESTIGATE and _is_newer(m))):
		if String(m["kind"]) == "seen":
			_begin_chase(m, mv)
		else:
			_begin_investigate(m, mv)
		return

	match state:
		ROAM:
			_roam(mv)
		INVESTIGATE:
			_investigate(mv, sense)
		CHASE:
			_chase(mv, sense)
		SEARCH:
			_search(mv, sense)


func _is_newer(m: Dictionary) -> bool:
	return float(m["age"]) < _state_t - 0.2


# ---------------------------------------------------------------- ROAM

func _roam(mv: FpsBotMove) -> void:
	if _waiting > 0.0:
		return
	if mv.has_goal:
		return
	if _has_goal:
		# وصل: وقفة قصيرة وتلفّت ثم نقطة جديدة
		_has_goal = false
		_waiting = randf_range(0.4, 1.4)
		return
	var p: Variant = null
	var anchor: Variant = _squad_anchor()
	if anchor != null:
		# زميل اللاعب: يتجول قريب منه (يدعمه ويغطي ظهره) بدل ما يروح بعيد لحاله؛ لو انفصل عنه يرجع له بسرعة
		var far: bool = bot.global_position.distance_to(anchor as Vector3) > 22.0
		p = mv.random_point_near(anchor as Vector3, 2.5 if far else 3.0, 8.0 if far else 12.0)
		if p != null:
			mv.go_to(p, &"sprint" if far else (&"run" if randf() < 0.7 else &"walk"))
			_has_goal = true
		return
	p = mv.random_point_near(bot.global_position, 10.0, 28.0)
	if p != null:
		mv.go_to(p, &"run" if randf() < 0.75 else &"walk")
		_has_goal = true


## موضع اللاعب المحلي لو هذا الروبوت من فريقه (زميل) واللاعب حي، وإلا null.
func _squad_anchor() -> Variant:
	var lt: String = FpsBotSense.local_team
	if lt == "" or String(bot.get("team")) != lt:
		return null
	var pl: Node = bot.get_tree().get_first_node_in_group("player")
	if pl == null or not (pl is Node3D) or bool(pl.get("is_puppet")):
		return null
	if pl.has_method("is_dead") and bool(pl.call("is_dead")):
		return null
	return (pl as Node3D).global_position


# ---------------------------------------------------------------- INVESTIGATE

func _begin_investigate(m: Dictionary, mv: FpsBotMove) -> void:
	_set_state(INVESTIGATE)
	_focus = m["pos"]
	var kind: String = String(m["kind"])
	mv.go_to(_ground(_focus, mv), &"walk" if kind == "step" else &"run")
	_has_goal = true
	_search_left = 2


func _investigate(mv: FpsBotMove, sense: FpsBotSense) -> void:
	if mv.has_goal:
		# وهو رايح: يلتفت للمصدر (بدون strafe: وجهه باتجاه الحركة غالباً)
		return
	if _waiting > 0.0:
		return
	if _has_goal:
		_has_goal = false
		_waiting = 1.2
		return
	_to_search(mv)


# ---------------------------------------------------------------- CHASE

func _begin_chase(m: Dictionary, mv: FpsBotMove) -> void:
	_set_state(CHASE)
	var vel: Vector3 = m["vel"]
	var age: float = minf(float(m["age"]), 1.5)
	_focus = (m["pos"] as Vector3) + vel * age        # وين يتوقع إنه رايح
	mv.go_to(_ground(_focus, mv), &"sprint" if age < 1.0 else &"run")
	_has_goal = true


func _chase(mv: FpsBotMove, sense: FpsBotSense) -> void:
	if mv.has_goal:
		return
	_to_search(mv)


# ---------------------------------------------------------------- SEARCH

func _to_search(mv: FpsBotMove) -> void:
	_set_state(SEARCH)
	_search_left = SEARCH_POINTS
	_waiting = 1.0     # يلف وينظر عند آخر مكان
	_has_goal = false


func _search(mv: FpsBotMove, sense: FpsBotSense) -> void:
	if mv.has_goal or _waiting > 0.0:
		return
	if _has_goal:
		# وصل لنقطة البحث: وقفة تلفّت
		_has_goal = false
		_waiting = 1.3
		return
	# الذاكرة انتهت أو خلّص النقاط؟ نمسح ما عرفه ونرجع نتجول
	if sense.freshest_memory().is_empty() or _search_left <= 0:
		sense.clear_memory()
		mv.clear_look()
		_set_state(ROAM)
		return
	_search_left -= 1
	var p: Variant = mv.random_point_near(_focus, 3.0, 9.0)
	if p != null:
		mv.go_to(p, &"walk")
		_has_goal = true


# ---------------------------------------------------------------- ENGAGE (افتراضي، قبل القتال الحقيقي)

func _engage(sense: FpsBotSense, mv: FpsBotMove) -> void:
	if target == null or not is_instance_valid(target):
		return
	var r: Dictionary = sense.rec_of(target)
	if r.is_empty():
		return
	var aim: Vector3 = r["aim_pos"]
	var from: Vector3 = bot.eye()
	# التفات سلس للهدف بوضع الاستهداف
	mv.set_look(atan2(-(aim.x - from.x), -(aim.z - from.z)), true)
	var horiz: float = Vector2(aim.x - from.x, aim.z - from.z).length()
	bot.set("pitch", clampf(atan2(aim.y - from.y, maxf(horiz, 0.01)), -1.2, 1.2))
	if external_combat:
		return
	if horiz > ENGAGE_RANGE:
		mv.go_to(_ground(r["last_pos"], mv), &"run")
	else:
		mv.stop()


# ---------------------------------------------------------------- مساعدات

## نقطة على الأرض (لو الشعاع ما لقى أرض يرجّع النقطة نفسها).
func _ground(p: Vector3, mv: FpsBotMove) -> Vector3:
	var gy: float = mv.ground_y_at(p)
	if is_nan(gy):
		return p
	return Vector3(p.x, gy, p.z)


## تلفّت أثناء الوقوف (لف يمين/يسار حول اتجاهه الحالي).
func _scan_look(delta: float) -> void:
	var mv: FpsBotMove = _move()
	if mv == null or mv.has_goal:
		return
	_scan_phase += delta * 2.2
	mv.set_look(mv.facing + cos(_scan_phase) * 2.0 * delta, false)   # يتأرجح ~±55° حول اتجاهه
