extends "res://ui/profile/ProfileCore.gd"


# ───────────────────────────── الواجهة ─────────────────────────────

func _build_ui() -> void:
	var base_k := _k
	_k = base_k * HUD_SCALE
	# ---- الشريط العلوي ----
	var bar := ColorRect.new()
	bar.color = Color(0.0, 0.02, 0.05, 0.55)
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bar.anchor_right = 1.0
	bar.offset_bottom = 85.0 * _k
	add_child(bar)

	var back := _glyph_button("chevron_l", 60, 44, 24, 40, 90, 70)
	back.pressed.connect(_on_back_pressed)
	_title_lbl = _lbl("إعدادات البروفايل", 32, WHITE_SOFT)
	_place(_title_lbl, 145, 22, 460, 44)
	_top_nodes = [bar, back, _title_lbl]


	_build_left_panel()
	_build_right_panel()
	_build_mode_button()
	_k = base_k   # واجهة الكراج بالحجم الأصلي
	_build_cars_ui()
	_k = base_k * HUD_SCALE

	# ---- رسالة منبثقة ----
	_toast = PanelContainer.new()
	_toast.add_theme_stylebox_override("panel", _style(Color(0.02, 0.07, 0.10, 0.92), 18, CYAN_DIM, 1.5))
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_label = _lbl("", 22, WHITE_SOFT, HORIZONTAL_ALIGNMENT_CENTER)
	_toast_label.custom_minimum_size = Vector2(380, 40) * _k
	_toast.add_child(_toast_label)
	add_child(_toast)
	_toast.anchor_left = 0.5
	_toast.anchor_right = 0.5
	_toast.anchor_top = 0.0
	_toast.anchor_bottom = 0.0
	_toast.offset_left = -200.0 * _k
	_toast.offset_right = 200.0 * _k
	_toast.offset_top = 625.0 * _k
	_toast.offset_bottom = 685.0 * _k
	_toast.modulate.a = 0.0
	_k = base_k


func _build_left_panel() -> void:
	var pw := 412.0
	var lp := _panel(38, 112, pw, 603, false)
	_left_panel = lp
	_header(lp, pw, Icons.make("person", Vector2(34, 34) * _k, WHITE_SOFT), 52, 34, "الملف الشخصي", 96)

	# إطار الصورة الشخصية (رأس المجسم)
	var frame_bg := Panel.new()
	frame_bg.add_theme_stylebox_override("panel", _style(Color(0.02, 0.12, 0.25, 1.0), 14, Color(0, 0, 0, 0), 0))
	frame_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(frame_bg, 100, 95, 214, 218, false, lp)
	var avc := SubViewportContainer.new()
	avc.stretch = true
	avc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avc.clip_contents = true
	_place(avc, 103, 98, 208, 212, false, lp)
	avc.add_child(_avatar_vp)
	_avc = avc
	# صورة الملف الشخصي: تعبّي الإطار كاملاً (مقصوصة بنفس زوايا الإطار الدائرية) وتغطي معاينة الرأس لما تكون موجودة
	var pic_clip := Panel.new()
	pic_clip.add_theme_stylebox_override("panel", _style(Color(0.02, 0.12, 0.25, 1.0), 12, Color(0, 0, 0, 0), 0))
	pic_clip.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	pic_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(pic_clip, 103, 98, 208, 212, false, lp)
	_pic_clip = pic_clip
	_pic = TextureRect.new()
	_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pic_clip.add_child(_pic)
	var frame := Panel.new()
	var fs := _style(Color(0, 0, 0, 0), 14, CYAN, 3.0)
	fs.draw_center = false
	fs.shadow_color = Color(0.2, 0.9, 1.0, 0.35)
	fs.shadow_size = int(8 * _k)
	frame.add_theme_stylebox_override("panel", fs)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(frame, 100, 95, 214, 218, false, lp)

	# زر اختيار صورة (فوق الصورة)
	var pick := _flat_pick_button("صورة")
	_place(pick, 232, 262, 78, 46, false, lp)
	pick.pressed.connect(_pick_picture)
	_refresh_picture()

	_place(_lbl("اسم اللاعب", 23, Color(0.35, 0.85, 0.95), HORIZONTAL_ALIGNMENT_CENTER), 0, 335, pw, 40, false, lp)

	# حقل الاسم
	var box := Panel.new()
	box.add_theme_stylebox_override("panel", _style(Color(0.03, 0.08, 0.12, 0.92), 15, Color(0.35, 0.55, 0.65, 0.55), 1.5))
	_place(box, 34, 391, 348, 63, false, lp)
	_name_edit = LineEdit.new()
	_name_edit.text = _name
	_name_edit.max_length = 16
	_name_edit.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_name_edit.add_theme_font_override("font", _font)
	_name_edit.add_theme_font_size_override("font_size", maxi(10, int(30 * _k)))
	_name_edit.add_theme_color_override("font_color", WHITE_SOFT)
	_name_edit.add_theme_color_override("caret_color", CYAN)
	_name_edit.add_theme_color_override("selection_color", Color(0.2, 0.7, 0.8, 0.45))
	_name_edit.text_submitted.connect(func(_t: String): _emit_applied())
	var empty := StyleBoxEmpty.new()
	_name_edit.add_theme_stylebox_override("normal", empty)
	_name_edit.add_theme_stylebox_override("focus", empty)
	_name_edit.add_theme_stylebox_override("read_only", empty)
	_place(_name_edit, 18, 6, 272, 51, false, box)
	var pencil := _hit_button(317, 32, 56, 56, false, box)
	_center_child(pencil, Glyph.new("pencil", WHITE_SOFT, 3.0 * _k), 28, 28, 56, 56)
	pencil.pressed.connect(func():
		_name_edit.grab_focus()
		_name_edit.caret_column = _name_edit.text.length())

	var ok := _green_button("موافق")
	_place(ok, 39, 510, 336, 65, false, lp)
	ok.pressed.connect(func():
		_emit_applied()
		_close())


