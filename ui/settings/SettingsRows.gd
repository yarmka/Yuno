extends "res://ui/settings/SettingsLayout.gd"


func _section(parent: Control, text: String) -> void:
	var l := UI.label(text, 20, UI.ACCENT, true)
	l.custom_minimum_size = Vector2(0, 40)
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	parent.add_child(l)


func _card(parent: Control) -> VBoxContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_PASS
	pc.add_theme_stylebox_override("panel", UI.box(UI.SURFACE_2, 18, Color(1, 1, 1, 0.04), 1, 18, 8))
	parent.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	pc.add_child(v)
	return v


func _row_frame(parent: Control, text: String, hint: String = "") -> HBoxContainer:
	var h := HBoxContainer.new()
	h.custom_minimum_size = Vector2(0, 62)
	h.add_theme_constant_override("separation", 16)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_theme_constant_override("separation", 0)
	col.add_child(UI.label(text, 22))
	if not hint.is_empty():
		col.add_child(UI.label(hint, 15, UI.MUTED))
	h.add_child(col)
	parent.add_child(h)
	return h


func _divider(parent: Control) -> void:
	var d := ColorRect.new()
	d.color = Color(1, 1, 1, 0.06)
	d.custom_minimum_size = Vector2(0, 1)
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(d)


func _fmt(kind: String, v: float) -> String:
	match kind:
		"pct":
			return "%d%%" % int(round(v * 100.0))
		"m":
			return "%d م" % int(round(v))
		"deg":
			return "%+d°" % int(round(v))
		"x":
			return "%.2f×" % v
		_:
			return "%.2f" % v


