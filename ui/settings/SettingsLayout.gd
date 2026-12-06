extends "res://ui/settings/SettingsInput.gd"


# ------------------------------------------------------------------ UI construction
func _build_ui() -> void:
	_root = Control.new()
	_root.name = "SettingsRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 14)
	_root.add_child(margin)
	# keep clear of notches / system bars
	var sa := DisplayServer.get_display_safe_area()
	var scr := DisplayServer.screen_get_size()
	if scr.x > 0 and sa.size.x > 0:
		var vis := get_viewport().get_visible_rect().size
		margin.add_theme_constant_override("margin_left", 14 + int(float(sa.position.x) / float(scr.x) * vis.x))
		margin.add_theme_constant_override("margin_right", 14 + int(float(scr.x - sa.end.x) / float(scr.x) * vis.x))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	margin.add_child(row)

	# ---- sidebar
	var side := PanelContainer.new()
	side.custom_minimum_size = Vector2(250, 0)
	side.add_theme_stylebox_override("panel", UI.box(SIDEBAR, 22, Color(1, 1, 1, 0.05), 1, 14, 14))
	row.add_child(side)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 10)
	side.add_child(sv)
	var back := UI.button("رجوع", UI.SURFACE_3, 22, 56)
	back.pressed.connect(close)
	back.set_meta(UiSfx.META_KIND, UiSfx.BACK)
	sv.add_child(back)
	var title := UI.label("الإعدادات", 34, UI.TEXT, true)
	title.custom_minimum_size = Vector2(0, 64)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sv.add_child(title)
	for tab in TABS:
		sv.add_child(_make_tab_button(tab))
	sv.add_child(UI.spacer(0, true))
	_reset_button = UI.button("استعادة الإعدادات الافتراضية", Color(0.30, 0.14, 0.15), 17, 52)
	_reset_button.pressed.connect(_on_reset_pressed)
	sv.add_child(_reset_button)

	# ---- content
	_content_holder = Control.new()
	_content_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content_holder.clip_contents = true
	row.add_child(_content_holder)

	_pages["graphics"] = _build_graphics_page()
	_pages["audio"] = _build_audio_page()
	_pages["controls"] = _build_controls_page()
	_pages["game"] = _build_game_page()
	_pages["errors"] = _build_errors_page()
	for id in _pages.keys():
		var page: Control = _pages[id]
		page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_content_holder.add_child(page)
		page.visible = false
	# soft press sounds on EVERY button of the screen (tabs, toggles, choices, presets, back, reset, tests)
	UiSfx.wire(_root, get_tree())


func _make_tab_button(tab: Dictionary) -> Button:
	var b := UI.button("", UI.SURFACE_2, 22, 68, 16)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 16
	h.offset_right = -10
	h.add_theme_constant_override("separation", 14)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := Icons.make(String(tab["icon"]), Vector2(30, 30), UI.MUTED)
	ic.name = "Icon"
	h.add_child(ic)
	var l := UI.label(String(tab["title"]), 24, UI.TEXT, true)
	l.name = "Text"
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	b.add_child(h)
	b.pressed.connect(_select_tab.bind(String(tab["id"])))
	_tab_buttons[String(tab["id"])] = b
	return b


## The errors tab and the performance tests exist only for the player named "yarm".
func _apply_dev_access() -> void:
	var dev: bool = PP.is_dev()
	var eb: Button = _tab_buttons.get("errors") as Button
	if eb != null:
		eb.visible = dev
	for n in _dev_nodes:
		if is_instance_valid(n):
			n.visible = dev


func _select_tab(id: String) -> void:
	if id == "errors" and not PP.is_dev():
		id = "graphics"
	_apply_dev_access()
	_current_tab = id
	for key in _pages.keys():
		(_pages[key] as Control).visible = key == id
	for key in _tab_buttons.keys():
		var b: Button = _tab_buttons[key]
		var active: bool = key == id
		UI.style_button(b, UI.ACCENT if active else UI.SURFACE_2, 16)
		var ic: Node = b.get_node_or_null("HBoxContainer/Icon")
		if ic != null and ic is Icons.IconView:
			(ic as Icons.IconView).tint = Color.WHITE if active else UI.MUTED
			(ic as Icons.IconView).queue_redraw()
	if id == "graphics":
		_apply_preview_settings()
		if _preview_view != null:
			_preview_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	elif _preview_view != null:
		_preview_view.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _on_reset_pressed() -> void:
	if _reset_armed <= 0.0:
		_reset_armed = 3.0
		_reset_button.text = "اضغط مرة أخرى للتأكيد"
		return
	_reset_armed = 0.0
	_reset_button.text = "استعادة الإعدادات الافتراضية"
	GS.reset_all()
	_dirty_time = -1.0
	GS.apply(get_tree())
	_apply_overlays()
	_apply_preview_settings()
	_refresh_all()


# ------------------------------------------------------------------ row builders
func _make_page() -> Array:
	## returns [page root, VBox to fill]
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 10)
	scroll.add_child(box)
	return [scroll, box]
