extends Control
## مربع التحكم بالملصق فوق السيارة (مثل Car Parking): مربع حول الملصق + 4 أزرار بالزوايا
##   سحب داخل المربع = تحريك الملصق على الهيكل | ✕ (يسار-فوق) = حذف | ⟳ (يمين-فوق) = تدوير بالسحب
##   ⤡ (يمين-تحت) = تكبير/تصغير بالسحب      | ⇋ (يسار-تحت) = قلب الصورة أفقياً
## ما يلتقط اللمس إلا على المربع والأزرار (_has_point)، وباقي الشاشة يبقى لسحب الكاميرا.
## البيانات تجي من provider: Callable ترجع {"p": ملصق, "car_id", "model": Node3D, "camera": Camera3D} أو {}

signal request_set(vals: Dictionary)
signal request_action(act: String)
signal gesture_done

const StickerDB = preload("res://ui/StickerDB.gd")

const R := 22.0   # نصف قطر الأزرار (وحدات مرجعية × k)

var provider: Callable
var k := 1.0
var active := false:
	set(v):
		active = v
		visible = v
		set_process(v)
		_drag = ""
		queue_redraw()

var _quad := PackedVector2Array()
var _center := Vector2.ZERO
var _handles: Dictionary = {}
var _ctx: Dictionary = {}
var _drag := ""
var _p0: Dictionary = {}
var _off := Vector2.ZERO
var _a0 := 0.0
var _rot0 := 0.0
var _sgn := 1.0
var _d0 := 1.0
var _s0 := 1.0
var _last_touch := 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_process(false)


func _process(_d: float) -> void:
	_update()
	queue_redraw()


func _update() -> void:
	_quad = PackedVector2Array()
	_handles.clear()
	_ctx = {}
	if not provider.is_valid():
		return
	var c: Dictionary = provider.call()
	if c.is_empty():
		return
	var model := c.get("model") as Node3D
	var cam := c.get("camera") as Camera3D
	var p: Dictionary = c.get("p", {})
	if model == null or cam == null or p.is_empty() or not cam.is_inside_tree() or not model.is_inside_tree():
		return
	var cid := String(c["car_id"])
	var fr := CarDecals.frame_of(model, cid, p)
	if fr.is_empty():
		return
	var holder := model.get_parent() as Node3D
	if holder == null:
		return
	var to_world: Transform3D = holder.global_transform
	var sz := StickerDB.final_size(p)
	var rot := Basis(Vector3.UP, deg_to_rad(float(p["rotation"])))
	var ca := float(p["u"]) * float(fr["hu"])
	var cb := float(p["v"]) * float(fr["hv"])
	var pts: Array = []
	for o in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), Vector2(0, 0)]:
		var l: Vector3 = rot * Vector3(o.x * sz.x * 0.5, 0.0, o.y * sz.y * 0.5)
		var wp := to_world * CarDecals.surface_point(model, cid, fr, ca + l.x, cb + l.z)
		if cam.is_position_behind(wp):
			return
		pts.append(cam.unproject_position(wp))
	_center = pts[4]
	for i in 4:
		_quad.append(pts[i])
	var names := ["del", "rot", "scl", "flip"]
	for i in 4:
		var dir: Vector2 = (pts[i] - _center)
		dir = dir.normalized() if dir.length() > 0.5 else Vector2(1, 1).normalized()
		_handles[names[i]] = pts[i] + dir * R * k * 0.55
	_ctx = {"model": model, "cam": cam, "cid": cid, "fr": fr, "to_world": to_world, "p": p}


func _hit(pt: Vector2) -> String:
	for n in _handles:
		if pt.distance_to(_handles[n]) <= R * k * 1.45:
			return String(n)
	if _quad.size() >= 4 and (Geometry2D.is_point_in_polygon(pt, _quad) or pt.distance_to(_center) <= R * k * 1.3):
		return "move"
	return ""


func _has_point(pt: Vector2) -> bool:
	if not active or _quad.size() < 4:
		return false
	if _drag != "":
		return true
	return _hit(pt) != ""


## نقطة اللمس على سطح السيارة → (u, v) للملصق. الأول: شعاع على الهيكل الحقيقي، وإلا مستوى السطح
func _uv_at(pos: Vector2) -> Variant:
	if _ctx.is_empty():
		return null
	var cam: Camera3D = _ctx["cam"]
	var fr: Dictionary = _ctx["fr"]
	var inv: Transform3D = (_ctx["to_world"] as Transform3D).affine_inverse()
	var lf: Vector3 = inv * cam.project_ray_origin(pos)
	var ld: Vector3 = (inv.basis * cam.project_ray_normal(pos)).normalized()
	var hit := CarDecals.ray_body(_ctx["model"], String(_ctx["cid"]), lf, ld)
	var point: Vector3
	if not hit.is_empty():
		point = hit["pos"]
	else:
		var n: Vector3 = fr["n"]
		var origin: Vector3 = fr["origin"]
		var ip: Variant = Plane(n, n.dot(origin)).intersects_ray(lf, ld)
		if ip == null:
			return null
		point = ip
	var d: Vector3 = point - (fr["origin"] as Vector3)
	return Vector2(d.dot(fr["r"] as Vector3) / float(fr["hu"]), d.dot(fr["dn"] as Vector3) / float(fr["hv"]))


