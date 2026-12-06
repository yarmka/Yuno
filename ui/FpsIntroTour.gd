extends CanvasLayer
## السينمائية الموحّدة لدخول ماب الـFPS: نفس المشهد بالضبط لوضع الفريق ووضع الروبوتات.
## جوّ علوي -> الفريق الخصم -> لقطة الوسط (ضد) -> فريقي -> (Player.play_map_intro يهبّط الكاميرا عليّ).
## الشريطان السينمائيان والفلتر يديرهم Player؛ هنا فقط الكاميرا + نص الثلث السفلي (عنوان / وصف / أسماء اللاعبين).
## يستدعيها Player._fps_intro_tour: await tour.run(self, _intro_cam)

const UI = preload("res://ui/UIKit.gd")
const FpsTeams = preload("res://world/maps/FpsTeams.gd")
const SpawnPoints = preload("res://world/SpawnPoints.gd")

const BAR_FRAC: float = 0.11   # نفس ارتفاع شريط Player
const GLIDE: float = 1.6       # انتقال الكاميرا بين اللقطات
const HOLD: float = 1.1        # ثبات اللقطة (مع انجراف بطيء)
const WIN_SCORE: int = 5       # نفس LanNet.FPS_WIN_SCORE

var _player: Node3D
var _cam: Camera3D
var _u: float = 1.0
var _bots: bool = false
var _mine: String = FpsTeams.RED
var _box: Control
var _accent: ColorRect
var _title: Label
var _sub: Label
var _names: Label
var _skip: Array[RID] = []
var finished: bool = false   # Player ينتظر هذا (مع مهلة أمان) بدل انتظار الكوروتين مباشرة


func run(player: Node3D, cam: Camera3D) -> void:
	_player = player
	_cam = cam
	layer = 98   # تحت شريط Player (99)
	process_mode = Node.PROCESS_MODE_ALWAYS
	var lan: Node = get_tree().get_first_node_in_group("lan_net")
	_bots = lan != null and lan.get("bot_match") != null
	if FpsTeams.my_team == FpsTeams.RED or FpsTeams.my_team == FpsTeams.BLUE:
		_mine = FpsTeams.my_team
	print("[FpsIntroTour] start bots=%s mine=%s" % [_bots, _mine])
	_build()
	# الكاميرا ما تنقطع بأجسام اللاعبين/الروبوتات/السيارات (كانت تنحشر قدام وجه واحد منهم)
	for t in ["CharacterBody3D", "RigidBody3D"]:
		for b in get_tree().root.find_children("*", t, true, false):
			_skip.append((b as CollisionObject3D).get_rid())

	var other: String = FpsTeams.opposite(_mine)
	var v_other: Dictionary = _team_view(other)
	var v_mine: Dictionary = _team_view(_mine)

	# 1) جوّ علوي + عنوان الوضع
	var mode_title: String = "وضع الروبوتات" if _bots else "مباراة الفرق"
	var mode_sub: String = "%d ضد %d  ·  المستوى %s" % [FpsTeams.bot_mine, FpsTeams.bot_enemy, FpsTeams.LEVEL_NAMES[clampi(FpsTeams.bot_level, 0, 2)]] if _bots \
		else "%d ضد %d" % [FpsTeams.TEAM_SIZE, FpsTeams.TEAM_SIZE]
	_say(mode_title, mode_sub, "", Color(1.0, 0.86, 0.35), 0.2)
	await _hold(1.5)

	# 2) الخصم ثم الوسط ثم فريقي
	await _team_shot(other, v_other)
	await _mid_shot(v_other, v_mine)
	await _team_shot(_mine, v_mine)

	print("[FpsIntroTour] done")
	_fade_out()
	finished = true
	queue_free()


func _alive() -> bool:
	if is_instance_valid(_cam) and _cam.is_inside_tree() and not _cam.is_current():
		_cam.make_current()   # لو أي شي (الروبوتات/الواجهة) رجّع كاميرا اللاعب، نرجّع كاميرا السينمائية
	return is_instance_valid(_player) and is_instance_valid(_cam) and _cam.is_inside_tree() \
		and bool(_player.call("is_intro_active"))


