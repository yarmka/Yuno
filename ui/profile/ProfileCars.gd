extends "res://ui/profile/ProfileMode.gd"


# ───────────────────────────── معرض السيارات: أسهم + اسم السيارة + السحب ─────────────────────────────

func _build_cars_ui() -> void:
	_cars_ui = Control.new()
	_cars_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE # حتى يوصل السحب لمشهد الكراج
	_cars_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_cars_ui)
	for side in [-1, 1]:
		var cx: float = 1222.0 if side > 0 else 110.0   # مثل الصورة: السهم الأيمن يسبق لوحة الإحصائيات
		var b := _hit_button(cx, 540, 110, 170, false, _cars_ui)
		_center_child(b, Glyph.new("chevron_r" if side > 0 else "chevron_l", WHITE_SOFT, 5.0 * _k), 34, 64, 110, 170)
		b.pressed.connect(func() -> void: _step_car(side))
		_arrow_btns.append(b)
	_car_name = _lbl("", 34, WHITE_SOFT, HORIZONTAL_ALIGNMENT_CENTER)
	_car_name.visible = false  # الاسم صار في شريط لوحة الإحصائيات
	_cars_ui.add_child(_car_name)
	_garage_ui = CarEditPanelScript.new()
	_garage_ui.setup(_font, _k)
	_cars_ui.add_child(_garage_ui)
	_garage_ui.back_pressed.connect(_on_back_pressed)
	# نص اللوحة: يظهر فوراً على لوحة السيارة المعروضة في الكراج
	_garage_ui.plate_changed.connect(func(id: String, text: String) -> void:
		if _stage != null and _stage.car_display != null:
			_stage.car_display.set_plate_text(id, text))
	# شفافية/لون زجاج الهيكل: يظهر فوراً على السيارة المعروضة
	_garage_ui.glass_changed.connect(func(id: String, trn: float, tint: Color) -> void:
		if _stage != null and _stage.car_display != null:
			_stage.car_display.set_glass(id, trn, tint))
	# باقي التعديلات (لون الهيكل/الجنوط/الكاليبر/الأضواء/النيون/الارتفاع): تظهر فوراً على السيارة المعروضة
	_garage_ui.look_changed.connect(func(id: String) -> void:
		if _stage != null and _stage.car_display != null:
			_stage.car_display.set_look(id))
	# الملصقات: أي تغيير (إضافة/حذف/نقل/حجم/...) يظهر فوراً على السيارة المعروضة
	_garage_ui.decals_changed.connect(func(id: String) -> void:
		if _stage != null and _stage.car_display != null:
			_stage.car_display.set_decals(id))
	# مربع التحكم بالملصق (تحريك/تدوير/تكبير/قلب/حذف) فوق السيارة
	_gizmo = StickerGizmoScript.new()
	_gizmo.k = _k
	_gizmo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cars_ui.add_child(_gizmo)
	# المربع تحت لوحة الكراج: حتى لا يغطي اللوحة والشريط السفلي فيمنع اللمس والتمرير
	_cars_ui.move_child(_gizmo, _garage_ui.get_index())
	_gizmo.provider = func() -> Dictionary:
		if _stage == null or _stage.car_display == null or _garage_ui == null:
			return {}
		var p: Dictionary = _garage_ui.dc_selected()
		if p.is_empty():
			return {}
		var cid: String = _garage_ui.dc_car_id()
		return {"p": p, "car_id": cid, "model": _stage.car_display.model_for(cid), "camera": _stage.camera}
	_gizmo.request_set.connect(func(vals: Dictionary) -> void: _garage_ui.dc_gizmo_set(vals))
	_gizmo.request_action.connect(func(act: String) -> void: _garage_ui.dc_gizmo_action(act))
	_gizmo.gesture_done.connect(func() -> void: _garage_ui.dc_gizmo_done())
	# تبويب الملصقات: الدوران التلقائي يتوقف والتحريك يدوي فقط + يظهر مربع التحكم
	_garage_ui.manual_camera.connect(func(on: bool) -> void:
		_gizmo.active = on
		if _stage != null and _stage.car_display != null:
			_stage.car_display.manual_only = on
		if _stage != null and on:
			_stage.free_cam = true)
	# داخل وضع التعديل: ممنوع تبديل السيارة (تختفي الأسهم)
	_garage_ui.edit_toggled.connect(func(open: bool) -> void:
		for a in _arrow_btns:
			a.visible = not open
		if _stage != null:
			_stage.free_cam = open)
	_cars_ui.visible = false
	_cars_ui.modulate.a = 0.0
	if _stage != null and _stage.car_display != null:
		_stage.car_display.car_changed.connect(func(id: String, label: String) -> void:
			_car_name.text = label
			_garage_ui.set_car_name(label)
			_garage_ui.set_car(id))
		_car_name.text = _stage.car_display.current_label()
		_garage_ui.set_car_name(_car_name.text)
		_garage_ui.set_car(_stage.car_display.current_id())


