extends CanvasLayer
class_name SpectatorView
## مشاهد ماب الـFPS: اللاعب الميت يشوف من كاميرا لاعب حي (زميله أولاً) ويتنقل بين الأحياء.
## تنشئه ui/DeathScreen.gd بعد "wasted" وتحذفه لما يرجع اللاعب يظهر. الأزرار تختفي (TouchControls) ويبقى مربع الأسلحة.
## القائمة والأفاتارات من LanNet.fps_spectate_list() / fps_avatar(). السحب بالإصبع يدوّر الكاميرا حول اللاعب.

const UI = preload("res://ui/UIKit.gd")
const FpsTeams = preload("res://world/maps/FpsTeams.gd")

const CAM_DIST: float = 3.4
const CAM_HEIGHT: float = 1.7
const LOOK_HEIGHT: float = 1.35
const FOLLOW_RATE: float = 10.0

var _lan: Node
var _cam: Camera3D
var _cur: int = 0            # peer id اللي أشاهده (0 = ما في أحد)
var _ids: Array = []
var _yaw_off: float = 0.0
var _pitch: float = 0.22
var _refresh_t: float = 0.0
var _u: float = 1.0
var _root: Control
var _name: Label
var _hint: Label
var _prev: Button
var _next: Button


func _ready() -> void:
	layer = 11   # فوق أزرار اللمس (10)، تحت عداد النتيجة (12)
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("spectator_view")
	_lan = get_tree().get_first_node_in_group("lan_net")
	_cam = Camera3D.new()
	_cam.name = "SpectatorCamera"
	_cam.top_level = true
	_cam.near = 0.1
	var pl: Node = get_tree().get_first_node_in_group("player")
	if pl != null and pl.get("camera") != null:
		var pc: Camera3D = pl.get("camera")
		_cam.far = maxf(pc.far, 1500.0)
		_cam.fov = pc.fov
		_cam.global_transform = pc.global_transform   # يبدأ من كاميرا الموت بدون قفزة
	add_child(_cam)
	_cam.make_current()
	_build()
	_pick_initial()


func _exit_tree() -> void:
	var pl: Node = get_tree().get_first_node_in_group("player") if get_tree() != null else null
	if pl != null and is_instance_valid(pl) and pl.get("camera") != null:
		(pl.get("camera") as Camera3D).make_current()


func _build() -> void:
	var size: Vector2 = get_viewport().get_visible_rect().size
	_u = clampf(minf(size.y / 720.0, size.x / 1100.0), 0.5, 2.0)
	var u: float = _u
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_name = UI.label("", int(20.0 * u), Color.WHITE, true)
	_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name.size = Vector2(300.0 * u, 40.0 * u)
	_name.position = Vector2((size.x - _name.size.x) * 0.5, 92.0 * u)
	_name.add_theme_stylebox_override("normal", UI.box(Color(0.03, 0.035, 0.06, 0.72), int(14.0 * u), Color(1, 1, 1, 0.14), 1, 8, 2))
	_root.add_child(_name)
	_hint = UI.label("اسحب للتدوير", int(12.0 * u), Color(1, 1, 1, 0.55), true)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.size = Vector2(300.0 * u, 18.0 * u)
	_hint.position = Vector2((size.x - _hint.size.x) * 0.5, 92.0 * u + 42.0 * u)
	_root.add_child(_hint)
	var bs: Vector2 = Vector2(64.0, 64.0) * u
	_prev = _arrow("›", Vector2(size.x - bs.x - 24.0 * u, size.y * 0.5 - bs.y * 0.5), bs)   # RTL: السابق على اليمين
	_next = _arrow("‹", Vector2(24.0 * u, size.y * 0.5 - bs.y * 0.5), bs)
	_prev.pressed.connect(_step.bind(-1))
	_next.pressed.connect(_step.bind(1))


func _arrow(t: String, pos: Vector2, sz: Vector2) -> Button:
	var b := Button.new()
	b.text = t
	b.focus_mode = Control.FOCUS_NONE
	b.position = pos
	b.size = sz
	b.add_theme_font_size_override("font_size", int(34.0 * _u))
	b.add_theme_color_override("font_color", Color.WHITE)
	var sb: StyleBoxFlat = UI.box(Color(0.03, 0.035, 0.06, 0.62), int(32.0 * _u), Color(1, 1, 1, 0.22), 2, 6, 2)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb)
	b.add_theme_stylebox_override("pressed", UI.box(Color(0.15, 0.17, 0.24, 0.8), int(32.0 * _u), Color(1, 1, 1, 0.4), 2, 6, 2))
	_root.add_child(b)
	return b


func _list() -> Array:
	if _lan == null or not is_instance_valid(_lan) or not _lan.has_method("fps_spectate_list"):
		return []
	return _lan.call("fps_spectate_list")


func _pick_initial() -> void:
	_ids = _list()
	_set_target(int(_ids[0]) if not _ids.is_empty() else 0)   # القائمة: زميلي أولاً


func _set_target(id: int) -> void:
	_cur = id
	_yaw_off = 0.0
	_update_ui()


func _step(dir: int) -> void:
	_ids = _list()
	if _ids.is_empty():
		_set_target(0)
		return
	var i: int = _ids.find(_cur)
	i = 0 if i < 0 else posmod(i + dir, _ids.size())
	_set_target(int(_ids[i]))