func _build() -> void:
	var size: Vector2 = get_viewport().get_visible_rect().size
	_u = clampf(minf(size.y / 720.0, size.x / 1100.0), 0.5, 2.0)
	var bh: float = size.y * BAR_FRAC
	var y0: float = size.y - bh - 176.0 * _u
	_box = Control.new()
	_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.modulate.a = 0.0
	add_child(_box)
	var back := ColorRect.new()   # تعتيم خفيف خلف النص عشان يقرأ فوق أي خلفية
	back.color = Color(0.0, 0.0, 0.0, 0.34)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.position = Vector2(0.0, y0 - 10.0 * _u)
	back.size = Vector2(size.x, size.y - bh - (y0 - 10.0 * _u))
	_box.add_child(back)
	_accent = ColorRect.new()
	_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_accent.size = Vector2(140.0 * _u, 3.0 * _u)
	_accent.position = Vector2((size.x - _accent.size.x) * 0.5, y0 - 4.0 * _u)
	_box.add_child(_accent)
	_title = _line(int(44.0 * _u), size.x, y0 + 4.0 * _u, 66.0 * _u, true)
	_sub = _line(int(22.0 * _u), size.x, y0 + 72.0 * _u, 34.0 * _u, false)
	_names = _line(int(20.0 * _u), size.x, y0 + 110.0 * _u, 34.0 * _u, false)
	_names.modulate = Color(1.0, 1.0, 1.0, 0.82)


func _line(px: int, w: float, y: float, h: float, bold: bool) -> Label:
	var l: Label = UI.label("", px, Color.WHITE, bold)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.position = Vector2(0.0, y)
	l.size = Vector2(w, h)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 3)
	l.add_theme_constant_override("shadow_offset_y", 3)
	_box.add_child(l)
	return l


## يخفي النص الحالي بسرعة، يبدّله، ثم يظهره بعد delay (عشان ينزل النص والكاميرا وصلت تقريباً).
func _say(title: String, sub: String, names: String, col: Color, delay: float) -> void:
	var tw := create_tween()
	tw.tween_property(_box, "modulate:a", 0.0, 0.2)
	tw.tween_callback(func() -> void:
		_title.text = title
		_sub.text = sub
		_names.text = names
		_title.add_theme_color_override("font_color", col)
		_accent.color = col)
	tw.tween_interval(maxf(0.0, delay - 0.2))
	tw.tween_property(_box, "modulate:a", 1.0, 0.5)


func _fade_out() -> void:
	create_tween().tween_property(_box, "modulate:a", 0.0, 0.3)


# ───────────────────────────── اللقطات ─────────────────────────────

func _roster(team: String) -> Array[String]:
	var out: Array[String] = []
	if _bots:
		var n: int = FpsTeams.bot_mine if team == FpsTeams.RED else FpsTeams.bot_enemy
		var k: int = 1
		for i in n:
			if team == FpsTeams.RED and i == 0:
				out.append("أنت")
			else:
				out.append("روبوت %d" % k)
				k += 1
	else:
		var list: Array = FpsTeams.red if team == FpsTeams.RED else FpsTeams.blue
		for e in list:
			var d: Dictionary = e as Dictionary
			out.append("أنت" if bool(d.get("me", false)) else String(d.get("name", "لاعب")))
	return out


## {"focus": مركز مربعات الفريق, "look": نقطة النظر, "pos": موضع الكاميرا من قدّامهم (من جهة الوسط)}.
func _team_view(team: String) -> Dictionary:
	var n: int = maxi(1, _roster(team).size())
	var focus := Vector3.ZERO
	var k: int = 0
	var yaw: float = 0.0
	for slot in n:
		var sp: Dictionary = SpawnPoints.pick_team(get_tree(), team, slot)
		if sp.is_empty():
			continue
		if k == 0:
			yaw = float(sp["yaw"])
		focus += sp["pos"] as Vector3
		k += 1
	if k == 0:
		return {}
	focus /= float(k)
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))   # اتجاه نظر اللاعب (نفس تعريف Player._face_yaw)
	var side: Vector3 = fwd.cross(Vector3.UP).normalized()
	var look: Vector3 = focus + Vector3.UP * 1.3
	var dist: float = 5.0 + 0.8 * float(n)
	return {"focus": focus, "look": look, "pos": _team_cam_pos(focus, look, fwd, side, dist)}


## أول موضع كاميرا حر (مو داخل مبنى ولا خلف جدار) لمشهد الفريق: نجرّب مسافات وجوانب وارتفاعات مختلفة،
## وإذا كلها مسدودة نطلع فوق الفريق (لقطة علوية).
func _team_cam_pos(focus: Vector3, look: Vector3, fwd: Vector3, side: Vector3, dist: float) -> Vector3:
	# أعلى مبنى بالماب ~9 م: الكاميرا فوق 10 م ما تكون داخل أي مبنى أبداً، وتشوف الفريق من فوق/قدّام
	for h in [9.5, 12.0, 15.0]:
		for k in [1.0, 0.7, 1.4]:
			for sd in [3.5, -3.5]:
				var want: Vector3 = focus + fwd * dist * float(k) + side * float(sd) + Vector3.UP * float(h)
				if _line_free(look, want):
					return want
	return focus + fwd * dist + Vector3.UP * 15.0   # آخر حل: فوق الفريق بدون فحص


