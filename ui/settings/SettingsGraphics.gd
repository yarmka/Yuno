extends "res://ui/settings/SettingsRows.gd"


# ------------------------------------------------------------------ pages
func _build_graphics_page() -> Control:
	var holder := HBoxContainer.new()
	holder.add_theme_constant_override("separation", 14)
	var pg := _make_page()
	var scroll: ScrollContainer = pg[0]
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box: VBoxContainer = pg[1]
	holder.add_child(scroll)

	# preset row
	_section(box, "جودة الرسوميات (رفع الجودة إلى مستوى AAA)")
	var pc := _card(box)
	var pr := HBoxContainer.new()
	pr.add_theme_constant_override("separation", 8)
	pr.custom_minimum_size = Vector2(0, 74)
	for i in range(GS.PRESET_NAMES.size()):
		var b := UI.button(GS.PRESET_NAMES[i], UI.SURFACE_3, 17, 54, 14)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if i == GS.PRESET_CUSTOM:
			b.disabled = true # "custom" is picked automatically when a value is changed by hand
		b.pressed.connect(_on_preset_pressed.bind(i))
		pr.add_child(b)
		_preset_buttons.append(b)
	pc.add_child(pr)

	_section(box, "الدقة والحواف")
	var c1 := _card(box)
	_row_slider(c1, "دقة العرض ثلاثي الأبعاد", "render_scale", 0.4, 1.0, 0.05, "pct", "أقل = أداء أعلى")
	_row_segment(c1, "تكبير الصورة", "upscaler", ["عادي", "FSR"], [0, 1], "FSR يحسّن الحدة عند خفض الدقة")
	_row_segment(c1, "تنعيم الحواف MSAA", "msaa", ["إيقاف", "2x", "4x", "8x"], [0, 1, 2, 3])
	_row_toggle(c1, "تنعيم FXAA", "fxaa")

	_section(box, "الظلال")
	var c2 := _card(box)
	_row_segment(c2, "جودة الظلال", "shadow_quality", ["إيقاف", "منخفضة", "متوسطة", "عالية", "ألترا"], [0, 1, 2, 3, 4], "إيقاف الظلال يرفع الأداء كثيراً")
	_row_slider(c2, "مسافة الظلال", "shadow_distance", 20.0, 200.0, 5.0, "m")

	_section(box, "التفاصيل")
	var c3 := _card(box)
	_row_segment(c3, "فلترة الخامات", "anisotropy", ["إيقاف", "2x", "4x", "8x", "16x"], [0, 1, 2, 3, 4])
	_row_segment(c3, "تفاصيل المجسمات", "mesh_detail", ["منخفض", "متوسط", "عالٍ", "ألترا"], [0, 1, 2, 3])
	_row_slider(c3, "مسافة الرؤية", "view_distance", 80.0, 1000.0, 10.0, "m")
	_row_slider(c3, "كثافة الغابة والعشب", "foliage", 0.3, 1.0, 0.05, "pct", "أقل = أداء أعلى (الأشجار والعشب أثقل شيء على كرت الشاشة)")

	_section(box, "المؤثرات البصرية")
	var c4 := _card(box)
	_row_toggle(c4, "التوهج (Bloom)", "glow")
	_row_slider(c4, "شدة التوهج", "glow_strength", 0.0, 1.5, 0.05, "pct")
	_row_segment(c4, "مؤثرات السماء والواقعية", "sky_fx", ["منخفضة", "متوسطة", "عالية"], [0, 1, 2], "أشعة الشمس، انعكاس المباني ولمعة الطلاء، الضباب، الجمر، رذاذ الماء. أقل = أداء أعلى")
	_row_toggle(c4, "الضباب", "fog")
	_row_toggle(c4, "إزالة تدرجات الألوان (Debanding)", "debanding")
	_row_slider(c4, "التعتيم السينمائي للأطراف", "vignette", 0.0, 0.8, 0.05, "pct")
	_row_slider(c4, "الفلتر السينمائي", "cinematic", 0.0, 1.0, 0.05, "pct")

	_section(box, "الألوان")
	var c5 := _card(box)
	_row_slider(c5, "السطوع", "brightness", 0.7, 1.4, 0.02, "x")
	_row_slider(c5, "التباين", "contrast", 0.8, 1.4, 0.02, "x")
	_row_slider(c5, "التشبّع", "saturation", 0.6, 1.5, 0.02, "x")

	_section(box, "الأداء")
	var c6 := _card(box)
	_row_segment(c6, "حد الإطارات", "fps_limit", ["30", "45", "60", "90", "120", "حر"], [30, 45, 60, 90, 120, 0])
	_row_segment(c6, "دقة الفيزياء", "physics_hz", ["30", "60", "90", "120"], [30, 60, 90, 120])
	_row_toggle(c6, "المزامنة العمودية (VSync)", "vsync")
	_row_toggle(c6, "دقة ديناميكية", "dynamic_res", "تخفض الدقة تلقائياً عند هبوط الإطارات")
	_row_toggle(c6, "عرض عدّاد الإطارات", "show_fps")
	var dev_box := VBoxContainer.new()   # performance log + tests: only for the player named "yarm"
	dev_box.add_theme_constant_override("separation", 2)
	c6.add_child(dev_box)
	_divider(dev_box)
	_row_toggle(dev_box, "قياس FPS نظيف (بدون أي قياس GPU)", "clean_fps", "يحسب الإطارات من الزمن الحقيقي فقط ويوقف كل أدوات القياس والتسجيل. استعمله على نسخة Release")
	_row_toggle(dev_box, "تسجيل الأداء (آخر دقيقتين)", "perf_log", "يسجّل FPS والرسم والذاكرة والتقطيعات، وتحمّله كملف")
	_row_perf_log(dev_box)
	_row_iso_test(dev_box)
	_row_gpu_scan(dev_box)
	dev_box.visible = PP.is_dev()
	_dev_nodes.append(dev_box)
	box.add_child(UI.spacer(30))

	holder.add_child(_build_preview())
	return holder


