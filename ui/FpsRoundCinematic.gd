extends CanvasLayer
class_name FpsRoundCinematic
## مشهد نهاية جولة الـFPS: شريطان سينمائيان وكاميرا تدور ببطء حول الفريق الفائز (الأحياء منه)، مع اسم الفائز.
## تنشئه LanNet عند وصول phase = "ended" وتحذفه عند بدء الجولة الجديدة. يخفي أزرار اللمس ومشاهد الميت أثناءه ويرجعهم بعدها.

const UI = preload("res://ui/UIKit.gd")
const FpsTeams = preload("res://world/maps/FpsTeams.gd")
const SpawnPoints = preload("res://world/SpawnPoints.gd")

const RADIUS: float = 6.5
const HEIGHT: float = 2.6
const ORBIT_SPEED: float = 0.42
const FOLLOW_RATE: float = 4.0

var winner: String = ""
var _lan: Node
var _cam: Camera3D
var _angle: float = 0.0
var _focus: Vector3 = Vector3.ZERO
var _has_focus: bool = false
var _bar_top: ColorRect
var _bar_bot: ColorRect
var _title: Label
var _hidden: Array = []
var _t: float = 0.0


func _ready() -> void:
	layer = 13
	process_mode = Node.PROCESS_MODE_ALWAYS
	_lan = get_tree().get_first_node_in_group("lan_net")
	# أزرار اللمس ومشاهد الميت تختفي طول المشهد
	for n in get_tree().get_nodes_in_group("touch_controls") + get_tree().get_nodes_in_group("spectator_view"):
		if n is CanvasLayer and (n as CanvasLayer).visible:
			(n as CanvasLayer).visible = false
			_hidden.append(n)
	_cam = Camera3D.new()
	_cam.name = "RoundCinematicCamera"
	_cam.top_level = true
	_cam.fov = 58.0
	_cam.far = 1500.0
	add_child(_cam)
	var pl: Node = get_tree().get_first_node_in_group("player")
	if pl != null and pl.get("camera") != null:
		_cam.global_transform = (pl.get("camera") as Camera3D).global_transform
	_update_focus(1.0)
	_cam.make_current()
	_build()


func _exit_tree() -> void:
	for n in _hidden:
		if is_instance_valid(n):
			(n as CanvasLayer).visible = true
	var pl: Node = get_tree().get_first_node_in_group("player") if get_tree() != null else null
	if pl != null and is_instance_valid(pl) and pl.get("camera") != null:
		(pl.get("camera") as Camera3D).make_current()


func _build() -> void:
	var size: Vector2 = get_viewport().get_visible_rect().size
	var u: float = clampf(minf(size.y / 720.0, size.x / 1100.0), 0.5, 2.0)
	var bh: float = size.y * 0.12
	_bar_top = ColorRect.new()
	_bar_top.color = Color.BLACK
	_bar_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_top.size = Vector2(size.x, bh)
	_bar_top.position = Vector2(0.0, -bh)
	add_child(_bar_top)
	_bar_bot = ColorRect.new()
	_bar_bot.color = Color.BLACK
	_bar_bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_bot.size = Vector2(size.x, bh)
	_bar_bot.position = Vector2(0.0, size.y)
	add_child(_bar_bot)
	var col: Color = Color.WHITE
	var txt: String = "تعادل"
	if winner == FpsTeams.RED:
		col = FpsTeams.COLOR_RED.lightened(0.3)
	elif winner == FpsTeams.BLUE:
		col = FpsTeams.COLOR_BLUE.lightened(0.3)
	if winner != "":
		txt = "فاز %s بالجولة" % FpsTeams.team_name(winner)
	_title = UI.label(txt, int(46.0 * u), col, true)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.size = Vector2(size.x, 80.0 * u)
	_title.position = Vector2(0.0, size.y - bh - 90.0 * u)
	_title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_title.add_theme_constant_override("shadow_offset_x", 3)
	_title.add_theme_constant_override("shadow_offset_y", 3)
	_title.modulate.a = 0.0
	add_child(_title)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(_bar_top, "position:y", 0.0, 0.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_bar_bot, "position:y", size.y - bh, 0.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_title, "modulate:a", 1.0, 0.8).set_delay(0.5)


## مركز الفائزين الأحياء (أنا + اللاعبين)؛ لو ما في أحد، آخر مركز معروف أو وسط الماب.
func _update_focus(weight: float) -> void:
	var sum := Vector3.ZERO
	var n: int = 0
	if _lan != null and is_instance_valid(_lan) and _lan.has_method("fps_spectate_list"):
		var teams: Dictionary = _lan.get("_teams")
		var bot_teams: Dictionary = _lan.get("_bot_teams")   # روبوتات الروم عند اللاعبين الباقين (ما هم في _teams)
		var bm: Node = _lan.get("bot_match") if _lan.get("bot_match") != null else _lan.get("room_bots")
		for id in _lan.call("fps_spectate_list"):
			var t: String = String(teams.get(id, bot_teams.get(id, "")))
			if t == "" and int(id) < 0 and bm != null and is_instance_valid(bm):
				t = String(bm.call("team_of", int(id)))   # روبوتات هوست الروم ما تنحط في _teams
			if winner == "" or t == winner:
				var av: Node = _lan.call("fps_avatar", int(id))
				if av is Node3D:
					sum += (av as Node3D).global_position
					n += 1
	var pl: Node = get_tree().get_first_node_in_group("player")
	if pl is Node3D and pl.has_method("is_dead") and not bool(pl.call("is_dead")) and (winner == "" or String(_lan.call("my_team")) == winner):
		sum += (pl as Node3D).global_position
		n += 1
	var target: Vector3 = _focus
	if n > 0:
		target = sum / float(n)
	elif not _has_focus:
		var c: Variant = SpawnPoints.center(get_tree())
		target = c as Vector3 if c is Vector3 else Vector3.ZERO
	_focus = target if not _has_focus else _focus.lerp(target, weight)
	_has_focus = true


func _process(delta: float) -> void:
	_t += delta
	_angle += delta * ORBIT_SPEED
	_update_focus(1.0 - exp(-FOLLOW_RATE * delta))
	var look: Vector3 = _focus + Vector3(0.0, 1.2, 0.0)
	var desired: Vector3 = look + Vector3(sin(_angle) * RADIUS, HEIGHT + sin(_t * 0.5) * 0.4, cos(_angle) * RADIUS)
	desired = _clear_of_walls(look, desired)   # الكاميرا ما تدخل جدار/مبنى: كانت تدور وتصير خلف الحائط
	var pos: Vector3 = _cam.global_position.lerp(desired, 1.0 - exp(-3.0 * delta))
	pos = _clear_of_walls(look, pos)
	if pos.distance_to(look) > 0.3:
		_cam.look_at_from_position(pos, look, Vector3.UP)


## يرجّع موضع للكاميرا بدون أي جدار بينها وبين نقطة النظر: شعاع من look للموضع المطلوب، ولو ضرب شي نقرّب الكاميرا قبله.
func _clear_of_walls(look: Vector3, want: Vector3) -> Vector3:
	if _cam == null or not _cam.is_inside_tree():
		return want
	var q := PhysicsRayQueryParameters3D.create(look, want, 1)
	var pl: Node = get_tree().get_first_node_in_group("player")
	if pl is CollisionObject3D:
		q.exclude = [(pl as CollisionObject3D).get_rid()]
	var hit: Dictionary = _cam.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return want
	var h: Vector3 = hit["position"]
	var back: Vector3 = (look - h)
	return h + (back.normalized() * 0.7 if back.length() > 0.01 else Vector3.ZERO)
