extends RefCounted
class_name FpsBotMove
## القسم 7: حركة وملاحة روبوت الـFPS (يملكه FpsBot ويستدعي tick كل إطار فيزياء).
##
## - لو في navmesh فعّال بالعالم (NavigationServer3D) يمشي على المسار، وإلا يستعمل "حركة ذكية بالأشعة":
##   مروحة أشعة/shape-cast أمامه تختار أفضل اتجاه حر، وفحص حواف، وقفز فوق العوائق المنخفضة، وكشف تعلّق وتفادٍ.
## - الجسم بدون capsule: الاصطدام بالعالم (طبقة 1) عن طريق cast_motion لكبسولة مرفوعة STEP_H
##   (فالدرجات والحواف الواطية تُمشى بدون قفز، وأي شي أعلى من كذا يحتاج قفز).
## - الأنميشن: نفس Player حرفياً. المشي/الجري/السترايف عبر FpsBot.set_motion، والقفز (jump / run_jump)
##   والسقوط (fall_loop) والهبوط (land) عبر FpsBot.set_air_anim بنفس أزمنة Player (JUMP_CLIP_AIR_TIME).
##
## الاستعمال من قسم الذكاء/القتال:
##   bot.go_to(pos, &"run")  /  bot.stop_moving()  /  bot.set_look(yaw, true)  /  bot.clear_look()  /  bot.jump()
##   الإشارات: arrived, stuck

signal arrived
signal stuck

const MASK_WORLD: int = 1
const RADIUS: float = 0.36
const BODY_H: float = 1.8
const STEP_H: float = 0.45          # نفس Player.STEP_UP_HEIGHT: أقل منه يمشي عليه بدون قفز
const MAX_JUMP_H: float = 0.78      # أقصى ارتفاع يقدر يقفزه: v^2 / (2g) = 0.81
const GRAVITY: float = 18.0         # نفس Player.gravity
const JUMP_V: float = 5.4           # نفس Player.jump_velocity
const JUMP_CLIP_AIR_TIME: Dictionary = {"jump": 0.71, "run_jump": 0.60}   # نفس Player.JUMP_CLIP_AIR_TIME
const ACCEL: float = 14.0
const FEELER_LEN: float = 1.5
const ARRIVE_DIST: float = 0.45
const GROUND_UP: float = 1.0
const GROUND_DOWN: float = 4.0
const MAX_DROP_WALK: float = 1.3    # بالأشعة ما يمشي من حافة أعلى من كذا
const THINK_EVERY: float = 0.1
const FEELERS: Array[float] = [0.0, 0.44, -0.44, 0.87, -0.87, 1.4, -1.4, 2.0, -2.0]
const MAP_LIMIT: float = 56.0       # يبقى داخل حدود الماب
const GridS = preload("res://world/maps/FpsBotGrid.gd")   # شبكة المسارات (لما ما في navmesh)

var bot: Node3D = null
var turn_mul: float = 1.0           # سرعة الالتفات (القتال: الصعب أسرع)
var wander_enabled: bool = false    # للتجربة: يتجول عشوائياً لما ما يكون عنده هدف

# الهدف
var has_goal: bool = false
var goal: Vector3 = Vector3.ZERO
var speed_mode: StringName = &"run"
var look_active: bool = false
var look_yaw: float = 0.0
var look_aim: bool = false

# الحالة
var vel_h: Vector3 = Vector3.ZERO
var vy: float = 0.0
var grounded: bool = true
var facing: float = 0.0

var _space: PhysicsDirectSpaceState3D = null
var _shape: CapsuleShape3D = null
var _query: PhysicsShapeQueryParameters3D = null
var _desired: Vector3 = Vector3.ZERO
var _think_t: float = 0.0
var _last_side: float = 0.0
var _jump_cd: float = 0.0
var _air_t: float = 0.0
var _air_kind: StringName = &""
var _peak_y: float = 0.0
var _land_t: float = 0.0
var _path: PackedVector3Array = PackedVector3Array()
var _path_i: int = 0
var _path_goal: Vector3 = Vector3.INF   # الهدف اللي انحسب له _path (شبكة المسارات)
var _goal_unreachable: bool = false     # وصل لآخر نقطة بالمسار والهدف نفسه بعيد (داخل جدار مثلاً)
var _path_t: float = 0.0
var _use_nav: bool = false
var _nav_check_t: float = 0.0
var _hist: Array[Vector3] = []
var _hist_t: float = 0.0
var _stuck_n: int = 0
var _detour_t: float = 0.0
var _detour_dir: Vector3 = Vector3.ZERO
var _prev_pos: Vector3 = Vector3.ZERO
var _real_v: Vector3 = Vector3.ZERO


