extends "res://ui/car_edit/CarEditCore.gd"

const CarPerf := preload("res://vehicles/physics/CarPerf.gd")


func _group_root() -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(c)
	return c


func is_edit_open() -> bool:
	return _sel_tab >= 0


func set_car_name(t: String) -> void:
	if _car_lbl != null:
		_car_lbl.text = t


## يملأ الإحصائيات من بيانات السيارة الحقيقية (ثوابت CarVehicle + PROFILES) — السرعة بنفس رقم العداد داخل اللعبة
func set_car(id: String) -> void:
	if id != _car_id:
		_dc_sel = -1
	_car_id = id
	var prof: Dictionary = CarVehicle.PROFILES.get(id, CarVehicle.PROFILES["bmw"])
	var mass: float = float(prof.get("mass", CarVehicle.MASS))
	var hp: float = float(prof.get("power", CarVehicle.ENGINE_POWER)) / 735.5
	var est: Dictionary = CarPerf.estimate(prof)   # 0-100 km/h from the same model the driving code uses
	var t100: float = float(est["t100"])
	var grip: float = (float(prof.get("grip_f", CarVehicle.GRIP_FRONT)) + float(prof.get("grip_r", CarVehicle.GRIP_REAR))) * 0.5
	var brake: float = minf(float(prof.get("brake", CarVehicle.BRAKE_FORCE)) * 4.0 / mass, grip * 9.8)   # ABS: never more than the tyres hold
	var length: float = float(prof["length"])
	var wheelbase: float = float(prof["wheelbase"])
	var top: float = float(prof.get("top_kmh", float(prof.get("max_speed", CarVehicle.MAX_SPEED)) * 3.6))   # top_kmh = real top speed of the car (max_speed is only the engine fade constant)
	var awd: bool = bool(prof["awd"])
	var vals: Array = [
		["%d حصان" % roundi(hp), hp / 600.0],
		[("%.1f ث" % t100) if t100 > 0.0 else "—", clampf((12.0 - t100) / 9.0, 0.0, 1.0) if t100 > 0.0 else 0.05],
		["%.2f" % grip, grip / 2.0],
		["%.1f م/ث²" % brake, brake / 25.0],
		["%.2f م" % length, length / 6.0],
		["%.2f م" % wheelbase, wheelbase / 3.5],
	]
	for i in range(vals.size()):
		_stat_vals[i].text = vals[i][0]
		var f: Panel = _stat_fills[i]
		f.offset_right = f.offset_left + 70.0 * _k * clampf(float(vals[i][1]), 0.05, 1.0)
	_box_vals[0].text = str(roundi(mass))
	_box_vals[1].text = str(roundi(hp))
	_box_vals[2].text = str(roundi(top))
	if String(prof.get("drive", "rwd")) == "fwd":
		_badge_lbl.text = "FWD"
	elif bool(prof.get("awd_always", false)):
		_badge_lbl.text = "AWD"
	else:
		_badge_lbl.text = "RWD / AWD" if awd else "RWD"


# ───────────────────────────── مساعدات ─────────────────────────────

func _style(bg: Color, radius: float, border: Color, bw: float) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(int(radius * _k))
	s.set_border_width_all(maxi(0, int(bw * _k)))
	s.border_color = border
	s.anti_aliasing = true
	return s


