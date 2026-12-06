extends "res://ui/team_select/TeamAnim.gd"


func _on_card(team: String) -> void:
	if not _input_ready or _busy:
		return
	if FpsTeams.is_full(team):
		_deny(_cards[team] as Control, "هذا الفريق ممتلئ (4/4)")
		return
	_pick(team, _cards[team] as Control)


func _on_auto() -> void:
	if not _input_ready or _busy:
		return
	if _waiting:   # في شاشة الانتظار هذا الزر = مستعد / إلغاء الاستعداد
		_toggle_ready()
		return
	if FpsTeams.is_full(FpsTeams.RED) and FpsTeams.is_full(FpsTeams.BLUE):
		_deny(_auto_btn, "الفريقان ممتلئان")
		return
	var team: String = FpsTeams.balanced_team()
	if FpsTeams.is_full(team):
		team = FpsTeams.BLUE if team == FpsTeams.RED else FpsTeams.RED
	_pick(team, _auto_btn)


func _has_other_human(lan: Node) -> bool:
	if not _in_room or lan == null or not is_instance_valid(lan):
		return false
	var mp: MultiplayerAPI = lan.multiplayer
	return mp != null and mp.multiplayer_peer != null and not mp.get_peers().is_empty()


func _on_bots() -> void:
	if not _input_ready or _busy:
		return
	if _waiting:   # في شاشة الانتظار هذا الزر = تغيير الفريق
		_change_team()
		return
	if not BOTS_ENABLED:
		_deny(_bot_btn, "وضع الروبوت قيد التجهيز، اختر فريقاً الآن")
		return
	_open_level_picker()


## لوحة وضع الروبوت: المستوى (سهل/متوسط/صعب) + حجم فريقك (1..4، أنت + زملاء روبوتات) + عدد روبوتات الخصم (1..4) ثم "ابدأ".
func _open_level_picker() -> void:
	if _picker != null and is_instance_valid(_picker):
		return
	var u: float = _u
	var W: float = _size.x
	var H: float = _size.y
	var gold := Color(1.0, 0.82, 0.25)
	_picker = Control.new()
	_picker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picker.mouse_filter = Control.MOUSE_FILTER_STOP   # يمنع الضغط على ما تحته
	_root.add_child(_picker)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_picker.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pw: float = 520.0 * u
	var ph: float = 470.0 * u
	var px: float = (W - pw) * 0.5
	var py: float = (H - ph) * 0.5
	var panel := Panel.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UI.box(Color(0.04, 0.045, 0.075, 0.96), int(22.0 * u), Color(gold.r, gold.g, gold.b, 0.55), 2, 12, 8))
	_put(panel, px, py, pw, ph, _picker)
	var title := UI.label("إعدادات مباراة الروبوت", int(28.0 * u), gold, true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_put(title, px, py + 12.0 * u, pw, 44.0 * u, _picker)
	var names: Array[String] = FpsTeams.LEVEL_NAMES
	var level_vals: Array = [0, 1, 2]
	var count_vals: Array = [1, 2, 3, 4]
	var y: float = py + 66.0 * u
	y = _picker_row("المستوى", names, level_vals, FpsTeams.bot_level, px, y, pw, func(v: int) -> void: FpsTeams.bot_level = v)
	var mine_names: Array[String] = ["1", "2", "3", "4"]
	y = _picker_row("فريقك (أنت + روبوتات زملاء)", mine_names, count_vals, FpsTeams.bot_mine, px, y, pw, func(v: int) -> void: FpsTeams.bot_mine = v)
	y = _picker_row("روبوتات الخصم", mine_names, count_vals, FpsTeams.bot_enemy, px, y, pw, func(v: int) -> void: FpsTeams.bot_enemy = v)
	var bw: float = pw - 64.0 * u
	var go := _ghost_button("ابدأ", int(24.0 * u))
	_put(go, px + 32.0 * u, py + ph - 124.0 * u, bw, 52.0 * u, _picker)
	UiFx.button(go, 1.04)
	go.pressed.connect(_on_level.bind(FpsTeams.bot_level))
	var back := _ghost_button("رجوع", int(20.0 * u))
	_put(back, px + 32.0 * u, py + ph - 64.0 * u, bw, 46.0 * u, _picker)
	UiFx.button(back, 1.04)
	back.pressed.connect(_close_level_picker)
	_picker.modulate.a = 0.0
	_tw().tween_property(_picker, "modulate:a", 1.0, 0.18)
	UiSfx.play(get_tree(), UiSfx.TAP)


## صف خيارات (زر لكل قيمة، المختار ملوّن بالذهبي). يرجّع الـy الجديد.
func _picker_row(label_text: String, texts: Array, vals: Array, current: int, px: float, y: float, pw: float, setter: Callable) -> float:
	var u: float = _u
	var gold := Color(1.0, 0.82, 0.25)
	var lab := UI.label(label_text, int(15.0 * u), MUTED, true)
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_put(lab, px, y, pw, 22.0 * u, _picker)
	var n: int = texts.size()
	var gap: float = 8.0 * u
	var bw: float = (pw - 64.0 * u - gap * float(n - 1)) / float(n)
	var btns: Array = []
	for i in n:
		var b := _ghost_button(String(texts[i]), int(20.0 * u))
		_put(b, px + 32.0 * u + float(i) * (bw + gap), y + 26.0 * u, bw, 48.0 * u, _picker)
		UiFx.button(b, 1.04)
		b.modulate = gold if int(vals[i]) == current else Color.WHITE
		btns.append(b)
		b.pressed.connect(func() -> void:
			setter.call(int(vals[i]))
			for j in btns.size():
				(btns[j] as Button).modulate = gold if j == i else Color.WHITE)
	return y + 86.0 * u


func _close_level_picker() -> void:
	if _picker != null and is_instance_valid(_picker):
		_picker.queue_free()
	_picker = null


func _on_level(level: int) -> void:
	if _busy:
		return
	FpsTeams.bot_level = clampi(level, 0, 2)
	_close_level_picker()
	_confirm(FpsTeams.BOTS)


## الروم: يرسل الطلب للهوست وينتظر ردّه (يمنع اثنين ياخذون آخر مكان)؛ بدون روم يأكد مباشرة.
func _pick(team: String, src: Control) -> void:
	var lan: Node = _lan()
	# ماب الـFPS: ممنوع تلعب لحالك — لازم لاعب حقيقي واحد على الأقل معك (الروبوت ما يحسب، وضع الروبوت له زره)
	if team != FpsTeams.BOTS and not _has_other_human(lan):
		_deny(src, "لازم يكون معك لاعب واحد على الأقل عشان تدخل (الروبوت ما يحسب)")
		_auto_left = 0.0
		return
	if not _in_room or lan == null:
		_confirm(team)
		return
	if _pending:
		return
	_pending = true
	var got := {"done": false, "ok": false}
	var cb := func(_t: String, ok: bool) -> void:
		got["done"] = true
		got["ok"] = ok
	lan.connect("team_result", cb)
	lan.call("request_team", team)
	var t0: int = Time.get_ticks_msec()
	while not bool(got["done"]) and Time.get_ticks_msec() - t0 < 2000 and is_inside_tree():
		await get_tree().process_frame
	if is_instance_valid(lan) and lan.is_connected("team_result", cb):
		lan.disconnect("team_result", cb)
	_pending = false
	if not is_instance_valid(_root):
		return
	if bool(got["ok"]):
		_enter_wait(team)
	elif bool(got["done"]):
		_deny(src, "هذا الفريق ممتلئ (4/4)")
	else:
		_deny(src, "تعذر الاتصال بالمضيف، جرّب مرة ثانية")