func _init(p_bot: Node3D) -> void:
	bot = p_bot
	_shape = CapsuleShape3D.new()
	_shape.radius = RADIUS
	_shape.height = BODY_H - STEP_H
	_query = PhysicsShapeQueryParameters3D.new()
	_query.shape = _shape
	_query.collision_mask = MASK_WORLD
	_query.margin = 0.01


# ------------------------------------------------------------------ API

func go_to(pos: Vector3, mode: StringName = &"run") -> void:
	if not has_goal or goal.distance_to(pos) > 0.8:
		_path_t = 0.0   # هدف جديد: أعد حساب المسار
	goal = pos
	has_goal = true
	speed_mode = mode


func stop() -> void:
	has_goal = false
	_path = PackedVector3Array()
	_desired = Vector3.ZERO


func set_look(yaw: float, aim: bool) -> void:
	look_active = true
	look_yaw = yaw
	look_aim = aim


func clear_look() -> void:
	look_active = false
	look_aim = false


func jump() -> void:
	if grounded and _jump_cd <= 0.0 and bot.alive:
		_start_jump()


func is_moving() -> bool:
	return vel_h.length() > 0.2 or not grounded


## يصفّر كل شي (عند الإحياء / النقل).
func reset(pos: Vector3, yaw: float) -> void:
	stop()
	vel_h = Vector3.ZERO
	vy = 0.0
	grounded = true
	facing = yaw
	_air_kind = &""
	_land_t = 0.0
	_hist.clear()
	_stuck_n = 0
	_detour_t = 0.0
	_path = PackedVector3Array()
	_path_goal = Vector3.INF
	_prev_pos = pos
	_real_v = Vector3.ZERO
	bot.call("set_air_anim", &"", 1.0)


func speed_for(mode: StringName) -> float:
	var b = bot.get("body")
	var w: float = 1.3
	var r: float = 2.9
	var s: float = 4.9
	if b != null:
		w = float(b.get("walk_speed"))
		r = float(b.get("run_speed"))
		s = float(b.get("sprint_speed"))
	match mode:
		&"walk":
			return w
		&"sprint":
			return s
	return r


# ------------------------------------------------------------------ tick

func tick(delta: float) -> void:
	if bot == null or not bot.alive or delta <= 0.0:
		return
	_space = bot.get_world_3d().direct_space_state
	if _space == null:
		return
	_jump_cd = maxf(0.0, _jump_cd - delta)
	_detour_t = maxf(0.0, _detour_t - delta)
	_prev_pos = bot.global_position

	if wander_enabled and not has_goal:
		_pick_wander()
	_think(delta)
	_move(delta)
	_track_stuck(delta)
	_animate(delta)


func _pos() -> Vector3:
	return bot.global_position


# ------------------------------------------------------------------ القرار

func _think(delta: float) -> void:
	if not has_goal or _land_t > 0.0:
		_desired = Vector3.ZERO
		return
	var p := _pos()
	var to_goal := goal - p
	to_goal.y = 0.0
	var dist: float = to_goal.length()
	if dist < ARRIVE_DIST:
		has_goal = false
		_desired = Vector3.ZERO
		arrived.emit()
		return

	_think_t -= delta
	if _think_t > 0.0 and _detour_t <= 0.0:
		return   # نفس الاتجاه السابق حتى الفحص القادم (توفير كلفة الأشعة)
	_think_t = THINK_EVERY

	var target: Vector3 = _next_target(delta, p)
	if _goal_unreachable:   # أقرب نقطة قدر يوصلها: يعتبرها وصل بدل ما يلصق بالجدار (الدماغ يختار هدف ثاني)
		_goal_unreachable = false
		has_goal = false
		_desired = Vector3.ZERO
		arrived.emit()
		return
	var dir := target - p
	dir.y = 0.0
	if dir.length() < 0.05:
		dir = to_goal
	dir = dir.normalized()

	if _detour_t > 0.0:
		_desired = _detour_dir
		return

	# قفز فوق عائق منخفض قدامه
	if grounded and _jump_cd <= 0.0 and _clearance(dir, 0.9) < 0.85 and _can_jump_over(dir):
		_start_jump()
		_desired = dir
		return

	_desired = _pick_dir(dir, not _use_nav)
	_desired += _separation() * 0.8
	_desired.y = 0.0
	if _desired.length() > 0.01:
		_desired = _desired.normalized()