func _lbl(t: String, px: float, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", maxi(8, int(px * _k)))
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## وضع مطلق بوحدات المرجع. rt=true: يثبّت العنصر على الحافة اليمنى للشاشة (الإحداثي x يبقى من اليسار بوحدات المرجع)
func _put(c: Control, x: float, y: float, w: float, h: float, parent: Control = null, rt := false) -> void:
	var host: Control = parent if parent != null else self
	host.add_child(c)
	if rt:
		c.anchor_left = 1.0
		c.anchor_right = 1.0
		c.offset_left = (x - REF_W) * _k
		c.offset_right = (x + w - REF_W) * _k
	else:
		c.anchor_left = 0.0
		c.anchor_right = 0.0
		c.offset_left = x * _k
		c.offset_right = (x + w) * _k
	c.anchor_top = 0.0
	c.anchor_bottom = 0.0
	c.offset_top = y * _k
	c.offset_bottom = (y + h) * _k


func _panel(bg: Color, radius: float, border: Color, bw: float) -> Panel:
	var p := Panel.new()
	p.add_theme_stylebox_override("panel", _style(bg, radius, border, bw))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _icon(kind: String, col: Color, w := 3.0) -> IconBox:
	var ic := IconBox.new(kind, col, w * _k)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return ic


# ───────────────────────────── أعلى اليسار: رجوع + الكراج + أيقونات ─────────────────────────────

func _build_back() -> void:
	var bb := BackBox.new(_font, _k)
	_put(bb, 24, 12, 84, 78)
	bb.tapped.connect(func() -> void: back_pressed.emit())
	var tag := _panel(Color(0.05, 0.05, 0.06, 0.88), 3, Color(0, 0, 0, 0), 0)
	_put(tag, 112, 12, 210, 78)
	_put(_lbl("الكراج", 36, WHITE, HORIZONTAL_ALIGNMENT_CENTER), 112, 12, 210, 78)


func _build_left_icons() -> void:
	for i in range(2):
		var b := _panel(DARK if i == 0 else Color(0.92, 0.12, 0.32, 0.96), 5, LINE if i == 0 else Color(0, 0, 0, 0), 1.5)
		_put(b, 30, 108 + i * 82, 68, 68)
		var ic := _icon("carview" if i == 0 else "carexit", WHITE, 3.0)
		ic.position = Vector2(11, 11) * _k
		ic.size = Vector2(46, 46) * _k
		b.add_child(ic)


# ───────────────────────────── يمين: المستوى + تطوير + الإحصائيات ─────────────────────────────

func _build_stats() -> void:
	var pw := 350.0
	var x := REF_W - 16.0 - pw
	var lvl := _panel(DARK, 4, LINE, 1.5)
	_put(lvl, x, 12, 108, 72, _main, true)
	var wi := _icon("steer", YELLOW, 3.0)
	wi.position = Vector2(10, 16) * _k
	wi.size = Vector2(40, 40) * _k
	lvl.add_child(wi)
	var ln := _lbl("18", 34, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	ln.position = Vector2(52, 10) * _k
	ln.size = Vector2(54, 52) * _k
	lvl.add_child(ln)
	var up := Button.new()
	up.focus_mode = Control.FOCUS_NONE
	up.text = "تطوير"
	up.add_theme_font_override("font", _font)
	up.add_theme_font_size_override("font_size", maxi(10, int(34 * _k)))
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		up.add_theme_color_override(c, Color(0.07, 0.07, 0.04))
	up.add_theme_stylebox_override("normal", _style(YELLOW, 4, Color(0, 0, 0, 0), 0))
	up.add_theme_stylebox_override("hover", _style(YELLOW.lightened(0.12), 4, Color(0, 0, 0, 0), 0))
	up.add_theme_stylebox_override("pressed", _style(YELLOW.darkened(0.12), 4, Color(0, 0, 0, 0), 0))
	up.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_put(up, x + 114, 12, pw - 114, 72, _main, true)

	var head := _panel(TEAL, 2, Color(0, 0, 0, 0), 0)
	_put(head, x, 90, pw, 56, _main, true)
	var em := _panel(Color(0, 0, 0, 0), 3, Color(0.7, 1.0, 0.95, 0.9), 2.0)
	_put(em, 10, 11, 38, 34, head)
	_car_lbl = _lbl("", 22, WHITE)
	_put(_car_lbl, 58, 0, 170, 56, head)
	var badge := _panel(PURPLE, 2, Color(0, 0, 0, 0), 0)
	_put(badge, pw - 132, 8, 124, 40, head)
	_badge_lbl = _lbl("", 21, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_badge_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	badge.add_child(_badge_lbl)

	var main := _panel(Color(0.05, 0.05, 0.06, 0.82), 0, Color(0, 0, 0, 0), 0)
	_put(main, x, 146, pw, 408, _main, true)
	for i in range(STAT_NAMES.size()):
		var y := 6.0 + i * 47.0
		_put(_lbl(STAT_NAMES[i], 20, WHITE), 12, y, 140, 42, main)
		var tr := _panel(Color(1, 1, 1, 0.14), 1, Color(0, 0, 0, 0), 0)
		_put(tr, 150, y + 19, 86, 5, main)
		var fl := _panel(WHITE, 1, Color(0, 0, 0, 0), 0)
		_put(fl, 150, y + 19, 86, 5, main)
		_stat_fills.append(fl)
		var vl := _lbl("", 19, WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
		_put(vl, 232, y, 108, 42, main)
		_stat_vals.append(vl)
		var sep := ColorRect.new()
		sep.color = Color(1, 1, 1, 0.08)
		sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_put(sep, 10, y + 45, pw - 20, 1, main)
	var boxes: Array = [["kg", "كجم"], ["engine", "حصان"], ["gauge", "كم/س"]]
	for i in range(3):
		var bx := _panel(Color(1, 1, 1, 0.07), 3, Color(1, 1, 1, 0.10), 1.0)
		_put(bx, 8 + i * 113, 296, 108, 102, main)
		var ic := _icon(boxes[i][0], WHITE, 2.8)
		ic.position = Vector2(34, 8) * _k
		ic.size = Vector2(40, 34) * _k
		bx.add_child(ic)
		var big := _lbl("", 27, WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		_put(big, 0, 42, 108, 34, bx)
		_box_vals.append(big)
		_put(_lbl(boxes[i][1], 17, MUTED, HORIZONTAL_ALIGNMENT_CENTER), 0, 76, 108, 24, bx)


# ───────────────────────────── أسفل: التبويبات + زر قائمة السيارات ─────────────────────────────

func _build_tabs() -> void:
	var tw := 200.0
	var gap := 3.0
	var x0 := 84.0
	for i in range(TABS.size()):
		var t := TabBtn.new(TABS[i][0], TABS[i][1], _font, _k)
		_put(t, x0 + i * (tw + gap), 822, tw, 100, _main)
		var idx := i
		t.tapped.connect(func() -> void: _open_edit(idx))


func _build_list_button() -> void:
	var b := ListBtn.new(_font, _k)
	_put(b, 1564, 826, 92, 96, _main, true)


# ───────────────────────────── وضع التعديل: شريط الخيارات + قائمة يمين ─────────────────────────────

func _build_edit() -> void:
	# الشريط السفلي (يتحرك بالسحب)
	_edit_bar = Panel.new()
	_edit_bar.add_theme_stylebox_override("panel", _style(Color(0.04, 0.04, 0.05, 0.88), 4, LINE, 1.5))
	_edit_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_put(_edit_bar, 84, 738, 1180, 186, _edit)
	var top := ColorRect.new()
	top.color = YELLOW
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_put(top, 0, 0, 1180, 4, _edit_bar)
	var sc := ScrollContainer.new()
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	sc.scroll_deadzone = 12
	_put(sc, 14, 14, 1152, 160, _edit_bar)
	_tiles_sc = sc
	_tiles_row = HBoxContainer.new()
	_tiles_row.add_theme_constant_override("separation", int(12 * _k))
	sc.add_child(_tiles_row)

	# القائمة اليمنى (تنزل من فوق)
	var pw := 370.0
	_edit_panel = Panel.new()
	_edit_panel.add_theme_stylebox_override("panel", _style(Color(0.05, 0.05, 0.06, 0.90), 4, LINE, 1.5))
	_edit_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_put(_edit_panel, REF_W - 16.0 - pw, 12, pw, 912, _edit, true)
	var hd := ColorRect.new()
	hd.color = Color(1, 1, 1, 0.06)
	hd.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_put(hd, 0, 0, pw, 80, _edit_panel)
	_opts_icon = _icon("wheel", YELLOW, 3.0)
	_put(_opts_icon, 16, 16, 48, 48, _edit_panel)
	_opts_title = _lbl("", 30, WHITE)
	_put(_opts_title, 74, 0, pw - 84, 80, _edit_panel)
	var yl := ColorRect.new()
	yl.color = YELLOW
	yl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_put(yl, 0, 78, pw, 4, _edit_panel)
	var osc := ScrollContainer.new()
	osc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	osc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	osc.scroll_deadzone = 12
	_put(osc, 6, 90, pw - 12, 816, _edit_panel)
	_opts_sc = osc
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", int(10 * _k))
	m.add_theme_constant_override("margin_right", int(10 * _k))
	m.add_theme_constant_override("margin_bottom", int(16 * _k))
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	osc.add_child(m)
	_opts_vbox = VBoxContainer.new()
	_opts_vbox.add_theme_constant_override("separation", int(10 * _k))
	_opts_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_child(_opts_vbox)