func _step_car(dir: int) -> void:
	if _stage == null or _stage.car_display == null:
		return
	if _garage_ui != null and _garage_ui.is_edit_open():
		return # التبديل ممنوع داخل وضع التعديل
	if dir > 0:
		_stage.car_display.next()
	else:
		_stage.car_display.prev()


func _fade_cars_ui(show_ui: bool, instant: bool) -> void:
	if _cars_tween != null and _cars_tween.is_valid():
		_cars_tween.kill()
	if instant:
		_cars_ui.visible = show_ui
		_cars_ui.modulate.a = 1.0 if show_ui else 0.0
		return
	if show_ui:
		_cars_ui.visible = true
	_cars_tween = create_tween()
	if show_ui:
		_cars_tween.tween_interval(CAM_MOVE_TIME * 0.5) # تظهر الأسهم بعد ما تقترب الكاميرا
	_cars_tween.tween_property(_cars_ui, "modulate:a", 1.0 if show_ui else 0.0, 0.4)
	if not show_ui:
		_cars_tween.tween_callback(func() -> void:
			if _mode != "cars":
				_cars_ui.visible = false)


## السحب في الكراج يحرّك زاوية الكاميرا حول السيارة (السيارة ثابتة) — تبديل السيارة بالأسهم فقط
func _cars_swipe(event: InputEvent) -> void:
	if _stage == null or _stage.car_display == null:
		return
	var cd = _stage.car_display
	# mouse wheel = zoom (desktop)
	if event is InputEventMouseButton and (event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		if event.pressed:
			_stage.zoom_by(0.92 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.08)
		return
	# two fingers = pinch zoom (fingers apart = closer); one finger = orbit sideways + camera height
	if event is InputEventScreenTouch:
		if event.pressed:
			_gp[event.index] = event.position
		else:
			_gp.erase(event.index)
		_gp_dist = _gp_pair_dist() if _gp.size() >= 2 else 0.0
	elif event is InputEventScreenDrag:
		_gp[event.index] = event.position
		if _gp.size() >= 2:
			var d := _gp_pair_dist()
			if _gp_dist > 8.0 and d > 8.0:
				_stage.zoom_by(_gp_dist / d)
			_gp_dist = d
			return   # two fingers: zoom only, the car does not orbit
	if event is InputEventScreenTouch or event is InputEventMouseButton:
		if event.pressed:
			cd.begin_drag()
		else:
			cd.end_drag()
		return
	var drag := (event is InputEventScreenDrag) or (event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
	if drag:
		cd.drag(event.relative.x)
		_stage.nudge_height(event.relative.y * 0.006)   # finger down = camera up


func _gp_pair_dist() -> float:
	var pts: Array = _gp.values()
	return (pts[0] as Vector2).distance_to(pts[1] as Vector2) if pts.size() >= 2 else 0.0