## navmesh إن وُجد وإلا الهدف مباشرة.
func _next_target(delta: float, p: Vector3) -> Vector3:
	_nav_check_t -= delta
	if _nav_check_t <= 0.0:
		_nav_check_t = 2.0
		_use_nav = _nav_available()
	if not _use_nav:
		return _grid_target(delta, p)
	_path_t -= delta
	if _path_t <= 0.0 or _path.is_empty():
		_path_t = 0.6
		var map: RID = bot.get_world_3d().navigation_map
		_path = NavigationServer3D.map_get_path(map, p, goal, true)
		_path_i = 1 if _path.size() > 1 else 0
	if _path.is_empty():
		_use_nav = false
		return goal
	while _path_i < _path.size() - 1:
		var wp := _path[_path_i]
		if Vector2(wp.x - p.x, wp.z - p.z).length() < 0.5:
			_path_i += 1
		else:
			break
	return _path[mini(_path_i, _path.size() - 1)]


## مسار A* على شبكة FpsBotGrid حول الجدران؛ لو الشبكة مو جاهزة/ما في مسار يرجع الهدف مباشرة (الأشعة تتصرف).
func _grid_target(delta: float, p: Vector3) -> Vector3:
	var grid = GridS.current
	if grid == null or not bool(grid.ready):
		_path = PackedVector3Array()
		return goal
	_path_t -= delta
	if _path_t <= 0.0 or _path.is_empty() or _path_goal.distance_to(goal) > 1.5:
		_path_t = 0.7
		_path_goal = goal
		_path = grid.find_path(p, goal)
		_path_i = 1 if _path.size() > 1 else 0
		if _path.is_empty():
			return goal
	while _path_i < _path.size() - 1:
		var wp := _path[_path_i]
		if Vector2(wp.x - p.x, wp.z - p.z).length() < 0.6:
			_path_i += 1
		else:
			break
	# اختصار: لو النقطة اللي بعدها مرئية وحرة يروح لها مباشرة (مسار أنعم بدون زجزاج الخلايا)
	while _path_i < _path.size() - 1:
		var nxt := _path[_path_i + 1]
		var dn := nxt - p
		dn.y = 0.0
		var ln: float = dn.length()
		if ln > 6.0 or ln < 0.01 or _clearance(dn / ln, ln) < ln - 0.05 or absf(nxt.y - p.y) > 0.6:
			break
		_path_i += 1
	var last := _path[_path.size() - 1]
	if _path_i >= _path.size() - 1:
		if Vector2(last.x - p.x, last.z - p.z).length() < 0.7 and Vector2(goal.x - p.x, goal.z - p.z).length() > 1.8:
			_goal_unreachable = true
		return goal if Vector2(goal.x - last.x, goal.z - last.z).length() < 1.8 else last
	return _path[_path_i]


func _nav_available() -> bool:
	var map: RID = bot.get_world_3d().navigation_map
	if not map.is_valid():
		return false
	return NavigationServer3D.map_get_regions(map).size() > 0


