extends "res://vehicles/helicopter/HeliBase.gd"
## تعريفات مبدئية للدوال المشتركة (التنفيذ في الملفات اللاحقة)


func _camera_forward(bas: Basis) -> Vector3:
	return Vector3.ZERO


func _update_agl() -> void:
	pass


func _snd_player(id: String, looped: bool) -> AudioStreamPlayer3D:
	return null


func _update_sound(delta: float) -> void:
	pass


func _lift_factor() -> float:
	return 0.0


func _blade_collisions(delta: float, xf: Transform3D, g: float) -> void:
	pass


func _break_blade(i: int, xf: Transform3D) -> void:
	pass


func _fail_rotor(xf: Transform3D) -> void:
	pass


func _player() -> CharacterPlayer:
	return null


func _tc() -> TouchControls:
	return null


func _boarding(delta: float) -> void:
	pass


func _pilot_controls() -> void:
	pass


func _enter_tick(delta: float) -> void:
	pass


func _exit(p: CharacterPlayer, dead: bool) -> void:
	pass


func _make_fx(parent: Node3D, pos: Vector3, dir: Vector3, black: bool, life: float) -> void:
	pass


func _fx_tick(delta: float) -> void:
	pass


func _build_tail() -> void:
	pass


func _break_tail() -> void:
	pass


func _start_burn() -> void:
	pass


func _explode() -> void:
	pass
