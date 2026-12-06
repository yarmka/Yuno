extends "res://ui/touch/TouchCarPanel.gd"


## Screen rect of the whole top panel (map + band + health bar): any tap opens the weapon wheel.
func _band_screen_rect() -> Rect2:
	var r: Rect2 = _minimap.PANEL_RECT
	return Rect2(_minimap.position + r.position * _s, r.size * _s)


## The player went into / out of a mining cave: the weapon was switched by MineState (fists / the saved weapon): refresh the icon, close the wheel.
func _on_mine_changed(_id: String) -> void:
	_mine_down = false   # entering / leaving a cave: the run <-> pickaxe button starts fresh
	_run_down = false
	sprint_held = false
	if _wheel != null:
		_wheel.close()
	if _minimap != null:
		_minimap.set_weapon(WeaponDB.current_id())
	if _canvas != null:
		_canvas.queue_redraw()


## The bag filled up / emptied: the pickaxe button turns red / normal.
func _on_bag_changed(_kind: String, _delta: int) -> void:
	if _canvas != null and MineState.is_inside():
		_canvas.queue_redraw()


func _open_wheel() -> void:
	if MineState.weapons_locked:
		return   # inside a mining cave the weapon cannot be taken out
	_feedback()
	_menu_open = false
	set_input_blocked(true)
	_wheel.open(_s, _safe)


func _on_wheel_closed() -> void:
	set_input_blocked(false)
	if _weapon_pending:
		_weapon_pending = false
		weapon_changed.emit(WeaponDB.current_id())   # the weapon is really swapped only now (wheel closed)


func _on_weapon_selected(index: int) -> void:
	WeaponDB.select(index)
	var id := WeaponDB.current_id()
	if _minimap != null:
		_minimap.set_weapon(id)
	_canvas.queue_redraw()
	_weapon_pending = true


func _press(id: String) -> void:
	_feedback()
	var now := Time.get_ticks_msec() / 1000.0
	match id:
		"run":
			if MineState.is_inside():
				_mine_down = true   # inside a cave this button is the pickaxe (no sprint, no double-tap jump)
				MineGear.swing()
			else:
				_run_down = true
				_run_press_at = now
				if now - _last_run_tap <= double_tap_jump_time:
					_jump_requested = true
					_jump_via_double_tap = true
					_last_run_tap = -10.0
				else:
					_last_run_tap = now
		"crouch":
			_crouch_requested = true
		"video":
			if not car_mode:
				_camera_requested = true
		"c_settings":
			if not (heli_getout and _setting_rows().is_empty()):   # the car panel always opens (it shows the health ring); the helicopter's only with rows
				car_settings_open = not car_settings_open
				_canvas.queue_redraw()
		"jump":
			_jump_requested = true
			_jump_via_double_tap = false
		"more":
			_menu_open = not _menu_open
	button_pressed.emit(id)


func _on_up(index: int) -> void:
	var open_wheel: bool = false
	if index == _band_touch:
		_band_touch = -1
		open_wheel = _band_can_open() and Time.get_ticks_msec() - _band_at <= 500   # ضغطة وحدة سريعة فقط
	if index == _joy_touch:
		_joy_touch = -1
		move_vector = Vector2.ZERO
		_joy_center = _joy_home
		_canvas.queue_redraw()   # كان الجويستك يبقى مرسوم فوق بعد رفع الإصبع لأن الرسم على الطلب
	if index == _look_touch:
		_look_touch = -1
	if index == _rs_touch:
		_rs_touch = -1
		drone_right = Vector2.ZERO
		_rs_center = _rs_home
		_canvas.queue_redraw()
	for id in _btn_touch.keys():
		if _btn_touch[id] == index:
			_btn_touch.erase(id)
			button_released.emit(id)
			if id == "run":
				_run_down = false
				_mine_down = false
				sprint_held = false
	if open_wheel:
		_open_wheel()


func _band_can_open() -> bool:
	return not car_mode and not drone_mode and _minimap != null and _minimap.visible and _wheel != null and not _wheel.is_open and not MineState.weapons_locked and not input_blocked


func _update_joystick(position: Vector2) -> void:
	var off := ((position - _joy_center) / _joy_radius).limit_length(1.0)
	move_vector = Vector2.ZERO if off.length() < 0.08 else off
	_canvas.queue_redraw()   # كان يرسم فقط بوضع الدرون: على الأرض الجويستك يتجمّد مرسوم فوق واللاعب يتحرك


func _update_right_stick(position: Vector2) -> void:
	var off := ((position - _rs_center) / _joy_radius).limit_length(1.0)
	drone_right = Vector2.ZERO if off.length() < 0.08 else off
	_canvas.queue_redraw()


func _feedback() -> void:
	if haptics_enabled and OS.has_feature("android"):
		Input.vibrate_handheld(12, 0.25)