## أفضل اتجاه حر قريب من اتجاه الهدف (مروحة feelers).
func _pick_dir(target_dir: Vector3, check_ledges: bool) -> Vector3:
	var best_s: float = -INF
	var best_d: Vector3 = target_dir
	var best_a: float = 0.0
	for a in FEELERS:
		var d: Vector3 = target_dir.rotated(Vector3.UP, a)
		var c: float = _clearance(d, FEELER_LEN) / FEELER_LEN
		if check_ledges and c > 0.0 and _ledge_ahead(d):
			c = 0.0
		var s: float = c * 1.3 + cos(a)
		if c < 0.35:
			s -= 1.5
		if a != 0.0 and signf(a) == _last_side:
			s += 0.2   # ثبات الجهة: ما يتذبذب يمين/يسار
		if s > best_s:
			best_s = s
			best_d = d
			best_a = a
	_last_side = signf(best_a)
	return best_d


## المسافة الحرة بهذا الاتجاه (كبسولة الجسم).
func _clearance(dir: Vector3, length: float) -> float:
	var r: Array = _cast(_pos(), dir * length)
	return length * float(r[0])


func _ledge_ahead(dir: Vector3) -> bool:
	var q := _pos() + dir * 0.9
	var gy: float = _ground_y(q)
	return is_nan(gy) or _pos().y - gy > MAX_DROP_WALK


## هل فوق العائق قدامه ممكن يقفزه؟ (قمته بين STEP_H و MAX_JUMP_H، مسطّحة، وفوقها فراغ للرأس).
func _can_jump_over(dir: Vector3) -> bool:
	var p := _pos()
	var ahead := p + dir * (RADIUS + 0.5)
	var from := ahead + Vector3.UP * (MAX_JUMP_H + 0.35)
	var to := ahead + Vector3.UP * (STEP_H + 0.02)
	var hit := _ray(from, to)
	if hit.is_empty():
		return false
	var top: Vector3 = hit["position"]
	if (hit["normal"] as Vector3).y < 0.7:
		return false
	var h: float = top.y - p.y
	if h <= STEP_H or h > MAX_JUMP_H:
		return false
	# فراغ للرأس فوق القمة
	if not _ray(top + Vector3.UP * 0.05, top + Vector3.UP * (BODY_H + 0.1)).is_empty():
		return false
	# فراغ للجسم أثناء الطيران (شعاع بمستوى الصدر)
	if not _ray(p + Vector3.UP * (MAX_JUMP_H + 0.9), p + Vector3.UP * (MAX_JUMP_H + 0.9) + dir * 0.9).is_empty():
		return false
	return true


## دفع خفيف بعيداً عن الروبوتات القريبة (ما يتكدسون).
func _separation() -> Vector3:
	var push := Vector3.ZERO
	var p := _pos()
	for n in bot.get_tree().get_nodes_in_group("fps_bot"):
		if n == bot or not (n is Node3D) or not bool(n.get("alive")):
			continue
		var off: Vector3 = p - (n as Node3D).global_position
		off.y = 0.0
		var d: float = off.length()
		if d < 0.95 and d > 0.001:
			push += off / d * (0.95 - d) / 0.95
	return push


func _pick_wander() -> void:
	var t: Variant = random_point_near(_pos(), 6.0, 14.0)
	if t != null:
		go_to(t, &"run" if randf() < 0.7 else &"walk")


## نقطة عشوائية على الأرض بين rmin و rmax م حول center (داخل حدود الماب). null لو ما لقى.
func random_point_near(center: Vector3, rmin: float, rmax: float) -> Variant:
	if bot == null or not bot.is_inside_tree():
		return null
	_space = bot.get_world_3d().direct_space_state
	for i in 8:
		var ang: float = randf() * TAU
		var t := center + Vector3(sin(ang), 0.0, cos(ang)) * randf_range(rmin, rmax)
		t.x = clampf(t.x, -MAP_LIMIT, MAP_LIMIT)
		t.z = clampf(t.z, -MAP_LIMIT, MAP_LIMIT)
		var gy: float = _ground_y(Vector3(t.x, center.y, t.z))
		if not is_nan(gy):
			return Vector3(t.x, gy, t.z)
	return null


## ارتفاع الأرض عند نقطة (NAN لو ما في).
func ground_y_at(p: Vector3) -> float:
	if bot == null or not bot.is_inside_tree():
		return NAN
	_space = bot.get_world_3d().direct_space_state
	return _ground_y(p)


# ------------------------------------------------------------------ الحركة الفعلية

