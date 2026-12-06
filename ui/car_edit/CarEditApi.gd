extends "res://ui/car_edit/CarEditBase.gd"
## تعريفات مبدئية للدوال المشتركة (التنفيذ في الملفات اللاحقة)


func setup(font: Font, k: float, _inset := 0.0) -> void:
	pass


func _ready() -> void:
	pass


func _group_root() -> Control:
	return null


func _build_back() -> void:
	pass


func _build_left_icons() -> void:
	pass


func _build_stats() -> void:
	pass


func _build_tabs() -> void:
	pass


func _build_list_button() -> void:
	pass


func _build_edit() -> void:
	pass


func _open_edit(i: int) -> void:
	pass


func _og(title: String) -> VBoxContainer:
	return null


func _color(g: VBoxContainer, title: String, key: String, init: Color) -> void:
	pass


func _flow(g: VBoxContainer) -> HFlowContainer:
	return null


func _chips(g: VBoxContainer, names: Array, sel: int, key := "") -> void:
	pass


func _toggle(g: VBoxContainer, on: bool, key := "") -> void:
	pass


func _glass_slider(g: VBoxContainer) -> void:
	pass


func _stepper(g: VBoxContainer, v: int) -> void:
	pass


func _plate(g: VBoxContainer) -> void:
	pass


func _dc_notify(t: String) -> void:
	pass


func _dc_add(sid: String) -> void:
	pass


func _dc_build() -> void:
	pass