func _row_slider(parent: Control, text: String, key: String, lo: float, hi: float, step: float, kind: String = "pct", hint: String = "") -> void:
	if parent.get_child_count() > 0:
		_divider(parent)
	var h := _row_frame(parent, text, hint)
	var val := UI.label("", 21, UI.MUTED, true)
	val.custom_minimum_size = Vector2(84, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.custom_minimum_size = Vector2(300, 44)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.focus_mode = Control.FOCUS_NONE
	UI.slider_style(s)
	s.value = float(GS.get_value(key))
	val.text = _fmt(kind, s.value)
	s.value_changed.connect(func(v: float) -> void:
		val.text = _fmt(kind, v)
		GS.set_value(key, v)
		_changed(key))
	h.add_child(s)
	h.add_child(val)
	_refreshers.append(func() -> void:
		s.set_value_no_signal(float(GS.get_value(key)))
		val.text = _fmt(kind, s.value))


func _row_toggle(parent: Control, text: String, key: String, hint: String = "") -> void:
	if parent.get_child_count() > 0:
		_divider(parent)
	var h := _row_frame(parent, text, hint)
	var c := CheckButton.new()
	c.focus_mode = Control.FOCUS_NONE
	c.button_pressed = bool(GS.get_value(key))
	c.custom_minimum_size = Vector2(90, 48)
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.toggled.connect(func(on: bool) -> void:
		GS.set_value(key, on)
		_changed(key))
	h.add_child(c)
	_refreshers.append(func() -> void: c.set_pressed_no_signal(bool(GS.get_value(key))))


## Row with the performance-log buttons: download the file to the device, or copy the text to the clipboard.
func _row_perf_log(parent: Control) -> void:
	_divider(parent)
	var h := _row_frame(parent, "ملف لوق الأداء")
	var status := UI.label("", 15, UI.MUTED)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	(h.get_child(0) as VBoxContainer).add_child(status)
	var state: Dictionary = {"linked": false}
	# the logger is looked up each time (it may be created after this screen); its messages (also the late ones, after the
	# system "save as" window) arrive through the signal, connected once
	var get_logger := func() -> Node:
		var lg: Node = get_tree().get_first_node_in_group("perf_logger") if is_inside_tree() else null
		if lg != null and not bool(state["linked"]):
			state["linked"] = true
			lg.connect("status_changed", func(m: String) -> void:
				if is_instance_valid(status):
					status.text = m)
		return lg
	var refresh_status := func() -> void:
		var lg: Node = get_logger.call()
		if lg == null:
			status.text = "PerfLogger غير موجود في main.tscn"
		elif String(lg.get("last_status")) != "":
			status.text = String(lg.get("last_status"))
		else:
			status.text = "فعّل التسجيل، العب شوي، ثم حمّل الملف"
	var b_dl := Button.new()
	b_dl.text = "تحميل اللوق"
	b_dl.focus_mode = Control.FOCUS_NONE
	b_dl.custom_minimum_size = Vector2(150, 48)
	b_dl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UI.style_button(b_dl, UI.ACCENT, 14)
	b_dl.pressed.connect(func() -> void:
		var lg: Node = get_logger.call()
		if lg != null:
			lg.call("download_log")
		refresh_status.call())
	h.add_child(b_dl)
	var b_cp := Button.new()
	b_cp.text = "نسخ"
	b_cp.focus_mode = Control.FOCUS_NONE
	b_cp.custom_minimum_size = Vector2(90, 48)
	b_cp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UI.style_button(b_cp, UI.SURFACE_3, 14)
	b_cp.pressed.connect(func() -> void:
		var lg: Node = get_logger.call()
		if lg != null:
			lg.call("copy_to_clipboard")
		refresh_status.call())
	h.add_child(b_cp)
	_refreshers.append(refresh_status)


## "Isolation test": closes the settings and measures what every part of the game costs (see PerfLogger.run_isolation_test).
func _row_iso_test(parent: Control) -> void:
	_divider(parent)
	var h := _row_frame(parent, "اختبار الأداء الشامل (3-5 دقائق)", "يطفي كل ميزة بالكامل (مع التصادم) واحدة واحدة ويقيس كلفتها، ثم يحفظ النتائج تلقائياً. قِف في مكان اللاق أولاً")
	var b := Button.new()
	b.text = "ابدأ الاختبار"
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(170, 48)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UI.style_button(b, UI.SURFACE_3, 14)
	b.pressed.connect(func() -> void:
		var lg: Node = get_tree().get_first_node_in_group("perf_logger")
		if lg == null or bool(lg.call("is_testing")):
			return
		close()
		lg.call("run_isolation_test"))
	h.add_child(b)


## "GPU scan": same idea as the isolation test but everything is ranked by GPU time and the result is written into the game log ([GPU SCAN]).
func _row_gpu_scan(parent: Control) -> void:
	_divider(parent)
	var h := _row_frame(parent, "فحص الـGPU الشامل (3-6 دقائق)", "يطفي كل شيدر ومجسم وضوء وكاميرا مرايا وإعداد رندر حبة حبة ويقيس كم يثقل على كرت الشاشة، ويكتب النتيجة في سجل اللعبة. قِف في مكان اللاق أولاً")
	var b := Button.new()
	b.text = "ابدأ فحص الـGPU"
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(170, 48)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UI.style_button(b, UI.SURFACE_3, 14)
	b.pressed.connect(func() -> void:
		var lg: Node = get_tree().get_first_node_in_group("perf_logger")
		if lg == null or bool(lg.call("is_testing")):
			return
		close()
		lg.call("run_gpu_scan"))
	h.add_child(b)


## Row of mutually exclusive buttons. `values` are what is stored (int); `labels` what is shown.
func _row_segment(parent: Control, text: String, key: String, labels: Array, values: Array, hint: String = "") -> void:
	if parent.get_child_count() > 0:
		_divider(parent)
	var h := _row_frame(parent, text, hint)
	var seg := HBoxContainer.new()
	seg.add_theme_constant_override("separation", 6)
	seg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var buttons: Array[Button] = []
	for i in range(labels.size()):
		var b := UI.button(String(labels[i]), UI.SURFACE_3, 18, 46, 12)
		b.custom_minimum_size = Vector2(76, 46)
		var value: Variant = values[i]
		b.pressed.connect(func() -> void:
			GS.set_value(key, value)
			_changed(key)
			_restyle_segment(buttons, values, key))
		seg.add_child(b)
		buttons.append(b)
	h.add_child(seg)
	_restyle_segment(buttons, values, key)
	_refreshers.append(func() -> void: _restyle_segment(buttons, values, key))


func _restyle_segment(buttons: Array[Button], values: Array, key: String) -> void:
	var cur: Variant = GS.get_value(key)
	for i in range(buttons.size()):
		UI.style_button(buttons[i], UI.ACCENT if values[i] == cur else UI.SURFACE_3, 12)