func _move(delta: float) -> void:
	var speed: float = speed_for(speed_mode)
	if has_goal:
		var rem: float = Vector2(goal.x - _pos().x, goal.z - _pos().z).length()
		speed *= clampf(rem / 1.5, 0.45, 1.0)   # يهدّي عند الوصول
	var want: Vector3 = _desired * speed if _land_t <= 0.0 else Vector3.ZERO
	var rate: float = ACCEL if grounded else ACCEL * 0.25   # تحكم ضعيف بالهواء
	vel_h = vel_h.move_toward(want, rate * delta)

	if _land_t > 0.0:
		_land_t -= delta
		if _land_t <= 0.0:
			_air_kind = &""
			bot.call("set_air_anim", &"", 1.0)

	var p: Vector3 = _pos()
	if grounded:
		p = _slide(p, vel_h * delta)
		var gy: float = _ground_y(p)
		if is_nan(gy):
			_begin_fall(p)
		elif p.y - gy > 0.4:
			_begin_fall(p)              # نزل من حافة
		else:
			p.y = move_toward(p.y, gy, 10.0 * delta) if p.y > gy else move_toward(p.y, gy, 6.0 * delta)
	else:
		_air_t += delta
		vy -= GRAVITY * delta
		p = _slide(p, vel_h * delta)
		p.y += vy * delta
		_peak_y = maxf(_peak_y, p.y)
		var gy2: float = _ground_y(p)
		if not is_nan(gy2) and vy <= 0.0 and p.y <= gy2 + 0.02:
			p.y = gy2
			_land(_peak_y - gy2)
		elif p.y < -30.0:
			p.y = 1.0   # أمان: سقط خارج الماب
			vy = 0.0
		elif _air_kind != &"" and _air_kind != &"fall_loop":
			if _air_t > (2.0 * JUMP_V / GRAVITY) * 1.08:
				_set_air(&"fall_loop", 1.0)
		elif _air_kind == &"" and _air_t > 0.2:
			_set_air(&"fall_loop", 1.0)
	p.x = clampf(p.x, -MAP_LIMIT - 5.0, MAP_LIMIT + 5.0)
	p.z = clampf(p.z, -MAP_LIMIT - 5.0, MAP_LIMIT + 5.0)
	bot.global_position = p
	_real_v = (p - _prev_pos) / delta


func _start_jump() -> void:
	var running: bool = vel_h.length() > speed_for(&"walk") * 0.65
	var kind: StringName = &"run_jump" if running else &"jump"
	var air_time: float = maxf(2.0 * JUMP_V / GRAVITY, 0.2)
	grounded = false
	vy = JUMP_V
	_air_t = 0.0
	_peak_y = _pos().y
	_jump_cd = 0.9
	# حتى يعدّي العائق: سرعة أمامية لا تقل عن الجري باتجاه الحركة
	if _desired.length() > 0.01:
		vel_h = _desired * maxf(vel_h.length(), speed_for(&"run"))
	_set_air(kind, clampf(float(JUMP_CLIP_AIR_TIME[String(kind)]) / air_time, 0.7, 1.6))


func _begin_fall(p: Vector3) -> void:
	grounded = false
	vy = 0.0
	_air_t = 0.0
	_peak_y = p.y
	_air_kind = &""


func _land(fall_h: float) -> void:
	grounded = true
	vy = 0.0
	if fall_h > 1.6:
		_land_t = 0.3
		_set_air(&"land", 1.0)
	else:
		_air_kind = &""
		bot.call("set_air_anim", &"", 1.0)


func _set_air(kind: StringName, ts: float) -> void:
	_air_kind = kind
	bot.call("set_air_anim", kind, ts)


## تحريك بالانزلاق على الجدران: cast_motion للكبسولة ثم إزالة مركّبة العمود.
func _slide(from: Vector3, motion: Vector3) -> Vector3:
	var pos := from
	motion.y = 0.0
	for i in 3:
		if motion.length_squared() < 1e-8:
			break
		var r: Array = _cast(pos, motion)
		var safe: float = float(r[0])
		pos += motion * safe
		if safe >= 1.0:
			break
		var n: Vector3 = _wall_normal(pos + motion * float(r[1]))
		var rest: Vector3 = motion * (1.0 - safe)
		if n == Vector3.ZERO:
			break
		if n.dot(rest) < 0.0:
			rest -= n * n.dot(rest)
		motion = rest
	return pos