func _build_right_panel() -> void:
	var pw := 414.0
	var rp := _panel(1224, 112, pw, 603, true)
	_right_panel = rp
	_header(rp, pw, Glyph.new("hanger", WHITE_SOFT, 2.5 * _k), 51, 38, "المظهر", 92)

	# ---- الاسكنات ----
	_place(_lbl("الاسكنات", 22, WHITE_SOFT), 33, 98, 220, 40, false, rp)
	for i in range(5):
		var t := SkinThumb.new()
		t.tint = SKIN_TINTS[i]
		t.skin_id = SKIN_IDS[i]
		t.locked = SKIN_IDS[i] == &""
		t.is_ybot = (i == 0)
		t.order = i
		t.selected = (SKIN_IDS[i] == PP.skin_id)
		_skin_thumbs.append(t)
		_place(t, 40 + i * 67, 155, 62, 143, false, rp)
		if i == 0:
			_thumb0 = t
			t.tint = PP.COLORS[_color_idx]
			t.tapped.connect(func(): _choose_skin(&"ybot"))
		elif i == 1:
			t.tint = Color(0.32, 0.38, 0.34) # SWAT
			t.tapped.connect(func(): _choose_skin(&"swat"))
		elif SKIN_IDS[i] != &"":
			var sid: StringName = SKIN_IDS[i]
			t.tapped.connect(func(): _choose_skin(sid))
		else:
			t.add_child(_make_soon_pill())
			t.tapped.connect(func(): _show_toast("هذا السكن قريبا"))
	_place(Glyph.new("chevron_l", Color(0.35, 0.75, 0.85, 0.75), 2.5 * _k), 16, 212, 14, 28, false, rp)
	_place(Glyph.new("chevron_r", Color(0.35, 0.75, 0.85, 0.75), 2.5 * _k), 386, 212, 14, 28, false, rp)

	# ---- اللون ----
	_place(_lbl("اللون", 22, WHITE_SOFT), 33, 330, 220, 40, false, rp)
	var xs: Array[float] = [71, 124, 169, 214, 259, 304, 349]
	for i in range(PP.COLORS.size()):
		var d := ColorDot.new(PP.COLORS[i])
		d.selected = i == _color_idx
		_place(d, xs[i] - 26, 411 - 26, 52, 52, false, rp)
		var idx := i
		d.tapped.connect(func(): _choose_color(idx))
		_dots.append(d)
	_place(Glyph.new("chevron_l", Color(0.35, 0.75, 0.85, 0.75), 2.5 * _k), 16, 397, 14, 28, false, rp)
	_place(Glyph.new("chevron_r", Color(0.35, 0.75, 0.85, 0.75), 2.5 * _k), 386, 397, 14, 28, false, rp)

	var apply := _green_button("تطبيق التغييرات")
	_place(apply, 36, 510, 345, 65, false, rp)
	apply.pressed.connect(func():
		_emit_applied()
		_show_toast("تم تطبيق التغييرات"))


func _make_soon_pill() -> Control:
	var pill := Panel.new()
	pill.add_theme_stylebox_override("panel", _style(Color(0.0, 0.0, 0.0, 0.78), 12, Color(1.0, 0.80, 0.30, 0.85), 1.2))
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.size = Vector2(54, 26) * _k
	pill.position = Vector2(4, 58) * _k
	var l := _lbl("قريبا", 16, Color(1.0, 0.84, 0.35), HORIZONTAL_ALIGNMENT_CENTER)
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pill.add_child(l)
	return pill


# ───────────────────────────── زر السيارة والتنقل بين المشاهد ─────────────────────────────

func _build_mode_button() -> void:
	_mode_btn = Button.new()
	_mode_btn.focus_mode = Control.FOCUS_NONE
	_mode_btn.add_theme_font_override("font", _font)
	_mode_btn.add_theme_font_size_override("font_size", maxi(10, int(26 * _k)))
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		_mode_btn.add_theme_color_override(c, WHITE_SOFT)
	_mode_btn.add_theme_stylebox_override("normal", _style(Color(0.03, 0.20, 0.30, 0.92), 35, CYAN, 2.0))
	_mode_btn.add_theme_stylebox_override("hover", _style(Color(0.05, 0.30, 0.42, 0.95), 35, CYAN, 2.0))
	_mode_btn.add_theme_stylebox_override("pressed", _style(Color(0.02, 0.15, 0.22, 0.95), 35, CYAN, 2.0))
	_mode_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_mode_btn.pressed.connect(_on_mode_button)
	# تحت اللوحتين وفي منتصف الشاشة؛ أيقونة على الجهة اليسرى من النص
	_place(_mode_btn, 706, 690, 260, 70)   # أعلى قليلاً حتى يبقى داخل الشاشة بعد تكبير الواجهة
	_mode_glyph = Glyph.new("car", WHITE_SOFT, 3.0 * _k)
	_center_child(_mode_btn, _mode_glyph, 40, 32, 0, 0)
	_mode_glyph.position = Vector2(22, 19) * _k
	_update_mode_button()


func _update_mode_button() -> void:
	if _mode_btn == null:
		return
	var in_cars := _mode == "cars"
	_mode_btn.visible = not in_cars
	_mode_btn.text = "     رجوع" if in_cars else "     السيارات"
	_mode_glyph.kind = "chevron_l" if in_cars else "car"
	_mode_glyph.queue_redraw()
