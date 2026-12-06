extends "res://ui/team_select/TeamBuild.gd"


## الحالة الابتدائية: كل شيء مخفي (الخلفية داكنة تماماً) حتى يبدأ الأنميشن.
func _prepare_intro() -> void:
	var H: float = _size.y
	var bar_h: float = H * BAR_FRAC
	_content.modulate.a = 0.0
	_backdrop.reveal = 0.0
	_backdrop.seam = 0.0
	_bar_top.position.y = -bar_h
	_bar_bot.position.y = H
	_vs.scale = Vector2.ZERO
	_line.scale.x = 0.0
	_sub.modulate.a = 0.0
	_bot_btn.modulate.a = 0.0
	_auto_btn.modulate.a = 0.0


func _play_intro() -> void:
	var u: float = _u
	var H: float = _size.y
	var bar_h: float = H * BAR_FRAC
	_content.modulate.a = 1.0

	# 1) الشريطان السينمائيان
	var tb := _tw()
	tb.set_parallel(true)
	tb.tween_property(_bar_top, "position:y", 0.0, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tb.tween_property(_bar_bot, "position:y", H - bar_h, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	# 2) خط القطع ينزل ثم النصفان يصطدمان في المنتصف
	var ts := _tw()
	ts.tween_property(_backdrop, "seam", 1.0, 0.42).set_delay(0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var t_rev := _tw()
	t_rev.tween_property(_backdrop, "reveal", 1.0, 0.85).set_delay(0.5).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)

	# 3) وميض + اهتزاز عند الاصطدام
	get_tree().create_timer(0.72, true).timeout.connect(func():
		if not is_instance_valid(_backdrop):
			return
		UiSfx.play(get_tree(), UiSfx.ON)
		_tw().tween_property(_backdrop, "flash", 0.0, 0.55).from(1.0)
		_shake(0.32, 9.0 * u))

	# 4) العنوان
	_slide(_title, Vector2(0, -38.0 * u), 0.85, 0.6)
	_title.pivot_offset = _title.size * 0.5
	_title.scale = Vector2(0.86, 0.86)
	_tw().tween_property(_title, "scale", Vector2.ONE, 0.7).set_delay(0.85).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var ts2 := _tw()
	ts2.set_parallel(true)
	ts2.tween_property(_sub, "modulate:a", 1.0, 0.5).set_delay(1.05)
	ts2.tween_property(_line, "scale:x", 1.0, 0.55).set_delay(1.0).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)

	# 5) الشارات
	for c in _content.get_children():
		if c is Label and c != _title and c != _sub and c != _toast:
			_slide(c as Control, Vector2(0, -22.0 * u), 1.15, 0.5)

	# 6) البطاقتان من الجانبين ثم خانات اللاعبين وحدة وحدة
	_pop_in(_cards[FpsTeams.RED] as Control, Vector2(-380.0 * u, 0), 0.9, 0.8)
	_pop_in(_cards[FpsTeams.BLUE] as Control, Vector2(380.0 * u, 0), 1.0, 0.8)
	for team in [FpsTeams.RED, FpsTeams.BLUE]:
		var side: float = -1.0 if team == FpsTeams.RED else 1.0
		var rows: Array = _rows[team]
		for i in rows.size():
			_slide(rows[i] as Control, Vector2(side * 34.0 * u, 0), 1.45 + float(i) * 0.08, 0.4)

	# 7) VS بتكبير مع ارتداد
	var tv := _tw()
	tv.tween_property(_vs, "scale", Vector2.ONE, 0.6).set_delay(1.1).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	# 8) الأزرار السفلية
	_slide(_auto_btn, Vector2(0, 56.0 * u), 1.6, 0.5)
	_slide(_bot_btn, Vector2(0, 56.0 * u), 1.68, 0.5)
	if not BOTS_ENABLED:
		get_tree().create_timer(2.3, true).timeout.connect(func():
			if is_instance_valid(_bot_btn) and not _busy:
				_bot_btn.modulate.a = 0.62)

	# 9) جاهز للاستقبال
	await get_tree().create_timer(1.85, true).timeout
	if not is_instance_valid(_root):
		return
	_input_ready = true
	_auto_left = AUTO_ASSIGN_SECONDS if _in_room else 0.0
	_start_vs_pulse()
	_start_idle()


## دخول بقفزة: انزلاق + تكبير مع ارتداد خفيف.
func _pop_in(c: Control, from: Vector2, delay: float, dur: float) -> void:
	if not is_instance_valid(c):
		return
	var target: Vector2 = c.position
	c.modulate.a = 0.0
	c.position = target + from
	c.scale = Vector2.ONE * 0.86
	var t := _tw()
	t.set_parallel(true)
	t.tween_property(c, "modulate:a", 1.0, dur * 0.5).set_delay(delay)
	t.tween_property(c, "position", target, dur).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(c, "scale", Vector2.ONE, dur * 1.15).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## حركات خاملة مستمرة: الشارات والعنوان يطفون، النص الفرعي يتنفس، الخط يتمدد.
func _start_idle() -> void:
	var u: float = _u
	var n: int = 0
	for c in _content.get_children():
		if c is Label and c != _toast and c != _sub:
			var amp: float = (2.0 if c == _title else 3.0) * u
			var dur: float = 1.7 + 0.35 * float(n)
			var tw := _tw()
			tw.set_loops()
			tw.tween_property(c, "position:y", -amp, dur).as_relative().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			tw.tween_property(c, "position:y", amp, dur).as_relative().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			n += 1
	var ts := _tw()
	ts.set_loops()
	ts.tween_property(_sub, "modulate:a", 0.5, 1.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	ts.tween_property(_sub, "modulate:a", 1.0, 1.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var tl := _tw()
	tl.set_loops()
	tl.tween_property(_line, "scale:x", 1.4, 1.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tl.tween_property(_line, "scale:x", 1.0, 1.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _start_vs_pulse() -> void:
	if _vs_tween != null and _vs_tween.is_valid():
		_vs_tween.kill()
	_vs_tween = _tw()
	_vs_tween.set_loops()
	_vs_tween.tween_property(_vs, "scale", Vector2.ONE * 1.07, 0.85).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_vs_tween.tween_property(_vs, "scale", Vector2.ONE, 0.85).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _shake(dur: float, amp: float) -> void:
	var t := _tw()
	t.tween_method(_shake_step.bind(amp), 0.0, 1.0, dur)
	t.tween_callback(_shake_end)


func _shake_step(k: float, amp: float) -> void:
	if is_instance_valid(_content):
		var f: float = 1.0 - k
		_content.position = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * amp * f


func _shake_end() -> void:
	if is_instance_valid(_content):
		_content.position = Vector2.ZERO


# ───────────────────────────── التفاعل ─────────────────────────────

func _hover(team: String, on: bool) -> void:
	if _busy or not _input_ready:
		return
	var card: TeamCard = _cards[team]
	var other: TeamCard = _cards[FpsTeams.BLUE if team == FpsTeams.RED else FpsTeams.RED]
	var t := _tw()
	t.set_parallel(true)
	t.tween_property(card, "hover", 1.0 if on else 0.0, 0.18)
	t.tween_property(card, "scale", Vector2.ONE * (1.03 if on else 1.0), 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(other, "dim", 0.35 if on else 0.0, 0.2)
	var sh: float = 0.0
	if on:
		sh = 0.45 if team == FpsTeams.RED else -0.45
	t.tween_property(_backdrop, "shift", sh, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _press(team: String, down: bool) -> void:
	if _busy or not _input_ready:
		return
	var card: TeamCard = _cards[team]
	var t := _tw()
	var to: float = 0.97 if down else 1.03
	t.tween_property(card, "scale", Vector2.ONE * to, 0.1).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