func _wall_normal(at: Vector3) -> Vector3:
	_query.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * (STEP_H + _shape.height * 0.5))
	_query.motion = Vector3.ZERO
	var info: Dictionary = _space.get_rest_info(_query)
	if info.is_empty():
		return Vector3.ZERO
	var n: Vector3 = info["normal"]
	n.y = 0.0
	return n.normalized() if n.length() > 0.01 else Vector3.ZERO


## [safe_fraction, unsafe_fraction] لحركة الكبسولة (مرفوعة STEP_H) من pos بمقدار motion.
func _cast(pos: Vector3, motion: Vector3) -> Array:
	_query.transform = Transform3D(Basis.IDENTITY, pos + Vector3.UP * (STEP_H + _shape.height * 0.5))
	_query.motion = motion
	var r: PackedFloat32Array = _space.cast_motion(_query)
	if r.size() < 2:
		return [1.0, 1.0]
	return [float(r[0]), float(r[1])]


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	return _space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, MASK_WORLD))


## ارتفاع الأرض تحت النقطة (NAN لو ما في). الشعاع يبدأ فوق القدمين بمقدار GROUND_UP (مثل FpsBot.snap_to_ground).
func _ground_y(p: Vector3) -> float:
	var hit := _ray(p + Vector3.UP * GROUND_UP, p + Vector3.DOWN * GROUND_DOWN)
	if hit.is_empty():
		return NAN
	return (hit["position"] as Vector3).y


# ------------------------------------------------------------------ تعلّق

func _track_stuck(delta: float) -> void:
	_hist_t -= delta
	if _hist_t > 0.0:
		return
	_hist_t = 0.25
	_hist.append(_pos())
	if _hist.size() > 5:
		_hist.pop_front()
	if not has_goal or not grounded or _land_t > 0.0 or _hist.size() < 5:
		return
	if _pos().distance_to(_hist[0]) > 0.3:
		_stuck_n = 0
		return
	# ما تحرك بالثانية الأخيرة رغم إن عنده هدف
	_stuck_n += 1
	_hist.clear()
	if _jump_cd <= 0.0 and _stuck_n % 2 == 1:
		_start_jump()
	var side: float = 1.0 if randf() < 0.5 else -1.0
	var f: Vector3 = _desired if _desired.length() > 0.01 else Vector3.FORWARD
	_detour_dir = f.rotated(Vector3.UP, side * (PI * 0.5 + randf_range(-0.4, 0.4))).normalized()
	_detour_t = 0.7
	_path_t = 0.0
	if _stuck_n >= 4:
		_stuck_n = 0
		stuck.emit()
		if wander_enabled:
			has_goal = false


# ------------------------------------------------------------------ الأنميشن

func _animate(delta: float) -> void:
	# اتجاه الجسم: نحو اتجاه الحركة، أو نحو look_yaw لو القتال/الإدراك طالب نظر
	var target_yaw: float = facing
	var aim: bool = false
	var hv := Vector3(_real_v.x, 0.0, _real_v.z)
	if look_active:
		target_yaw = look_yaw
		aim = look_aim
	elif hv.length() > 0.3 and _desired.length() > 0.01:
		target_yaw = atan2(-_desired.x, -_desired.z)   # نفس اتجاه Player: forward = (-sin yaw, 0, -cos yaw)
	var spd: float = vel_h.length()
	var turn: float = lerpf(11.0, 6.0, clampf(spd / maxf(speed_for(&"sprint"), 0.1), 0.0, 1.0))   # الأسرع يلف أبطأ
	facing = lerp_angle(facing, target_yaw, 1.0 - exp(-turn * turn_mul * delta))
	if not bool(bot.get("on_screen")):
		return   # خارج الشاشة: بدون أنميشن (توفير للجهاز)؛ يرجع تلقائياً لما يظهر
	bot.call("set_motion", hv if grounded else Vector3(vel_h.x, 0.0, vel_h.z), facing, aim, delta)
