extends "res://ui/team_select/TeamApi.gd"


func _ready() -> void:
	layer = 230
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("team_select")   # PauseMenu يشوفها: ما يفتح شاشة الإيقاف خلفها (كانت تطلع مخفية وتجمّد اللعبة)


## PauseMenu يسأل: هل في شاشة مفتوحة تستهلك زر الرجوع؟
func is_open() -> bool:
	return _opened and not _busy


## زر الرجوع (لوحة المفاتيح / زر الجوال): يفتح لوحة الخروج بدل شاشة الإيقاف المخفية.
func _input(event: InputEvent) -> void:
	if _opened and not _busy and event.is_action_pressed("ui_cancel"):
		GS.back_frame = Engine.get_process_frames()
		_toggle_exit_panel()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and _opened and not _busy:
		GS.back_frame = Engine.get_process_frames()
		_toggle_exit_panel()


func _toggle_exit_panel() -> void:
	if _exit_panel != null and is_instance_valid(_exit_panel):
		_close_exit_panel()
	else:
		_open_exit_panel()


func _close_exit_panel() -> void:
	if _exit_panel != null and is_instance_valid(_exit_panel):
		_exit_panel.queue_free()
	_exit_panel = null


## لوحة الخروج: متابعة / الرجوع للقائمة الرئيسية (في الروم تخرج من الروم وتفضي مكانك بفريقك).
func _open_exit_panel() -> void:
	if not is_instance_valid(_root) or _busy:
		return
	_close_level_picker()
	var u: float = _u
	var W: float = _size.x
	var H: float = _size.y
	_exit_panel = Control.new()
	_exit_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_exit_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_exit_panel)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.66)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_exit_panel.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pw: float = 480.0 * u
	var ph: float = 290.0 * u
	var px: float = (W - pw) * 0.5
	var py: float = (H - ph) * 0.5
	var panel := Panel.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UI.box(Color(0.04, 0.045, 0.075, 0.96), int(22.0 * u), Color(1, 1, 1, 0.35), 2, 12, 8))
	_put(panel, px, py, pw, ph, _exit_panel)
	var title := UI.label("إيقاف", int(30.0 * u), TEXT, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_put(title, px, py + 14.0 * u, pw, 46.0 * u, _exit_panel)
	var msg := UI.label("تبي ترجع للقائمة الرئيسية؟", int(18.0 * u), MUTED, true)
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_put(msg, px, py + 68.0 * u, pw, 30.0 * u, _exit_panel)
	var bw: float = pw - 64.0 * u
	var go := _ghost_button("الرجوع للقائمة الرئيسية", int(22.0 * u))
	_put(go, px + 32.0 * u, py + 118.0 * u, bw, 52.0 * u, _exit_panel)
	UiFx.button(go, 1.04)
	go.modulate = Color(1.0, 0.55, 0.55)
	go.pressed.connect(_exit_to_main_menu)
	var back := _ghost_button("متابعة", int(22.0 * u))
	_put(back, px + 32.0 * u, py + 184.0 * u, bw, 52.0 * u, _exit_panel)
	UiFx.button(back, 1.04)
	back.pressed.connect(_close_exit_panel)
	_exit_panel.modulate.a = 0.0
	_tw().tween_property(_exit_panel, "modulate:a", 1.0, 0.15)
	UiSfx.play(get_tree(), UiSfx.TAP)


func _exit_to_main_menu() -> void:
	if _busy:
		return
	_busy = true
	UiSfx.play(get_tree(), UiSfx.TAP)
	var menu: Node = get_tree().get_first_node_in_group("main_menu")
	if menu != null and menu.has_method("return_to_menu"):
		menu.call("return_to_menu")   # يخرج من الروم، ينظف الماب، ويحذف هذي الشاشة
	else:
		queue_free()


## يفتح الواجهة ويشغّل أنميشن البداية.
func open(map_name: String, player_name: String, in_room: bool, defer_intro: bool = false) -> void:
	if _opened:
		return
	_opened = true
	_map_name = map_name
	_player_name = player_name
	_in_room = in_room
	_busy = false
	_input_ready = false
	FpsTeams.reset()
	_build()
	if _in_room and _lan() != null:   # الروم: القائمة حيّة من الشبكة (أسماء اللاعبين بالفريقين)
		_lan().connect("teams_changed", _on_lan_teams)
		_on_lan_teams()
	_prepare_intro()
	if not defer_intro:
		start_intro()


## يبدأ أنميشن البداية (مرة واحدة). تُستدعى تلقائياً إلا إذا فتحت الواجهة بـ defer_intro.
func start_intro() -> void:
	if not _opened or _intro_started:
		return
	_intro_started = true
	_play_intro()


## قائمة الفرق: كل عنصر {"name": String, "me": bool}
func set_roster(red_list: Array, blue_list: Array) -> void:
	FpsTeams.set_roster(red_list, blue_list)
	_refresh_slots()


func _lan() -> Node:
	return get_tree().get_first_node_in_group("lan_net") if is_inside_tree() else null


func _on_lan_teams() -> void:
	var lan: Node = _lan()
	if lan == null:
		return
	var r: Dictionary = lan.call("team_rosters")
	set_roster(r.get("red", []), r.get("blue", []))
	if _waiting and not _busy:
		_ready_on = false
		for e in (r.get("red", []) as Array) + (r.get("blue", []) as Array):
			if bool((e as Dictionary).get("me", false)):
				_ready_on = bool((e as Dictionary).get("ready", false))
		_update_wait_ui()


func close_now() -> void:
	queue_free()


func _process(delta: float) -> void:
	_t += delta
	if _input_ready:
		# تمايل خفيف جداً للبطاقتين (يرجعان للاستقامة عند التأكيد)
		for team in _cards.keys():
			var cd: TeamCard = _cards[team]
			if _busy:
				cd.rotation = lerpf(cd.rotation, 0.0, clampf(delta * 8.0, 0.0, 1.0))
			else:
				cd.rotation = sin(_t * 0.9 + (0.0 if team == FpsTeams.RED else 1.7)) * 0.0065
	if not _input_ready or _busy:
		return
	if _waiting:
		_tick_countdown(delta)
	if _in_room and not _waiting and AUTO_ASSIGN_SECONDS > 0.0 and _auto_left > 0.0:
		_auto_left -= delta
		var sec: int = maxi(0, int(ceil(_auto_left)))
		if sec != _auto_sec:
			_auto_sec = sec
			if is_instance_valid(_auto_btn):
				_auto_btn.text = "توزيع تلقائي  (%d)" % sec
		if _auto_left <= 0.0:
			_on_auto()
