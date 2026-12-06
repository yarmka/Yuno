extends "res://world/maps/forest/ForestBase.gd"
## تعريفات مبدئية للدوال المشتركة (التنفيذ في الملفات اللاحقة)


func _setup_noise() -> void:
	pass


func _meadow_w(x: float, z: float) -> float:
	return 0.0


func _lake_e(x: float, z: float) -> float:
	return 0.0


func _setup_features() -> void:
	pass


func _plan_roads() -> void:
	pass


func _setup_roads() -> void:
	pass


func _build_height_grid() -> void:
	pass


func _normal_at(ix: int, iz: int) -> Vector3:
	return Vector3.ZERO


func _load_ground_textures() -> void:
	pass


func _build_chunks(preview: bool) -> void:
	pass


func _build_water() -> void:
	pass


func _build_walls() -> void:
	pass


func _build_buildings(preview: bool) -> void:
	pass


func _site_blocked(x: float, z: float, extra: float) -> bool:
	return false


func _setup_sites() -> void:
	pass


func _setup_mines() -> void:
	pass


func _apply_mine_ground(x: float, z: float, h: float) -> float:
	return 0.0


func _mine_axis_dist(x: float, z: float) -> float:
	return 0.0


func _carve_mines() -> void:
	pass


func _setup_mine_roads() -> void:
	pass


func _build_mines(preview: bool) -> void:
	pass


func _setup_bridge(sp: Dictionary) -> void:
	pass


func _place_spawns() -> void:
	pass


func _set_preview_camera() -> void:
	pass
