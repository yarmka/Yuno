extends "res://ui/team_select/TeamCore.gd"


func _tw() -> Tween:
	var t := create_tween()
	t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	return t


# ───────────────────────────── البناء ─────────────────────────────

func _build() -> void:
	_size = get_viewport().get_visible_rect().size
	_u = clampf(minf(_size.y / 720.0, _size.x / 1100.0), 0.4, 2.0)
	var u: float = _u
	var W: float = _size.x
	var H: float = _size.y
	var bar_h: float = H * BAR_FRAC

	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	_backdrop = Backdrop.new()
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.col_a = FpsTeams.team_color(FpsTeams.RED)
	_backdrop.col_b = FpsTeams.team_color(FpsTeams.BLUE)
	_root.add_child(_backdrop)

	_content = Control.new()
	_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_content)

	# العنوان
	_title = UI.label("اختر فريقك", int(52.0 * u), TEXT, true)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_put(_title, 0.0, bar_h + 8.0 * u, W, 66.0 * u, _content)
	_sub = UI.label("CHOOSE YOUR SIDE", int(16.0 * u), MUTED, true)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_put(_sub, 0.0, bar_h + 72.0 * u, W, 24.0 * u, _content)
	_line = ColorRect.new()
	_line.color = Color(1, 1, 1, 0.85)
	_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_put(_line, W * 0.5 - 70.0 * u, bar_h + 102.0 * u, 140.0 * u, 3.0 * u, _content)
	_line.pivot_offset = _line.size * 0.5

	# شارات الزوايا: اسم الماب + نمط اللعب (يسار) / اسم اللاعب (يمين)
	var chip_l := _chip("%s  ·  4 ضد 4" % _map_name, u)
	_content.add_child(chip_l)
	chip_l.position = Vector2(26.0 * u, bar_h + 14.0 * u)
	var chip_r := _chip(_player_name, u)
	_content.add_child(chip_r)
	chip_r.position = Vector2(W - chip_r.size.x - 26.0 * u, bar_h + 14.0 * u)
	# زر الرجوع للقائمة الرئيسية (نفس زر الرجوع في الجوال)
	_exit_btn = _ghost_button("رجوع", int(17.0 * u))
	_put(_exit_btn, 26.0 * u, bar_h + 58.0 * u, 110.0 * u, 38.0 * u, _content)
	_exit_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	UiFx.button(_exit_btn, 1.04)
	_exit_btn.pressed.connect(_toggle_exit_panel)

	# البطاقتان وشارة VS
	var vs_w: float = 120.0 * u
	var cw: float = minf(460.0 * u, W * 0.5 - vs_w * 0.5 - 22.0 * u)
	var ch: float = 420.0 * u
	var cy: float = bar_h + 124.0 * u
	var cx: float = W * 0.5
	_build_card(FpsTeams.RED, Vector2(cx - vs_w * 0.5 - cw, cy), Vector2(cw, ch))
	_build_card(FpsTeams.BLUE, Vector2(cx + vs_w * 0.5, cy), Vector2(cw, ch))
	_vs = VsBadge.new()
	_vs.col_a = FpsTeams.team_color(FpsTeams.RED)
	_vs.col_b = FpsTeams.team_color(FpsTeams.BLUE)
	_put(_vs, cx - vs_w * 0.5, cy + ch * 0.5 - vs_w * 0.5, vs_w, vs_w, _content)
	_vs.pivot_offset = _vs.size * 0.5
	var vs_lbl := UI.label("VS", int(38.0 * u), TEXT, true)
	vs_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vs_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_vs.add_child(vs_lbl)
	vs_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# الأزرار السفلية
	var by: float = cy + ch + 16.0 * u
	var bw: float = 270.0 * u
	var bh: float = 54.0 * u
	var gap: float = 20.0 * u
	_auto_btn = _ghost_button("توزيع تلقائي", int(21.0 * u))
	_put(_auto_btn, cx - bw - gap * 0.5, by, bw, bh, _content)
	_bot_btn = _ghost_button("العب ضد الروبوت", int(21.0 * u))
	_put(_bot_btn, cx + gap * 0.5, by, bw, bh, _content)
	UiFx.button(_auto_btn, 1.04)
	UiFx.button(_bot_btn, 1.04)
	_auto_btn.pressed.connect(_on_auto)
	_bot_btn.pressed.connect(_on_bots)
	if not BOTS_ENABLED:
		_bot_btn.modulate = Color(1, 1, 1, 0.62)
		_bot_badge = UI.label("قريباً", int(13.0 * u), Color(0.08, 0.08, 0.1), true)
		_bot_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_bot_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_bot_badge.add_theme_stylebox_override("normal", UI.box(Color(1.0, 0.82, 0.25), int(8.0 * u), Color(0, 0, 0, 0), 0, int(8.0 * u), int(1.0 * u)))
		_bot_btn.add_child(_bot_badge)
		_bot_badge.position = Vector2(bw - 54.0 * u, -9.0 * u)
		_bot_badge.size = Vector2(60.0 * u, 20.0 * u)

	# رسالة صغيرة (ممتلئ / قريباً)
	_toast = UI.label("", int(18.0 * u), Color(1.0, 0.82, 0.25), true)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_put(_toast, 0.0, by - 34.0 * u, W, 28.0 * u, _content)
	_toast.modulate.a = 0.0

	# الشريطان السينمائيان (فوق كل شيء)
	_bar_top = ColorRect.new()
	_bar_top.color = Color.BLACK
	_bar_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_put(_bar_top, 0.0, 0.0, W, bar_h, _root)
	_bar_bot = ColorRect.new()
	_bar_bot.color = Color.BLACK
	_bar_bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_put(_bar_bot, 0.0, H - bar_h, W, bar_h, _root)

	_refresh_slots()


