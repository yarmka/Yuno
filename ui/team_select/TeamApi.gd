extends "res://ui/team_select/TeamBase.gd"
## تعريفات مبدئية للدوال المشتركة (التنفيذ في الملفات اللاحقة)


func _ready() -> void:
	pass


func _process(delta: float) -> void:
	pass


func _tw() -> Tween:
	return null


func _build() -> void:
	pass


func _put(c: Control, x: float, y: float, w: float, h: float, parent: Control) -> void:
	pass


func _ghost_button(text: String, px: int) -> Button:
	return null


func _refresh_slots() -> void:
	pass


func _prepare_intro() -> void:
	pass


func _play_intro() -> void:
	pass


func _hover(team: String, on: bool) -> void:
	pass


func _press(team: String, down: bool) -> void:
	pass


func _on_card(team: String) -> void:
	pass


func _on_auto() -> void:
	pass


func _on_bots() -> void:
	pass


func _close_level_picker() -> void:
	pass


func _enter_wait(team: String) -> void:
	pass


func _tick_countdown(_delta: float) -> void:
	pass


func _update_wait_ui() -> void:
	pass


func _toggle_ready() -> void:
	pass


func _change_team() -> void:
	pass


func _deny(c: Control, msg: String) -> void:
	pass


func _confirm(team: String) -> void:
	pass
