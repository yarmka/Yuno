extends "res://weapons/controller/WeaponBase.gd"
## تعريفات مبدئية للدوال المشتركة (التنفيذ في الملفات اللاحقة)


func _fade_near_camera(root: Node) -> void:
	pass


func _set_rifle(on: bool) -> void:
	pass


func _prepare_loco() -> void:
	pass


func _apply_loco(on: bool) -> void:
	pass


func _window(a: Animation, span: float) -> Animation:
	return null


func _copy_anim(src: Animation, dst: Animation) -> void:
	pass


func _puppet_tick(delta: float) -> void:
	pass


func _aim_cast() -> Dictionary:
	return {}


func _sync_ammo() -> void:
	pass


func _lan() -> Node:
	return null


func reload() -> void:
	pass


func _finish_reload() -> void:
	pass


func _ui_scale() -> float:
	return 0.0


func _update_hud(delta: float, active: bool, fp_mode: bool) -> void:
	pass


func _draw_hud() -> void:
	pass


func _load_tune() -> void:
	pass


func _warm_all() -> void:
	pass


func _wpos(t: Dictionary, id: String) -> Vector3:
	return Vector3.ZERO


func _wscale(id: String) -> float:
	return 0.0


func _rpg_size_fix(wid: String, ae: float) -> float:
	return 0.0