func _put(c: Control, x: float, y: float, w: float, h: float, parent: Control) -> void:
	parent.add_child(c)
	c.position = Vector2(x, y)
	c.size = Vector2(w, h)


func _chip(text: String, u: float) -> Label:
	var l := UI.label(text, int(17.0 * u), TEXT, true)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_stylebox_override("normal", UI.box(Color(1, 1, 1, 0.08), int(18.0 * u), Color(1, 1, 1, 0.14), 1, int(16.0 * u), int(7.0 * u)))
	var f: Font = UI.font(true)
	var tw: float = f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(17.0 * u)).x
	l.size = Vector2(tw + 34.0 * u, 36.0 * u)
	return l


func _ghost_button(text: String, px: int) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", UI.font(true))
	b.add_theme_font_size_override("font_size", px)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	var r: int = int(27.0 * _u)
	b.add_theme_stylebox_override("normal", UI.box(Color(0.03, 0.035, 0.06, 0.78), r, Color(1, 1, 1, 0.30), 2, 12, 8))
	b.add_theme_stylebox_override("hover", UI.box(Color(1, 1, 1, 0.13), r, Color(1, 1, 1, 0.65), 2, 12, 8))
	b.add_theme_stylebox_override("pressed", UI.box(Color(1, 1, 1, 0.20), r, Color(1, 1, 1, 0.8), 2, 12, 8))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b


func _build_card(team: String, pos: Vector2, sz: Vector2) -> void:
	var u: float = _u
	var col: Color = FpsTeams.team_color(team)
	var card := TeamCard.new()
	card.team = team
	card.col = col
	card.u = u
	card.font = UI.font(true)
	_put(card, pos.x, pos.y, sz.x, sz.y, _content)
	card.pivot_offset = sz * 0.5
	_cards[team] = card

	var name_l := UI.label(FpsTeams.team_name(team), int(32.0 * u), TEXT, true)
	name_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_put(name_l, 92.0 * u, 16.0 * u, sz.x - 92.0 * u - 120.0 * u, 42.0 * u, card)
	var tag := UI.label("RED TEAM" if team == FpsTeams.RED else "BLUE TEAM", int(14.0 * u), col.lightened(0.25), true)
	tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_put(tag, 92.0 * u, 58.0 * u, 200.0 * u, 22.0 * u, card)

	var rows: Array = []
	for i in FpsTeams.TEAM_SIZE:
		var row := SlotRow.new()
		row.idx = i
		row.col = col
		row.u = u
		row.font = UI.font(true)
		_put(row, 16.0 * u, 112.0 * u + float(i) * 58.0 * u, sz.x - 32.0 * u, 50.0 * u, card)
		var nl := UI.label("", int(20.0 * u), TEXT, true)
		nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		nl.clip_text = true
		row.add_child(nl)
		nl.position = Vector2(50.0 * u, 0.0)
		nl.size = Vector2(row.size.x - 62.0 * u, row.size.y)
		row.name_label = nl
		rows.append(row)
	_rows[team] = rows

	var cta := UI.label("انضم للفريق", int(22.0 * u), Color.WHITE, true)
	cta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cta.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_put(cta, 16.0 * u, sz.y - 64.0 * u, sz.x - 32.0 * u, 48.0 * u, card)
	card.cta_label = cta

	# زر شفاف يغطي البطاقة كلها (نفس آلية أزرار مشروعك)
	var hit := Button.new()
	hit.flat = true
	hit.focus_mode = Control.FOCUS_NONE
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		hit.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	_put(hit, 0.0, 0.0, sz.x, sz.y, card)
	hit.pressed.connect(func(): _on_card(team))
	hit.mouse_entered.connect(func(): _hover(team, true))
	hit.mouse_exited.connect(func(): _hover(team, false))
	hit.button_down.connect(func(): _press(team, true))
	hit.button_up.connect(func(): _press(team, false))
	_hits.append(hit)


# ───────────────────────────── القائمة الحية ─────────────────────────────

func _refresh_slots() -> void:
	for team in [FpsTeams.RED, FpsTeams.BLUE]:
		if not _cards.has(team):
			continue
		var list: Array = FpsTeams.red if team == FpsTeams.RED else FpsTeams.blue
		var rows: Array = _rows[team]
		for i in rows.size():
			var row: SlotRow = rows[i]
			row.animate = _input_ready
			if i < list.size():
				var e: Dictionary = list[i]
				row.set_player(String(e.get("name", "")), bool(e.get("me", false)), bool(e.get("ready", false)))
			else:
				row.clear()
		var card: TeamCard = _cards[team]
		card.count = list.size()
		card.locked = list.size() >= FpsTeams.TEAM_SIZE
		if _waiting:
			card.cta_label.text = "فريقك" if team == FpsTeams.my_team else "الفريق الآخر"
		else:
			card.cta_label.text = "ممتلئ" if card.locked else "انضم للفريق"


# ───────────────────────────── أنميشن البداية ─────────────────────────────

func _slide(c: Control, from: Vector2, delay: float, dur: float) -> void:
	if not is_instance_valid(c):
		return
	var target: Vector2 = c.position
	c.modulate.a = 0.0
	c.position = target + from
	var t := _tw()
	t.set_parallel(true)
	t.tween_property(c, "modulate:a", 1.0, dur * 0.6).set_delay(delay)
	t.tween_property(c, "position", target, dur).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