func _build_preview() -> Control:
	_preview_panel = PanelContainer.new()
	_preview_panel.custom_minimum_size = Vector2(380, 0)
	_preview_panel.add_theme_stylebox_override("panel", UI.box(UI.SURFACE_2, 22, Color(1, 1, 1, 0.08), 1, 8, 8))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_preview_panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_child(Icons.make("camera", Vector2(26, 26), UI.ACCENT))
	var t := UI.label("  معاينة مباشرة", 22, UI.TEXT, true)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	v.add_child(head)

	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	svc.custom_minimum_size = Vector2(0, 220)
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(svc)
	_preview_view = SubViewport.new()
	_preview_view.handle_input_locally = false
	_preview_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_preview_view.size = Vector2i(380, 260)
	svc.add_child(_preview_view)
	_preview_cam = Camera3D.new()
	_preview_cam.fov = 60.0
	_preview_cam.near = 0.05
	_preview_view.add_child(_preview_cam)
	# share the running world: same sun, same environment, same player, so every change is visible
	_preview_view.world_3d = get_viewport().world_3d
	_preview_cam.current = true

	_preview_info = UI.label("", 17, UI.MUTED)
	_preview_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_preview_info.custom_minimum_size = Vector2(0, 92)
	v.add_child(_preview_info)
	return _preview_panel


func _apply_preview_settings() -> void:
	if _preview_view == null:
		return
	GS.apply_viewport(_preview_view, true)
	_preview_cam.far = float(GS.get_value("view_distance"))
	_preview_cam.fov = 60.0


func _update_preview(delta: float) -> void:
	if _preview_cam == null:
		return
	_preview_angle += delta * 0.35
	var focus := Vector3(0.0, 1.1, 20.0)
	var players: Array[Node] = get_tree().get_nodes_in_group("player")
	if not players.is_empty() and players[0] is Node3D:
		focus = (players[0] as Node3D).global_position + Vector3(0.0, 1.1, 0.0)
	var pos := focus + Vector3(sin(_preview_angle) * 3.4, 0.55, cos(_preview_angle) * 3.4)
	_preview_cam.global_position = pos
	_preview_cam.look_at(focus, Vector3.UP)
	var vp := _preview_view.size
	var shown := Vector2(vp) * clampf(float(GS.get_value("render_scale")), 0.4, 1.0)
	var shadow_names: Array[String] = ["بدون ظلال", "ظلال منخفضة", "ظلال متوسطة", "ظلال عالية", "ظلال ألترا"]
	var msaa_names: Array[String] = ["بدون MSAA", "MSAA 2x", "MSAA 4x", "MSAA 8x"]
	_preview_info.text = "%s  |  %d×%d\n%s  |  %s%s\nالنمط: %s" % [
		"FPS %d" % int(Engine.get_frames_per_second()),
		int(shown.x), int(shown.y),
		shadow_names[clampi(int(GS.get_value("shadow_quality")), 0, 4)],
		msaa_names[clampi(int(GS.get_value("msaa")), 0, 3)],
		" + FXAA" if bool(GS.get_value("fxaa")) else "",
		GS.PRESET_NAMES[clampi(int(GS.get_value("preset")), 0, GS.PRESET_NAMES.size() - 1)],
	]


func _on_preset_pressed(i: int) -> void:
	GS.apply_preset(i)
	GS.apply(get_tree())
	_apply_overlays()
	_apply_preview_settings()
	_refresh_all()
	_dirty_time = 0.0


func _update_preset_buttons() -> void:
	var cur: int = int(GS.get_value("preset"))
	for i in range(_preset_buttons.size()):
		var b := _preset_buttons[i]
		UI.style_button(b, UI.ACCENT if i == cur else UI.SURFACE_3, 14)
		if i == GS.PRESET_CUSTOM:
			b.disabled = cur != GS.PRESET_CUSTOM
			b.modulate.a = 1.0 if cur == GS.PRESET_CUSTOM else 0.35
