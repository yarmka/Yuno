extends "res://ui/profile/ProfileCars.gd"


# ───────────────────────────── الأفعال ─────────────────────────────

func _choose_color(i: int) -> void:
	_color_idx = i
	for k in range(_dots.size()):
		_dots[k].selected = k == i
		_dots[k].queue_redraw()
	_thumb0.tint = PP.COLORS[i]
	_thumb0.queue_redraw()
	# يُحفظ فوراً (والكراج يتحدّث لحظياً عبر profile_listeners) ويتغير لون اللاعب داخل اللعبة نفسها (بالاسم المحفوظ سابقاً حتى تضغط موافق)
	PP.commit(PP.player_name, i)


func _choose_skin(id: StringName) -> void:
	for k in range(_skin_thumbs.size()):
		_skin_thumbs[k].selected = (SKIN_IDS[k] == id)
		_skin_thumbs[k].queue_redraw()
	PP.set_skin(id) # يُحفظ فوراً ويتبدل مجسم اللاعب (داخل اللعبة وفي الكراج)


func _emit_applied() -> void:
	var n := _name_edit.text.strip_edges()
	if n.is_empty():
		n = "Player"
		_name_edit.text = n
	_name = n
	PP.commit(n, _color_idx) # يحفظ الملف ويحدّث الاسم واللون في كل اللعبة
	applied.emit(n, _color_idx)


func _close() -> void:
	commit_now()
	closed.emit() # الشاشة الرئيسية هي التي تنقلك للصفحة السابقة بحركة


## يحفظ الاسم المكتوب واللون الحالي (يُستدعى عند الخروج من الصفحة بأي طريقة).
func commit_now() -> void:
	if _look_pending():
		_discard_look()   # خروج بدون تأكيد حفظ: التعديلات غير المحفوظة تنمسح
	if _name_edit == null:
		return
	PP.commit(_name_edit.text.strip_edges(), _color_idx)


## يُستدعى كل مرة تُفتح فيها الصفحة: الشاشة محمّلة مسبقاً فنحدّث الاسم واللون فقط.
func refresh_from_profile() -> void:
	if _name_edit == null:
		return
	if _mode != "character":
		_set_mode("character", true) # نرجع دائماً لمشهد الشخصية عند فتح الصفحة
	UiFx.attach_buttons(self)
	UiFx.stagger(self, 0.08, true)
	_name_edit.text = PP.player_name
	_choose_color(clampi(PP.color_index, 0, PP.COLORS.size() - 1))
	_choose_skin(PP.skin_id)


func _toggle_fullscreen() -> void:
	var mode := DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func _show_toast(msg: String) -> void:
	_toast_label.text = msg
	if _toast_tween and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.4)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.4)


func _on_stage_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_touch_ms = Time.get_ticks_msec()
	elif (event is InputEventMouseButton or event is InputEventMouseMotion) and Time.get_ticks_msec() - _touch_ms < 400:
		return
	# مشهد الشخصية: السحب يدوّر الشخصية. مشهد السيارات: السحب يبدّل السيارة.
	if _mode == "cars":
		_cars_swipe(event)
		return
	if _mode != "character" or _stage == null or not is_instance_valid(_stage.character):
		return
	var ch: GarageCharacter = _stage.character
	var drag := (event is InputEventScreenDrag) or (event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
	if drag:
		ch.rotation.y += event.relative.x * 0.01
		_dragging = true
	elif _dragging and ((event is InputEventScreenTouch and not event.pressed) or (event is InputEventMouseButton and not event.pressed)):
		_dragging = false
		ch.rotation.y = wrapf(ch.rotation.y - _char_base_yaw, -PI, PI) + _char_base_yaw
		create_tween().tween_property(ch, "rotation:y", _char_base_yaw, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
