extends "res://ui/touch/TouchBase.gd"
## تعريفات مبدئية للدوال المشتركة (التنفيذ في الملفات اللاحقة)


func _layout() -> void:
	pass


func release_all() -> void:
	pass


func _setting_rows() -> Array:
	return []


func _setting_toggle(id: String) -> void:
	pass


func _car_settings_rect() -> Rect2:
	return Rect2()


func _setting_cell(i: int, r: Rect2) -> Rect2:
	return Rect2()


func _repair_rect(r: Rect2) -> Rect2:
	return Rect2()


func _band_screen_rect() -> Rect2:
	return Rect2()


func _on_mine_changed(_id: String) -> void:
	pass


func _on_bag_changed(_kind: String, _delta: int) -> void:
	pass


func _on_wheel_closed() -> void:
	pass


func _on_weapon_selected(index: int) -> void:
	pass


func _press(id: String) -> void:
	pass


func _on_up(index: int) -> void:
	pass


func _band_can_open() -> bool:
	return false


func _update_joystick(position: Vector2) -> void:
	pass


func _update_right_stick(position: Vector2) -> void:
	pass


func _feedback() -> void:
	pass


func _draw_ui() -> void:
	pass


func heli_setting_on(id: String) -> bool:
	return false
