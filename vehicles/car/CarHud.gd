extends "res://vehicles/car/CarCollision.gd"


# ───────────── driving ─────────────

func _speed() -> float:
	return chassis.linear_velocity.length() if (_drive and chassis != null) else 0.0


func _awd_on() -> bool:
	var t := _tc()
	return awd_ok and (p_awd_always or (t != null and t.car_setting_on("awd")))   # full-time 4WD cars ignore the switch


func _key(a: Key, b: Key) -> bool:
	return Input.is_key_pressed(a) or Input.is_key_pressed(b)


func _tc() -> TouchControls:
	if _tc_node == null or not is_instance_valid(_tc_node):
		_tc_node = get_tree().get_first_node_in_group("touch_controls") as TouchControls
		if _tc_node != null and not _tc_node.button_pressed.is_connected(_on_hud_button):
			_tc_node.button_pressed.connect(_on_hud_button)
		if _tc_node != null and not _tc_node.car_repair_pressed.is_connected(_on_repair_button):
			_tc_node.car_repair_pressed.connect(_on_repair_button)
	return _tc_node


func _ui(on: bool, drive: bool) -> void:
	var t := _tc()
	if t != null:
		t.car_aim_ok = car_id in ARMORED_IDS
		t.car_awd_ok = awd_ok and not p_awd_always   # the 4WD switch is only shown for cars that have it (and are not full-time 4WD)
		t.set_car_mode(on, drive)


## "c_left" "c_right" "c_gas" "c_brake" "c_hand" "c_horn": hold buttons of the on-screen HUD (TouchControls car mode)
func _held(id: String) -> bool:
	var t := _tc()
	return t != null and t.car_is_held(id)


## Repair button of the car settings (works while driving): full health, broken parts back, new windows and tyres. Costs TouchControls.CAR_REPAIR_PRICE.
func _on_repair_button() -> void:
	if state != S.SEATED or not _drive or _remote or _dmg == null or not is_instance_valid(_dmg):
		return
	var t := _tc()
	var hurt: bool = _dmg.is_damaged() or _burnt
	for i in 4:
		if _flat_on[i] or _shed[i]:
			hurt = true
	if not hurt:
		if t != null:
			t.show_repair_result(true, "السيارة سليمة")
		return
	if not Wallet.spend(TouchControls.CAR_REPAIR_PRICE):
		if t != null:
			t.show_repair_result(false, "رصيدك ما يكفي")
		return
	_fix_tyres()
	if _burnt:
		repair_wreck()
	else:
		_dmg.repair()
	if t != null:
		t.show_repair_result(true, "تم التصليح")


func _on_hud_button(id: String) -> void:
	if _cin != 0:
		return   # the boarding / leaving cinematic cannot be interrupted: every car button waits until it is over
	if gunner_local:
		if id == "c_getout" and (absf(_rem_spd) if _remote else _speed()) <= EXIT_MAX_SPEED:
			gunner_leave()
		return
	if pass_local >= 0:   # a passenger has only the door button and the camera button (no driving controls at all)
		if _pass_phase != 2 or _pass_busy:
			return   # boarding / leaving: every button waits
		if id == "c_getout" and (absf(_rem_spd) if _remote else _speed()) <= SeatsScript.BOARD_MAX_SPEED:
			pass_leave()
		elif id == "video":
			_pass_next_cam()
		return
	if id == "c_enter":
		var pg := _player()
		if pg != null and _gunner_free(pg):
			_gunner_enter(pg)   # (also while a remote driver sits in the car)
		elif pg != null and _pass_free(pg) >= 0:
			_pass_enter(pg, _pass_free(pg))
		elif state == S.IDLE and not _busy:
			_on_button()
		return
	if id == "c_getout":   # the door button of the driving HUD (where the camera-switch button used to be) gets you out of the car
		if state == S.SEATED and not _busy and _drive:
			_on_button()
		return
	if not _drive:
		return
	match id:
		"c_lights":
			_lights_on = not _lights_on
			_refresh_head_lights()
			_update_lamps()
		"video":   # the top-row camera button switches the camera view
			_cam_idx = (_cam_idx + 1) % CAM_PRESETS.size()
			var p := _player()
			if p != null:
				var gun_view := car_id in ARMORED_IDS and bool(CAM_PRESETS[_cam_idx]["fp"])
				p.call("_show_camera_mode_name", "فتحة الرشاش" if gun_view else String(CAM_PRESETS[_cam_idx]["name"]))
