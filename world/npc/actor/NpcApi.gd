extends "res://world/npc/actor/NpcBase.gd"
## تعريفات مبدئية للدوال المشتركة (التنفيذ في الملفات اللاحقة)


func _scan_aim(delta: float) -> void:
	pass


func _think_surrender(delta: float) -> void:
	pass


func _scan_danger(delta: float) -> void:
	pass


func _flee_speed(v: float) -> float:
	return 0.0


func _think_flee(delta: float) -> void:
	pass


func _flee_pick_dir(try_hop: bool = false) -> void:
	pass


func _hop_move(delta: float) -> void:
	pass


func _check_displaced() -> void:
	pass


func _hop_join(pick: bool) -> void:
	pass


func _tick_knock(delta: float) -> void:
	pass


func _die(dir: Vector3) -> void:
	pass


func _spawn_blood(pos: Vector3, dir: Vector3, amount: int) -> void:
	pass


func _apply_outfit() -> void:
	pass


func _update_steps(delta: float) -> void:
	pass


func _start_ragdoll(vel: Vector3, impulse: Vector3, thrown: Vector3 = Vector3.ZERO) -> void:
	pass


func _tick_corpse(delta: float) -> void:
	pass


func _update_speed(delta: float) -> void:
	pass


func _advance(delta: float) -> void:
	pass


func _apply_transform(delta: float, snap: bool) -> void:
	pass


func _ni_reset_here() -> void:
	pass


func _puppet_process(delta: float) -> void:
	pass


func _play_for_speed(force: bool) -> void:
	pass
