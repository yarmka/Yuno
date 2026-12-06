extends "res://ui/team_select/TeamActions.gd"


## شاشة الانتظار: اخترت فريقك، الجيم ما يبدأ إلا لما الكل يضغط مستعد. الزرين السفليين يتحولون لـ (مستعد) و(تغيير الفريق).
func _enter_wait(team: String) -> void:
	_waiting = true
	_ready_on = false
	_cd_left = START_SECONDS
	_cd_sec = -1
	_auto_left = 0.0
	UiSfx.play(get_tree(), UiSfx.TAP)
	FpsTeams.my_team = team
	for h in _hits:
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col: Color = FpsTeams.team_color(team)
	var other_team: String = FpsTeams.opposite(team)
	var t := _tw()
	t.set_parallel(true)
	t.tween_property(_cards[team], "pick", 1.0, 0.4)
	t.tween_property(_cards[team], "hover", 0.0, 0.2)
	t.tween_property(_cards[team], "scale", Vector2.ONE, 0.25)
	t.tween_property(_cards[other_team], "pick", 0.0, 0.3)
	t.tween_property(_cards[other_team], "hover", 0.0, 0.2)
	t.tween_property(_cards[other_team], "scale", Vector2.ONE, 0.25)
	t.tween_property(_cards[other_team], "dim", 0.35, 0.3)
	t.tween_property(_backdrop, "shift", 0.45 if team == FpsTeams.RED else -0.45, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_backdrop.flash = 0.5
	_tw().tween_property(_backdrop, "flash", 0.0, 0.5)
	_title.text = "أنت في " + FpsTeams.team_name(team)
	_title.add_theme_color_override("font_color", col.lightened(0.15))
	_title.pivot_offset = _title.size * 0.5
	_title.scale = Vector2(0.85, 0.85)
	_tw().tween_property(_title, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_auto_btn.modulate.a = 1.0
	_bot_btn.modulate.a = 1.0
	_auto_btn.text = "مستعد"
	_bot_btn.text = "تغيير الفريق"
	if is_instance_valid(_bot_badge):
		_bot_badge.visible = false
	_on_lan_teams()
	_update_wait_ui()
	_ensure_host_bot_buttons()


## الهوست فقط (شاشة الانتظار): يختار يكمّلون الفرق بروبوتات (2/3/4 لكل فريق) أو لاعبين فقط (مثلاً 1 ضد 1)، ومستوى الروبوت.
func _ensure_host_bot_buttons() -> void:
	var lan: Node = _lan()
	if not _in_room or lan == null or not bool(lan.get("is_host")):
		return
	if is_instance_valid(_fill_btn):
		_refresh_host_bot_buttons()
		return
	var u: float = _u
	var x0: float = _auto_btn.position.x
	var wtot: float = _bot_btn.position.x + _bot_btn.size.x - x0
	var y0: float = minf(_auto_btn.position.y + _auto_btn.size.y + 10.0 * u, _size.y - 56.0 * u)
	var gap: float = 12.0 * u
	var wl: float = wtot * 0.62
	_fill_btn = _ghost_button("", int(17.0 * u))
	_put(_fill_btn, x0, y0, wl, 44.0 * u, _content)
	_lvl_btn = _ghost_button("", int(17.0 * u))
	_put(_lvl_btn, x0 + wl + gap, y0, wtot - wl - gap, 44.0 * u, _content)
	UiFx.button(_fill_btn, 1.04)
	UiFx.button(_lvl_btn, 1.04)
	_fill_btn.pressed.connect(func() -> void:
		var i: int = FILL_VALUES.find(int(lan.get("room_bot_fill")))
		lan.set("room_bot_fill", FILL_VALUES[(maxi(i, 0) + 1) % FILL_VALUES.size()])
		_refresh_host_bot_buttons())
	_lvl_btn.pressed.connect(func() -> void:
		lan.set("room_bot_level", (int(lan.get("room_bot_level")) + 1) % 3)
		_refresh_host_bot_buttons())
	_refresh_host_bot_buttons()


func _refresh_host_bot_buttons() -> void:
	var lan: Node = _lan()
	if lan == null or not is_instance_valid(_fill_btn):
		return
	var fill: int = int(lan.get("room_bot_fill"))
	_fill_btn.text = FILL_TEXTS[maxi(FILL_VALUES.find(fill), 0)]
	_lvl_btn.text = "المستوى: " + FpsTeams.LEVEL_NAMES[clampi(int(lan.get("room_bot_level")), 0, 2)]
	_lvl_btn.visible = fill > 0
	var gold := Color(1.0, 0.82, 0.25)
	_fill_btn.modulate = gold if fill > 0 else Color.WHITE


func _tick_countdown(_delta: float) -> void:
	var lan: Node = _lan()
	if lan == null or _busy or not is_instance_valid(_vs):
		return
	# الهوست بدأ المباراة: كل اللاعبين يدخلون بنفس اللحظة (ما في عدّ محلي: كان كل جهاز يعدّ لوحده وتطلع أرقام مختلفة 20 / 15)
	if bool((lan.get("fps") as Dictionary).get("on", false)):
		_close_exit_panel()
		_confirm(FpsTeams.my_team)
		return
	var vl: Label = _vs.get_child(0) as Label
	var sec: int = int(lan.get("fps_cd_sec"))   # الرقم يجي من الهوست (يبثه كل ثانية)
	if sec >= 0:
		if sec != _cd_sec:
			_cd_sec = sec
			if vl != null:
				vl.text = str(sec)
			_sub.text = "الجيم يبدأ بعد %d ثانية" % sec
			if sec <= 5 and sec > 0:
				UiSfx.play(get_tree(), UiSfx.TAP)
	elif _cd_sec != -1:   # الهوست أوقف العدّاد (أحد ألغى استعداده أو دخل لاعب جديد)
		_cd_sec = -1
		if vl != null:
			vl.text = "VS"
		_update_wait_ui()


func _update_wait_ui() -> void:
	if not _waiting:
		return
	_auto_btn.text = "إلغاء الاستعداد" if _ready_on else "مستعد"
	_auto_btn.add_theme_color_override("font_color", Color(0.45, 1.0, 0.6) if _ready_on else TEXT)
	if _cd_sec != -1:   # المؤقت شغّال: نصه يكتبه _tick_countdown
		return
	_sub.text = "أنت مستعد، بانتظار الباقين" if _ready_on else "اضغط مستعد لما تجهز، والجيم يبدأ لما الكل يجهز"


func _toggle_ready() -> void:
	var lan: Node = _lan()
	if lan == null:
		return
	UiSfx.play(get_tree(), UiSfx.TAP)
	lan.call("fps_request_ready", not _ready_on)


## يرجعك لاختيار الفريق (يفضي مكانك ويلغي استعدادك عند الهوست).
func _change_team() -> void:
	var lan: Node = _lan()
	if lan == null or _busy:
		return
	UiSfx.play(get_tree(), UiSfx.TAP)
	lan.call("request_team", "")
	_waiting = false
	if is_instance_valid(_fill_btn):
		_fill_btn.queue_free()
	if is_instance_valid(_lvl_btn):
		_lvl_btn.queue_free()
	_ready_on = false
	_cd_left = START_SECONDS
	_cd_sec = -1
	if is_instance_valid(_vs) and _vs.get_child(0) is Label:
		(_vs.get_child(0) as Label).text = "VS"
	FpsTeams.my_team = ""
	for h in _hits:
		h.mouse_filter = Control.MOUSE_FILTER_STOP
	_auto_btn.text = "توزيع تلقائي"
	_bot_btn.text = "العب ضد الروبوت"
	_auto_btn.add_theme_color_override("font_color", TEXT)
	if not BOTS_ENABLED:
		_bot_btn.modulate.a = 0.62
		if is_instance_valid(_bot_badge):
			_bot_badge.visible = true
	_title.text = "اختر فريقك"
	_title.add_theme_color_override("font_color", TEXT)
	_sub.text = "CHOOSE YOUR SIDE"
	var t := _tw()
	t.set_parallel(true)
	for k in _cards.keys():
		t.tween_property(_cards[k], "pick", 0.0, 0.3)
		t.tween_property(_cards[k], "dim", 0.0, 0.3)
	t.tween_property(_backdrop, "shift", 0.0, 0.4)
	_auto_left = AUTO_ASSIGN_SECONDS
	_auto_sec = -1
	_on_lan_teams()


func _deny(c: Control, msg: String) -> void:
	UiSfx.play(get_tree(), UiSfx.OFF)
	var x0: float = c.position.x
	var a: float = 9.0 * _u
	var t := _tw()
	for off in [-a, a, -a * 0.6, a * 0.6, 0.0]:
		t.tween_property(c, "position:x", x0 + off, 0.045)
	_say(msg)


func _say(msg: String) -> void:
	if not is_instance_valid(_toast):
		return
	_toast.text = msg
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = _tw()
	_toast_tween.tween_interval(1.8)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.4)


## تأكيد الاختيار: أنميشن النهاية ثم يطلق الإشارة ويختفي.
func _confirm(team: String) -> void:
	if _busy:
		return
	_busy = true
	_auto_left = 0.0
	UiSfx.play(get_tree(), UiSfx.TAP)
	FpsTeams.my_team = team
	if _vs_tween != null and _vs_tween.is_valid():
		_vs_tween.kill()
	for h in _hits:
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_auto_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bot_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var u: float = _u
	var W: float = _size.x
	var col: Color = FpsTeams.team_color(team) if team != FpsTeams.BOTS else Color(1.0, 0.82, 0.25)
	var t := _tw()
	t.set_parallel(true)

	if team == FpsTeams.RED or team == FpsTeams.BLUE:
		# أضف اللاعب لقائمة فريقه (محلياً الآن؛ الشبكة تحدّثها لاحقاً بـ set_roster)
		if _in_room and _lan() != null:
			_on_lan_teams()   # القائمة من الشبكة وفيها اسمي أصلاً
		else:
			var mine: Array = (FpsTeams.red if team == FpsTeams.RED else FpsTeams.blue).duplicate()
			mine.append({"name": _player_name, "me": true})
			if team == FpsTeams.RED:
				set_roster(mine, FpsTeams.blue)
			else:
				set_roster(FpsTeams.red, mine)
		var card: TeamCard = _cards[team]
		var other: TeamCard = _cards[FpsTeams.BLUE if team == FpsTeams.RED else FpsTeams.RED]
		var rows: Array = _rows[team]
		var now_list: Array = FpsTeams.red if team == FpsTeams.RED else FpsTeams.blue
		var mi: int = maxi(0, now_list.size() - 1)
		for i in now_list.size():
			if bool((now_list[i] as Dictionary).get("me", false)):
				mi = i
		FpsTeams.my_slot = mi   # مكاني في فريقي: يحدد مربع الظهور
		var me_row: SlotRow = rows[mini(mi, rows.size() - 1)]
		me_row.flash_in()
		card.cta_label.text = "تم الانضمام"
		var center_x: float = (W - card.size.x) * 0.5
		t.tween_property(card, "pick", 1.0, 0.4)
		t.tween_property(card, "hover", 0.0, 0.2)
		t.tween_property(card, "scale", Vector2.ONE * 1.06, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		t.tween_property(card, "position:x", center_x, 0.65).set_delay(0.15).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		var away: float = -420.0 * u if team == FpsTeams.BLUE else 420.0 * u
		t.tween_property(other, "position:x", other.position.x + away, 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		t.tween_property(other, "modulate:a", 0.0, 0.45)
		t.tween_property(_backdrop, "shift", 1.0 if team == FpsTeams.RED else -1.0, 0.7).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	else:
		for k in _cards.keys():
			t.tween_property(_cards[k], "modulate:a", 0.0, 0.4)
		t.tween_property(_backdrop, "shift", 0.0, 0.4)

	t.tween_property(_vs, "scale", Vector2.ONE * 1.6, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	t.tween_property(_vs, "modulate:a", 0.0, 0.35)
	t.tween_property(_auto_btn, "modulate:a", 0.0, 0.3)
	t.tween_property(_bot_btn, "modulate:a", 0.0, 0.3)
	t.tween_property(_auto_btn, "position:y", _auto_btn.position.y + 50.0 * u, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	t.tween_property(_bot_btn, "position:y", _bot_btn.position.y + 50.0 * u, 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	t.tween_property(_toast, "modulate:a", 0.0, 0.2)

	_backdrop.flash = 0.7
	_tw().tween_property(_backdrop, "flash", 0.0, 0.6)
	var burst_y: float = _size.y * 0.5
	if _cards.has(team):
		burst_y = (_cards[team] as Control).position.y + (_cards[team] as Control).size.y * 0.5
	get_tree().create_timer(0.3, true).timeout.connect(func():
		if not is_instance_valid(_root):
			return
		var bst := Burst.new()
		_root.add_child(bst)
		bst.setup(col, Vector2(W * 0.5, burst_y), u))
	_shake(0.28, 7.0 * u)

	# العنوان يتحول إلى رسالة التأكيد بلون الفريق
	_title.text = ("أنت الآن في " + FpsTeams.team_name(team)) if team != FpsTeams.BOTS else ("%d ضد %d روبوت (%s)" % [FpsTeams.bot_mine, FpsTeams.bot_enemy, FpsTeams.LEVEL_NAMES[FpsTeams.bot_level]])
	_title.add_theme_color_override("font_color", col.lightened(0.15))
	_sub.text = "استعد للمعركة"
	_title.pivot_offset = _title.size * 0.5
	_title.scale = Vector2(0.8, 0.8)
	_tw().tween_property(_title, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	await get_tree().create_timer(1.35, true).timeout
	if not is_instance_valid(_root):
		return
	var out := _tw()
	out.tween_property(_root, "modulate:a", 0.0, 0.4)
	await out.finished
	team_chosen.emit(team)
	queue_free()
