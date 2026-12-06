extends "res://ui/touch/TouchCore.gd"


## Ignore all touches (menu open) or listen again. Blocking also lets go of every finger and held button.
func set_input_blocked(blocked: bool) -> void:
	input_blocked = blocked
	if blocked:
		release_all()


## Forget every finger and held button: stick centred, no sprint, no queued jump / crouch / camera / look.
func release_all() -> void:
	_joy_touch = -1
	_look_touch = -1
	_rs_touch = -1
	drone_right = Vector2.ZERO
	_rs_center = _rs_home
	_btn_touch.clear()
	move_vector = Vector2.ZERO
	_joy_center = _joy_home
	_run_down = false
	_mine_down = false
	sprint_held = false
	run_held = false
	_jump_requested = false
	_crouch_requested = false
	_camera_requested = false
	look_delta = Vector2.ZERO
	if _canvas != null:
		_canvas.queue_redraw()


func _input(event: InputEvent) -> void:
	if not visible or input_blocked:
		return
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_on_down(touch.index, touch.position)
		else:
			if touch.canceled and touch.index == _band_touch:
				_band_touch = -1   # النظام ألغى اللمسة: ما تفتح العجلة
			_on_up(touch.index)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _band_touch and drag.position.distance_to(_band_from) > 16.0 * _s:
			_band_touch = -1   # تمرير فوق المربع = تحريك كاميرا عادي، مو فتح عجلة
		if drag.index == _joy_touch:
			_update_joystick(drag.position)
		elif drag.index == _rs_touch:
			_update_right_stick(drag.position)
		elif drag.index == _look_touch:
			look_delta += drag.relative


func _on_down(index: int, position: Vector2) -> void:
	if _dead or get_tree().get_node_count_in_group("spectator_view") > 0:
		return # DeathScreen respawns the player by itself after its timer
	for n in get_tree().get_nodes_in_group("touch_blockers"):
		if n.has_method("owns_touch") and n.owns_touch(position):
			return # the weapon HUD (fire / reload / aim dot) owns this touch
	if car_mode and car_settings_open and _cs_t > 0.5:
		var pr := _car_settings_rect()
		if pr.has_point(position):
			_feedback()
			if not heli_getout and _repair_rect(pr).has_point(position):
				car_repair_pressed.emit()
				return
			var rows := _setting_rows()
			for i in rows.size():
				if _setting_cell(i, pr).has_point(position):
					_setting_toggle(String(rows[i]["id"]))
					_canvas.queue_redraw()
					break
			return
		var sb := _button_state("c_settings")
		if position.distance_to(sb["pos"]) > float(sb["rad"]) * 1.08:
			car_settings_open = false   # a tap anywhere else folds the list (the tap still works as usual)
			_canvas.queue_redraw()
	if _band_can_open() and _band_screen_rect().has_point(position):
		_band_touch = index   # ما نفتح هنا: ننتظر رفع الإصبع. بدون return عشان التمرير يحرّك الكاميرا طبيعي
		_band_from = position
		_band_at = Time.get_ticks_msec()
	for id in _active_ids():
		if _btn_touch.has(id):
			continue
		var st := _button_state(id)
		if position.distance_to(st["pos"]) <= float(st["rad"]) * 1.08:
			_btn_touch[id] = index
			_press(id)
			return
	if drone_mode:
		# two sticks: the left 45 % of the screen is the left stick, the right 45 % the right stick (the middle is free)
		if _joy_touch == -1 and position.x <= _safe.position.x + _safe.size.x * 0.45 and position.y > _view.y * 0.22:
			_joy_touch = index
			_joy_center = _joy_home
			_update_joystick(position)
		elif _look_touch == -1 and position.x >= _safe.position.x + _safe.size.x * 0.40:
			_look_touch = index   # the rest of the screen is a normal drag-to-aim area (DroneView reads consume_look())
		return
	if _joy_touch != -1 and _joy_touch != index and (not car_mode or heli_getout) and position.x <= _safe.position.x + _safe.size.x * 0.40 and position.y > _view.y * 0.30:
		_joy_touch = -1   # إصبع الجويستك القديم ضاع (رفعته ما وصل): نمسك اللمسة الجديدة بدله
		move_vector = Vector2.ZERO
	if _joy_touch == -1 and (not car_mode or heli_getout) and position.x <= _safe.position.x + _safe.size.x * 0.40 and position.y > _view.y * 0.30:
		_joy_touch = index
		_joy_center = _joy_home
		_update_joystick(position)
	elif _look_touch == -1 and (car_mode or position.x >= _safe.position.x + _safe.size.x * 0.40):
		_look_touch = index