func _gui_input(event: InputEvent) -> void:
	var pos := Vector2.ZERO
	var kind := ""   # down / move / up
	if event is InputEventScreenTouch:
		_last_touch = Time.get_ticks_msec()
		pos = event.position
		kind = "down" if event.pressed else "up"
	elif event is InputEventScreenDrag:
		_last_touch = Time.get_ticks_msec()
		pos = event.position
		kind = "move"
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch < 400:
			return
		pos = event.position
		kind = "down" if event.pressed else "up"
	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		if Time.get_ticks_msec() - _last_touch < 400:
			return
		pos = event.position
		kind = "move"
	else:
		return
	match kind:
		"down":
			var h := _hit(pos)
			if h == "" or _ctx.is_empty():
				return
			_drag = h
			_p0 = (_ctx["p"] as Dictionary).duplicate(true)
			match h:
				"move":
					var uv: Variant = _uv_at(pos)
					if uv == null:
						_drag = ""
						return
					_off = Vector2(float(_p0["u"]), float(_p0["v"])) - (uv as Vector2)
				"rot":
					_a0 = (pos - _center).angle()
					_rot0 = float(_p0["rotation"])
					var fr: Dictionary = _ctx["fr"]
					var cam: Camera3D = _ctx["cam"]
					var tw: Transform3D = _ctx["to_world"]
					var c3: Vector3 = tw * (fr["origin"] as Vector3)
					var sr := cam.unproject_position(tw * ((fr["origin"] as Vector3) + (fr["r"] as Vector3) * 0.1)) - cam.unproject_position(c3)
					var sd := cam.unproject_position(tw * ((fr["origin"] as Vector3) + (fr["dn"] as Vector3) * 0.1)) - cam.unproject_position(c3)
					_sgn = 1.0 if sr.cross(sd) >= 0.0 else -1.0
				"scl":
					_d0 = maxf(8.0, pos.distance_to(_center))
					_s0 = float(_p0["scale"])
			accept_event()
		"move":
			if _drag == "" or _ctx.is_empty():
				return
			accept_event()
			match _drag:
				"move":
					var uv: Variant = _uv_at(pos)
					if uv != null:
						var n := (uv as Vector2) + _off
						request_set.emit({
							"u": clampf(n.x, StickerDB.UV_MIN, StickerDB.UV_MAX),
							"v": clampf(n.y, StickerDB.UV_MIN, StickerDB.UV_MAX)})
				"rot":
					var dth := wrapf((pos - _center).angle() - _a0, -PI, PI)
					var r := wrapf(_rot0 - _sgn * rad_to_deg(dth), -180.0, 180.0)
					if absf(r) < 3.0:
						r = 0.0
					request_set.emit({"rotation": r})
				"scl":
					var s := clampf(_s0 * pos.distance_to(_center) / _d0, StickerDB.SCALE_MIN, StickerDB.SCALE_MAX)
					request_set.emit({"scale": s})
		"up":
			if _drag == "":
				return
			var d := _drag
			_drag = ""
			accept_event()
			if (d == "del" or d == "flip") and _hit(pos) == d:
				if d == "del":
					request_action.emit("del")
				else:
					request_set.emit({"flip_x": not bool(_p0.get("flip_x", false))})
			gesture_done.emit()


func _draw() -> void:
	if not active or _quad.size() < 4:
		return
	var pl := _quad.duplicate()
	pl.append(_quad[0])
	draw_polyline(pl, Color(0, 0, 0, 0.55), 5.0 * k, true)
	draw_polyline(pl, Color(1.0, 0.85, 0.1), 3.0 * k, true)
	draw_circle(_center, 4.0 * k, Color(1.0, 0.85, 0.1))
	var r := R * k
	var w := 3.0 * k
	for n in _handles:
		var c: Vector2 = _handles[n]
		var col := Color.WHITE
		match String(n):
			"del": col = Color(0.88, 0.16, 0.2)
			"rot": col = Color(0.2, 0.5, 0.95)
			"scl": col = Color(0.2, 0.75, 0.4)
			"flip": col = Color(0.95, 0.55, 0.12)
		draw_circle(c, r + 2.0 * k, Color(0, 0, 0, 0.5))
		draw_circle(c, r, col)
		var q := r * 0.45
		match String(n):
			"del":
				draw_line(c + Vector2(-q, -q), c + Vector2(q, q), Color.WHITE, w, true)
				draw_line(c + Vector2(q, -q), c + Vector2(-q, q), Color.WHITE, w, true)
			"rot":
				draw_arc(c, q * 1.15, -PI * 0.15, PI * 1.35, 20, Color.WHITE, w, true)
				var e := c + Vector2.from_angle(-PI * 0.15) * q * 1.15
				draw_colored_polygon(PackedVector2Array([e + Vector2(-q * 0.2, -q * 0.9), e + Vector2(q * 0.9, q * 0.1), e + Vector2(-q * 0.8, q * 0.5)]), Color.WHITE)
			"scl":
				draw_line(c + Vector2(-q, q), c + Vector2(q, -q), Color.WHITE, w, true)
				draw_line(c + Vector2(q, -q), c + Vector2(q, -q * 0.2), Color.WHITE, w, true)
				draw_line(c + Vector2(q, -q), c + Vector2(q * 0.2, -q), Color.WHITE, w, true)
				draw_line(c + Vector2(-q, q), c + Vector2(-q, q * 0.2), Color.WHITE, w, true)
				draw_line(c + Vector2(-q, q), c + Vector2(-q * 0.2, q), Color.WHITE, w, true)
			"flip":
				draw_line(c + Vector2(-q, -q * 0.45), c + Vector2(q, -q * 0.45), Color.WHITE, w, true)
				draw_line(c + Vector2(q, -q * 0.45), c + Vector2(q * 0.4, -q * 0.95), Color.WHITE, w, true)
				draw_line(c + Vector2(q, q * 0.45), c + Vector2(-q, q * 0.45), Color.WHITE, w, true)
				draw_line(c + Vector2(-q, q * 0.45), c + Vector2(-q * 0.4, q * 0.95), Color.WHITE, w, true)
