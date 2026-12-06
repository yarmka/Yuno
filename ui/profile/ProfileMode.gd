extends "res://ui/profile/ProfileBuild.gd"


func _on_mode_button() -> void:
	if _mode == "cars":
		_ask_save_then(func() -> void: _set_mode("character"))
	else:
		_set_mode("cars")


## زر الرجوع العلوي: من منطقة السيارات يرجع للشخصية، ومن الشخصية يغلق الصفحة.
func _on_back_pressed() -> void:
	if _garage_ui != null and _garage_ui.is_edit_open():
		# قبل ما تطلع من التعديل: لو فيه تغييرات يسأل هل تحفظ؟
		_ask_save_then(func() -> void:
			if _garage_ui != null:
				_garage_ui.close_edit())
	elif _mode == "cars":
		_ask_save_then(func() -> void: _set_mode("character"))
	else:
		_close()


func _look_pending() -> bool:
	return PlateText.has_pending() or GlassTint.has_pending() or CarLook.has_pending() or CarDecals.has_pending()


## لو فيه تعديلات غير محفوظة يسأل (حفظ / عدم الحفظ / رجوع) ثم ينفذ after؛ وإلا ينفذ مباشرة
func _ask_save_then(after: Callable) -> void:
	if not _look_pending():
		after.call()
		return
	_show_save_dialog(after)


## يلغي كل المسودات ويرجّع شكل السيارات المعروضة للمحفوظ
func _discard_look() -> void:
	var ids: Array = PlateText.pending_ids()
	for id in GlassTint.pending_ids() + CarLook.pending_ids() + CarDecals.pending_ids():
		if not ids.has(id):
			ids.append(id)
	PlateText.discard()
	GlassTint.discard()
	CarLook.discard()
	CarDecals.discard()
	if _stage != null and _stage.car_display != null:
		for id in ids:
			_stage.car_display.reset_look(String(id))


func _commit_look() -> void:
	PlateText.commit()
	GlassTint.commit()
	CarLook.commit()
	CarDecals.commit()


func _show_save_dialog(after: Callable) -> void:
	if _save_dlg != null and is_instance_valid(_save_dlg):
		return
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	_save_dlg = dim
	var box := Panel.new()
	var bs := _style(PANEL_BG.lightened(0.04), 22, CYAN_DIM, 2.0)
	bs.bg_color.a = 0.97
	box.add_theme_stylebox_override("panel", bs)
	box.anchor_left = 0.5
	box.anchor_right = 0.5
	box.anchor_top = 0.5
	box.anchor_bottom = 0.5
	box.offset_left = -300 * _k
	box.offset_right = 300 * _k
	box.offset_top = -170 * _k
	box.offset_bottom = 170 * _k
	dim.add_child(box)
	var title := _lbl("حفظ التعديلات؟", 36, WHITE_SOFT, HORIZONTAL_ALIGNMENT_CENTER)
	title.anchor_right = 1.0
	title.offset_top = 22 * _k
	title.offset_bottom = 82 * _k
	box.add_child(title)
	var msg := _lbl("لو حفظت، أي سيارة تطلبها في اللعبة تجيك بنفس هذا الشكل (اللاعبين الثانيين يشوفون سيارتك بتعديلاتك).", 21, Color(0.75, 0.86, 0.92), HORIZONTAL_ALIGNMENT_CENTER)
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg.anchor_right = 1.0
	msg.offset_left = 28 * _k
	msg.offset_right = -28 * _k
	msg.offset_top = 84 * _k
	msg.offset_bottom = 188 * _k
	box.add_child(msg)
	var close_dlg := func() -> void:
		if _save_dlg != null and is_instance_valid(_save_dlg):
			_save_dlg.queue_free()
		_save_dlg = null
	var mk := func(text_value: String, bg: Color, fg: Color, x: float, w: float) -> Button:
		var b := Button.new()
		b.text = text_value
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_override("font", _font)
		b.add_theme_font_size_override("font_size", maxi(8, int(24 * _k)))
		for st in ["font_color", "font_hover_color", "font_pressed_color"]:
			b.add_theme_color_override(st, fg)
		b.add_theme_stylebox_override("normal", _style(bg, 15, Color(1, 1, 1, 0.35), 1.5))
		b.add_theme_stylebox_override("hover", _style(bg.lightened(0.12), 15, Color(1, 1, 1, 0.5), 1.5))
		b.add_theme_stylebox_override("pressed", _style(bg.darkened(0.15), 15, Color(1, 1, 1, 0.35), 1.5))
		b.anchor_top = 1.0
		b.anchor_bottom = 1.0
		b.offset_top = -86 * _k
		b.offset_bottom = -22 * _k
		b.offset_left = x * _k
		b.offset_right = (x + w) * _k
		box.add_child(b)
		return b
	var save_b: Button = mk.call("حفظ", GREEN, DARK_TEXT, 24.0, 170.0)
	var drop_b: Button = mk.call("عدم الحفظ", Color(0.85, 0.28, 0.30), Color.WHITE, 214.0, 190.0)
	var back_b: Button = mk.call("رجوع", Color(0.16, 0.24, 0.30), WHITE_SOFT, 424.0, 152.0)
	save_b.pressed.connect(func() -> void:
		_commit_look()
		close_dlg.call()
		_show_toast("تم حفظ التعديلات")
		after.call())
	drop_b.pressed.connect(func() -> void:
		_discard_look()
		close_dlg.call()
		after.call())
	back_b.pressed.connect(func() -> void: close_dlg.call())


## ينقل الكاميرا بسلاسة بين مشهد الشخصية ومنطقة السيارات، ويخفي لوحات البروفايل أثناء مشهد السيارات.
func _set_mode(mode: String, instant := false) -> void:
	if mode == _mode and not instant:
		return
	_mode = mode
	_dragging = false
	if mode != "cars" and _garage_ui != null:
		_garage_ui.close_edit()
	for n in _top_nodes:
		n.visible = (mode != "cars")
	garage_changed.emit(mode == "cars")
	if _stage != null:
		_stage.show_view(mode, 0.0 if instant else CAM_MOVE_TIME)
	_fade_panels(mode == "character", instant)
	_fade_cars_ui(mode == "cars", instant)
	_update_mode_button()


func _fade_panels(show_panels: bool, instant: bool) -> void:
	if _panels_tween != null and _panels_tween.is_valid():
		_panels_tween.kill()
	var panels: Array = []
	for p in [_left_panel, _right_panel]:
		if p != null:
			panels.append(p)
	if instant:
		for p in panels:
			p.modulate.a = 1.0 if show_panels else 0.0
			p.visible = show_panels
		return
	if show_panels:
		for p in panels:
			p.visible = true
	_panels_tween = create_tween().set_parallel(true)
	for p in panels:
		_panels_tween.tween_property(p, "modulate:a", 1.0 if show_panels else 0.0, 0.45 if show_panels else 0.35)
	if not show_panels:
		_panels_tween.chain().tween_callback(func() -> void:
			if _mode == "cars":
				for p in panels:
					p.visible = false)