func _ray_hit(a: Vector3, b: Vector3) -> bool:
	if not is_instance_valid(_cam) or not _cam.is_inside_tree():
		return false
	var q := PhysicsRayQueryParameters3D.create(a, b, 1, _skip)
	q.hit_from_inside = true
	q.hit_back_faces = true   # بدونها الشعاع يعدّي من داخل المبنى ويحسب الكاميرا "حرة" وهي داخل الجدار
	return not _cam.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _line_free(look: Vector3, want: Vector3) -> bool:
	return not _ray_hit(look, want)


## الكاميرا داخل مبنى: سقف فوقها + جدران حولها.
func _enclosed(p: Vector3) -> bool:
	var roof: bool = _ray_hit(p, p + Vector3.UP * 6.0)
	var walls: int = 0
	for d in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		if _ray_hit(p, p + (d as Vector3) * 2.5):
			walls += 1
	return (roof and walls >= 1) or walls >= 3


func _team_shot(team: String, view: Dictionary) -> void:
	if view.is_empty() or not _alive():
		return
	var col: Color = FpsTeams.team_color(team).lightened(0.3)
	var tag: String = "فريقك" if team == _mine else "الخصم"
	_say(FpsTeams.team_name(team), tag, "  ·  ".join(_roster(team)), col, GLIDE * 0.5)
	await _glide(_xf(view["pos"] as Vector3, view["look"] as Vector3), GLIDE, 58.0)
	await _hold(HOLD)


func _mid_shot(a: Dictionary, b: Dictionary) -> void:
	if a.is_empty() or b.is_empty() or not _alive():
		return
	var fa: Vector3 = a["focus"] as Vector3
	var fb: Vector3 = b["focus"] as Vector3
	var c: Vector3 = (fa + fb) * 0.5
	var axis: Vector3 = fb - fa
	axis.y = 0.0
	axis = axis.normalized() if axis.length() > 0.01 else Vector3.RIGHT
	var dist: float = clampf(fa.distance_to(fb) * 0.55, 16.0, 40.0)
	var look: Vector3 = c + Vector3.UP * 1.5
	var pos: Vector3 = _clear(look, c + axis.cross(Vector3.UP).normalized() * dist + Vector3.UP * dist * 0.42)
	var sub: String = "أول فريق يفوز بـ %d جولات" % WIN_SCORE
	if _bots:
		sub += "  ·  المستوى %s" % FpsTeams.LEVEL_NAMES[clampi(FpsTeams.bot_level, 0, 2)]
	_say("الأحمر  ضد  الأزرق", sub, "", Color(1.0, 1.0, 1.0), GLIDE * 0.5)
	await _glide(_xf(pos, look), GLIDE + 0.2, 62.0)
	await _hold(HOLD - 0.1)


# ───────────────────────────── الكاميرا ─────────────────────────────

func _xf(pos: Vector3, look: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(look - pos, Vector3.UP), pos)


## موضع بدون جدار بين الكاميرا ونقطة النظر (شعاع من look؛ لو ضرب شي نقرّب الكاميرا قبله). أجسام اللاعبين مستثناة.
func _clear(look: Vector3, want: Vector3) -> Vector3:
	if not is_instance_valid(_cam) or not _cam.is_inside_tree():
		return want
	var q := PhysicsRayQueryParameters3D.create(look, want, 1, _skip)
	q.hit_from_inside = true
	q.hit_back_faces = true
	var hit: Dictionary = _cam.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return want
	var h: Vector3 = hit["position"] as Vector3
	var back: Vector3 = look - h
	return h + (back.normalized() * 0.7 if back.length() > 0.01 else Vector3.ZERO)


func _glide(goal: Transform3D, dur: float, fov: float) -> void:
	if not _alive():
		return
	var from: Transform3D = _cam.global_transform
	var fov0: float = _cam.fov
	var u: float = 0.0
	while u < 1.0 and _alive():
		await get_tree().process_frame
		if not _alive():
			return
		u = minf(1.0, u + get_process_delta_time() / dur)
		var k: float = u * u * (3.0 - 2.0 * u)
		var q: Quaternion = Quaternion(from.basis.orthonormalized()).slerp(Quaternion(goal.basis.orthonormalized()), k)
		_cam.global_transform = Transform3D(Basis(q), from.origin.lerp(goal.origin, k))
		_cam.fov = lerpf(fov0, fov, k)


## ثبات على اللقطة مع انجراف جانبي + تقدّم بطيء، عشان الصورة ما تكون جامدة.
func _hold(sec: float) -> void:
	if not _alive():
		return
	var base: Transform3D = _cam.global_transform
	var t: float = 0.0
	while t < sec and _alive():
		await get_tree().process_frame
		if not _alive():
			return
		t += get_process_delta_time()
		var k: float = clampf(t / sec, 0.0, 1.0)
		_cam.global_transform = Transform3D(base.basis, base.origin + base.basis * Vector3(0.9 * k - 0.45, 0.0, -1.2 * k))