func _update_ui() -> void:
	var av: Node = _target()
	var has: bool = av != null
	_name.visible = has
	_hint.visible = has
	var multi: bool = _ids.size() > 1
	_prev.visible = multi
	_next.visible = multi
	if not has:
		return
	var pname: String = String(av.get_meta("pname", "Player"))
	_name.text = "تشاهد: %s" % pname
	var col: Color = Color.WHITE
	var team: String = String(_lan.get("_teams").get(_cur, "")) if _lan != null else ""
	if team == FpsTeams.RED:
		col = FpsTeams.COLOR_RED.lightened(0.35)
	elif team == FpsTeams.BLUE:
		col = FpsTeams.COLOR_BLUE.lightened(0.35)
	_name.add_theme_color_override("font_color", col)


func _target() -> Node:
	if _cur == 0 or _lan == null or not is_instance_valid(_lan) or not _lan.has_method("fps_avatar"):
		return null
	var av: Node = _lan.call("fps_avatar", _cur)
	if av == null or bool(av.get("puppet_dead")):
		return null
	return av


func _process(delta: float) -> void:
	_refresh_t -= delta
	if _refresh_t <= 0.0:
		_refresh_t = 0.25
		_ids = _list()
		if _target() == null:   # مات اللي أشاهده أو طلع: أنتقل للي بعده (زميل أولاً)
			_set_target(int(_ids[0]) if not _ids.is_empty() else 0)
		else:
			var multi: bool = _ids.size() > 1
			_prev.visible = multi
			_next.visible = multi
	var av: Node = _target()
	if av == null:
		return
	var vis = av.get("visual_root")
	if vis == null:
		return
	var face_yaw: float = (vis as Node3D).global_rotation.y - deg_to_rad(float(av.get("model_yaw_degrees")))
	var yaw: float = face_yaw + _yaw_off
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var base: Vector3 = (av as Node3D).global_position
	var desired: Vector3 = base + Vector3(0.0, CAM_HEIGHT, 0.0) - fwd * (CAM_DIST * cos(_pitch)) + Vector3(0.0, CAM_DIST * sin(_pitch), 0.0)
	var look_at_p: Vector3 = base + Vector3(0.0, LOOK_HEIGHT, 0.0)
	desired = _wall_safe(look_at_p, desired)   # حماية: الكاميرا ما تدخل الجدران أبداً
	var pos: Vector3 = _cam.global_position.lerp(desired, 1.0 - exp(-FOLLOW_RATE * delta))
	if pos.distance_to(desired) > 30.0:
		pos = desired
	pos = _wall_safe(look_at_p, pos)   # وحتى أثناء الانتقال السلس
	if pos.distance_to(look_at_p) < 0.2:
		return
	_cam.look_at_from_position(pos, look_at_p, Vector3.UP)


func _input(event: InputEvent) -> void:
	if event is InputEventScreenDrag:
		_orbit((event as InputEventScreenDrag).relative)
	elif event is InputEventMouseMotion and ((event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT) != 0 \
			and not DisplayServer.is_touchscreen_available():
		_orbit((event as InputEventMouseMotion).relative)


func _orbit(rel: Vector2) -> void:
	_yaw_off -= rel.x * 0.005
	_pitch = clampf(_pitch + rel.y * 0.004, -0.2, 0.75)


## يرمي شعاع من اللاعب للكاميرا (+ 4 أشعة جانبية) ويقرّب الكاميرا قبل أي جدار/مجسم، ويمنعها تنزل تحت الأرض.
func _wall_safe(from: Vector3, to: Vector3) -> Vector3:
	var w: World3D = _cam.get_world_3d()
	if w == null:
		return to
	var space: PhysicsDirectSpaceState3D = w.direct_space_state
	var dir: Vector3 = to - from
	var dist: float = dir.length()
	if dist < 0.01:
		return to
	dir /= dist
	var excl: Array[RID] = []
	var av: Node = _target()
	if av is CollisionObject3D:
		excl.append((av as CollisionObject3D).get_rid())
	var right: Vector3 = dir.cross(Vector3.UP)
	right = right.normalized() if right.length() > 0.001 else Vector3.RIGHT
	var up: Vector3 = right.cross(dir).normalized()
	var best: float = dist
	for off in [Vector3.ZERO, right * 0.3, -right * 0.3, up * 0.3, -up * 0.3]:
		var q := PhysicsRayQueryParameters3D.create(from + off * 0.5, to + off)
		q.exclude = excl
		q.collision_mask = 1
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty():
			best = minf(best, maxf(0.35, (hit["position"] as Vector3).distance_to(from + off * 0.5) - 0.35))
	var out: Vector3 = from + dir * best
	# ما تنزل تحت الأرض: شعاع لتحت
	var gq := PhysicsRayQueryParameters3D.create(out + Vector3.UP * 1.0, out + Vector3.DOWN * 3.0)
	gq.exclude = excl
	gq.collision_mask = 1
	var gh: Dictionary = space.intersect_ray(gq)
	if not gh.is_empty():
		out.y = maxf(out.y, (gh["position"] as Vector3).y + 0.3)
	return out
