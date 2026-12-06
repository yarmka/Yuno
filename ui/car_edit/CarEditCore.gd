extends "res://ui/car_edit/CarEditApi.gd"


func setup(font: Font, k: float, _inset := 0.0) -> void:
	_font = font
	_k = k


func _ready() -> void:
	if _font == null:
		_font = SystemFont.new()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_main = _group_root()
	_edit = _group_root()
	_build_back()
	_build_left_icons()
	_build_stats()
	_build_tabs()
	_build_list_button()
	_build_edit()
	_edit.visible = false


func _process(delta: float) -> void:
	# عطالة التمرير بعد رفع الإصبع
	if _ts_sc != null and is_instance_valid(_ts_sc) and _ts_index == -1 and absf(_ts_fling) > 25.0:
		if _ts_horiz:
			_ts_sc.scroll_horizontal += int(_ts_fling * delta)
		else:
			_ts_sc.scroll_vertical += int(_ts_fling * delta)
		_ts_fling *= exp(-5.0 * delta)
	else:
		_ts_fling = 0.0


func _input(event: InputEvent) -> void:
	if Input.is_emulating_mouse_from_touch() or _sel_tab < 0 or not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_ts_down(st.index, st.position)
		elif st.index == _ts_index:
			_ts_up()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_ts_drag(sd.index, sd.position, sd.relative)


func _ts_owns_drag(n: Node, pos: Vector2) -> bool:
	# العجلة ولوحة السحب ثنائية الأبعاد تاخذ السحب بكل الاتجاهات، فلا نمرّر القائمة من فوقها
	if n is CanvasItem and not (n as CanvasItem).visible:
		return false
	if (n is Wheel or n is DPad) and (n as Control).get_global_rect().has_point(pos):
		return true
	for c in n.get_children():
		if _ts_owns_drag(c, pos):
			return true
	return false


func _ts_down(index: int, pos: Vector2) -> void:
	if _ts_index != -1:
		return
	_ts_fling = 0.0
	_ts_sc = null
	for sc: ScrollContainer in [_opts_sc, _tiles_sc]:
		if sc != null and sc.is_visible_in_tree() and sc.get_global_rect().has_point(pos):
			_ts_sc = sc
			_ts_horiz = (sc == _tiles_sc)
			break
	if _ts_sc == null:
		return
	if not _ts_horiz and _ts_owns_drag(_ts_sc, pos):
		_ts_sc = null
		return
	_ts_index = index
	_ts_start = pos
	_ts_mode = 0
	_ts_from = _ts_sc.scroll_horizontal if _ts_horiz else _ts_sc.scroll_vertical


func _ts_drag(index: int, pos: Vector2, rel: Vector2) -> void:
	if index != _ts_index or _ts_sc == null or not is_instance_valid(_ts_sc):
		return
	var d := pos - _ts_start
	if _ts_mode == 0:
		if d.length() < TS_SLOP:
			return
		var along: float = absf(d.x) if _ts_horiz else absf(d.y)
		var across: float = absf(d.y) if _ts_horiz else absf(d.x)
		_ts_mode = 1 if along >= across else 3   # السحب العكسي (مثلاً أفقي على قائمة عمودية) يخص المنزلقات
	if _ts_mode != 1:
		return
	var dt := maxf(get_process_delta_time(), 0.001)
	if _ts_horiz:
		_ts_sc.scroll_horizontal = _ts_from - int(d.x)
		_ts_fling = lerpf(_ts_fling, -rel.x / dt, 0.4)
	else:
		_ts_sc.scroll_vertical = _ts_from - int(d.y)
		_ts_fling = lerpf(_ts_fling, -rel.y / dt, 0.4)


func _ts_up() -> void:
	var was_scroll := _ts_mode == 1
	_ts_index = -1
	_ts_mode = 0
	if not was_scroll:
		_ts_fling = 0.0
		_ts_sc = null
