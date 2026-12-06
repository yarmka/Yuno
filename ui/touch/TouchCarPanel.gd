extends "res://ui/touch/TouchInput.gd"


## Rows of the settings list: the helicopter's while flying one, the car's otherwise.
func _setting_rows() -> Array:
	if heli_getout:
		return HELI_SETTING_ROWS
	var rows: Array = CAR_SETTING_ROWS if (car_awd_ok and not car_gunner and not car_passenger) else []
	if car_aim_ok:
		rows = rows + ARMOR_SETTING_ROWS
	return rows


func _setting_is_on(id: String) -> bool:
	return heli_setting_on(id) if heli_getout else bool(car_settings.get(id, false))


func _setting_toggle(id: String) -> void:
	if heli_getout:
		heli_settings[id] = not heli_setting_on(id)
	else:
		car_settings[id] = not bool(car_settings.get(id, false))


func _heli_rows_per_col() -> int:
	return int(ceil(float(HELI_SETTING_ROWS.size()) / float(HELI_SET_COLS)))


## Drop-down of the car / helicopter settings, under the gear button (screen pixels).
func _car_settings_rect() -> Rect2:
	var w := 430.0 * _s
	var h := (HEADER_H + GAUGE_H + ROW_H * float(_setting_rows().size()) + 14.0 + REPAIR_H) * _s
	if heli_getout:
		w = (HELI_CELL_W * float(HELI_SET_COLS) + 28.0) * _s
		h = (HEADER_H + HELI_CELL_H * float(_heli_rows_per_col()) + 14.0) * _s
	var e := 1.0 - pow(1.0 - _cs_t, 3.0)
	var tl := _ref_to_screen(Vector2(14, 112), "tl")
	tl.x -= (1.0 - e) * (w + 40.0 * _s)   # slides out from the left edge of the screen
	return Rect2(tl, Vector2(w, h))


## Screen rect of one row / cell of the list (the whole row for the car, a cell of the 3-column grid for the helicopter).
func _setting_cell(i: int, r: Rect2) -> Rect2:
	if heli_getout:
		var per := _heli_rows_per_col()
		var col := floori(float(i) / float(per))
		var row := i % per
		return Rect2(r.position + Vector2(14.0 + HELI_CELL_W * float(col), HEADER_H + HELI_CELL_H * float(row)) * _s, Vector2(HELI_CELL_W, HELI_CELL_H) * _s)
	return Rect2(r.position + Vector2(0.0, HEADER_H + GAUGE_H + ROW_H * float(i)) * _s, Vector2(r.size.x, ROW_H * _s))


## The repair button (screen px), at the bottom of the car settings panel.
func _repair_rect(r: Rect2) -> Rect2:
	return Rect2(r.position + Vector2(22.0, (HEADER_H + GAUGE_H + ROW_H * float(_setting_rows().size()) + 14.0 + 10.0)) * _s, Vector2(r.size.x - 44.0 * _s, 72.0 * _s))


## Car.gd answers the repair button: ok = repaired / nothing to repair, false = not enough money.
func show_repair_result(ok: bool, msg: String) -> void:
	_repair_msg = msg
	_repair_msg_ok = ok
	_canvas.queue_redraw()
	get_tree().create_timer(2.2).timeout.connect(func() -> void:
		_repair_msg = ""
		if is_instance_valid(_canvas):
			_canvas.queue_redraw())


func _draw_repair_button(c: CanvasItem, r: Rect2) -> void:
	var b := _repair_rect(r)
	var can: bool = Wallet.balance() >= CAR_REPAIR_PRICE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.18, 0.62, 0.36, 1.0) if can else Color(0.42, 0.28, 0.28, 1.0)
	sb.set_corner_radius_all(int(18.0 * _s))
	c.draw_style_box(sb, b)
	var font := UIKit.font(true)
	var txt := "تصليح السيارة كاملة  %d" % CAR_REPAIR_PRICE
	var col := Color.WHITE
	var with_logo := true
	if _repair_msg != "":
		txt = _repair_msg
		col = Color(1, 1, 1, 1) if _repair_msg_ok else Color(1.0, 0.8, 0.7, 1)
		with_logo = false
	var fpx := int(24.0 * _s)
	var base_y: float = b.position.y + b.size.y * 0.5 + 9.0 * _s
	if not with_logo:
		c.draw_string(font, Vector2(b.position.x, base_y), txt, HORIZONTAL_ALIGNMENT_CENTER, b.size.x, fpx, col)
		return
	# "<text> <riyal logo>" centred together
	var logo_h: float = float(fpx) * 0.9
	var lw: float = Wallet.icon_width(logo_h)
	var tw: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fpx).x
	var total: float = tw + 8.0 * _s + lw
	var x0: float = b.position.x + (b.size.x - total) * 0.5
	c.draw_string(font, Vector2(x0, base_y), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fpx, col)
	Wallet.draw_icon(c, Vector2(x0 + tw + 8.0 * _s, base_y - logo_h * 0.95), logo_h, col)


func _draw_car_settings() -> void:
	var c := _canvas
	var r := _car_settings_rect()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.08, 0.92)
	sb.set_corner_radius_all(int(22.0 * _s))
	sb.set_border_width_all(maxi(1, int(2.0 * _s)))
	sb.border_color = Color(1, 1, 1, 0.14)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = int(14.0 * _s)
	c.draw_style_box(sb, r)
	var font := UIKit.font(true)
	var pad := 26.0 * _s
	var title := "إعدادات الهليكوبتر (أطفئ ميزة لتجربتها)" if heli_getout else "إعدادات السيارة"
	c.draw_string(font, Vector2(r.position.x, r.position.y + 40.0 * _s), title, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, int(24.0 * _s), Color(1, 1, 1, 0.95))
	if not heli_getout:
		_draw_car_health(c, r)
		_draw_repair_button(c, r)
	var rows := _setting_rows()
	for i in rows.size():
		var row: Dictionary = rows[i]
		var cell := _setting_cell(i, r)
		var on := _setting_is_on(String(row["id"]))
		var tb := StyleBoxFlat.new()
		tb.bg_color = Color(0.26, 0.60, 0.98, 1.0) if on else Color(0.32, 0.34, 0.38, 1.0)
		if heli_getout:
			var cp := 14.0 * _s
			c.draw_line(Vector2(cell.position.x + cp, cell.position.y), Vector2(cell.end.x - cp, cell.position.y), Color(1, 1, 1, 0.10), maxf(1.0, _s))
			c.draw_string(font, Vector2(cell.position.x + cp, cell.position.y + 40.0 * _s), String(row["label"]), HORIZONTAL_ALIGNMENT_RIGHT, cell.size.x - cp * 2.0, int(21.0 * _s), Color(1, 1, 1, 0.97))
			var sw2 := Vector2(58.0, 32.0) * _s
			var sp2 := Vector2(cell.position.x + cp, cell.position.y + 16.0 * _s)
			tb.set_corner_radius_all(int(sw2.y * 0.5))
			c.draw_style_box(tb, Rect2(sp2, sw2))
			var kx2 := sp2.x + (sw2.x - sw2.y * 0.5 - 3.0 * _s) if on else sp2.x + sw2.y * 0.5 + 3.0 * _s
			c.draw_circle(Vector2(kx2, sp2.y + sw2.y * 0.5), sw2.y * 0.5 - 4.0 * _s, Color.WHITE, true, -1.0, true)
			continue
		var y0 := cell.position.y
		c.draw_line(Vector2(r.position.x + pad, y0), Vector2(r.end.x - pad, y0), Color(1, 1, 1, 0.10), maxf(1.0, _s))
		c.draw_string(font, Vector2(r.position.x + pad, y0 + 38.0 * _s), String(row["label"]), HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - pad * 2.0, int(25.0 * _s), Color(1, 1, 1, 0.97))
		c.draw_string(UIKit.font(false), Vector2(r.position.x + pad, y0 + 68.0 * _s), String(row["info"]), HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - pad * 2.0, int(17.0 * _s), Color(1, 1, 1, 0.55))
		# switch (left side)
		var sw := Vector2(74.0, 40.0) * _s
		var sp := Vector2(r.position.x + pad, y0 + 26.0 * _s)
		tb.set_corner_radius_all(int(sw.y * 0.5))
		c.draw_style_box(tb, Rect2(sp, sw))
		var kx := sp.x + (sw.x - sw.y * 0.5 - 4.0 * _s) if on else sp.x + sw.y * 0.5 + 4.0 * _s
		c.draw_circle(Vector2(kx, sp.y + sw.y * 0.5), sw.y * 0.5 - 5.0 * _s, Color.WHITE, true, -1.0, true)


func set_car_health(hp: float, hp_max: float) -> void:
	hp_max = maxf(hp_max, 1.0)
	if absf(hp - car_hp) > 0.01 or hp_max != car_hp_max:
		car_hp = hp
		car_hp_max = hp_max
		if car_mode and _cs_t > 0.01:
			_canvas.queue_redraw()


## The car health ring: dark track, tick marks, a rounded arc that shrinks with the health (green -> yellow -> red) and the number in the middle.
## At CAR_HP_PULSE hp or less the arc turns red and the whole ring pulses (faster while the car burns) with a light ring spreading out of it.
func _draw_car_health(c: CanvasItem, r: Rect2) -> void:
	var font := UIKit.font(true)
	var ctr := Vector2(r.position.x + r.size.x * 0.5, r.position.y + (HEADER_H + 122.0) * _s)
	var rad := 80.0 * _s
	var w := 15.0 * _s
	var frac := clampf(_car_hp_shown / car_hp_max, 0.0, 1.0)
	var hk := car_hp_max / 600.0   # the thresholds are for a 600 HP car: they scale with the car's max HP (armored truck)
	var low := car_hp <= CAR_HP_PULSE * hk and car_hp > 0.0
	var fire := car_hp <= CAR_HP_BURN * hk and car_hp > 0.0
	var ph := 0.0
	if low:
		ph = 0.5 + 0.5 * sin(_hp_pulse_t * TAU * (3.4 if fire else 1.7))
	var col: Color
	if low:
		col = Color(0.78, 0.10, 0.10).lerp(Color(1.0, 0.30, 0.26), ph)
	elif frac > 0.5:
		col = Color(0.98, 0.80, 0.16).lerp(Color(0.26, 0.86, 0.46), (frac - 0.5) * 2.0)
	else:
		col = Color(0.95, 0.30, 0.20).lerp(Color(0.98, 0.80, 0.16), frac * 2.0)
	if car_hp <= 0.0:
		col = Color(0.4, 0.4, 0.42)
	# soft disc behind the ring
	c.draw_circle(ctr, rad + w * 1.4, Color(1, 1, 1, 0.04), true, -1.0, true)
	c.draw_circle(ctr, rad - w * 0.9, Color(0, 0, 0, 0.28), true, -1.0, true)
	# a light ring that spreads out of the pulsing ring
	if low:
		c.draw_arc(ctr, rad + w * 0.5 + ph * 20.0 * _s, 0.0, TAU, 72, Color(col.r, col.g, col.b, 0.38 * (1.0 - ph)), 3.0 * _s, true)
	# tick marks every 5 %, longer every 25 %
	for i in 40:
		var a := -PI * 0.5 + TAU * float(i) / 40.0
		var d := Vector2(cos(a), sin(a))
		var big := i % 10 == 0
		var t0 := rad + w * 0.5 + 5.0 * _s
		var t1 := t0 + (9.0 if big else 5.0) * _s
		var lit := float(i) / 40.0 < frac
		c.draw_line(ctr + d * t0, ctr + d * t1, Color(col.r, col.g, col.b, 0.75) if lit else Color(1, 1, 1, 0.16), (2.4 if big else 1.6) * _s, true)
	# track
	c.draw_arc(ctr, rad, 0.0, TAU, 96, Color(1, 1, 1, 0.09), w, true)
	# value arc (starts at the top, goes clockwise) with a glow under it and round ends
	if frac > 0.002:
		var a0 := -PI * 0.5
		var a1 := a0 + TAU * frac
		var wv := w * (1.0 + 0.22 * ph)
		var pts := maxi(8, int(96.0 * frac))
		c.draw_arc(ctr, rad, a0, a1, pts, Color(col.r, col.g, col.b, 0.22 + 0.18 * ph), wv * 1.9, true)
		c.draw_arc(ctr, rad, a0, a1, pts, col, wv, true)
		c.draw_circle(ctr + Vector2(cos(a0), sin(a0)) * rad, wv * 0.5, col, true, -1.0, true)
		c.draw_circle(ctr + Vector2(cos(a1), sin(a1)) * rad, wv * 0.5, col.lightened(0.18), true, -1.0, true)
	# inner thin ring
	c.draw_arc(ctr, rad - w * 1.25, 0.0, TAU, 72, Color(1, 1, 1, 0.12), maxf(1.0, _s), true)
	# the number
	var txt_col := Color(1, 1, 1, 0.97)
	if low:
		txt_col = Color(1.0, 0.45 - 0.2 * ph, 0.4 - 0.15 * ph, 1.0)
	c.draw_string(font, Vector2(ctr.x - 70.0 * _s, ctr.y - 26.0 * _s), "HP", HORIZONTAL_ALIGNMENT_CENTER, 140.0 * _s, int(19.0 * _s), Color(1, 1, 1, 0.5))
	c.draw_string(font, Vector2(ctr.x - 70.0 * _s, ctr.y + 20.0 * _s), str(int(ceil(_car_hp_shown))), HORIZONTAL_ALIGNMENT_CENTER, 140.0 * _s, int(52.0 * _s), txt_col)
	c.draw_string(UIKit.font(false), Vector2(ctr.x - 70.0 * _s, ctr.y + 46.0 * _s), "/ %d" % int(car_hp_max), HORIZONTAL_ALIGNMENT_CENTER, 140.0 * _s, int(17.0 * _s), Color(1, 1, 1, 0.45))
	# state under the ring
	var status := "سليمة"
	if car_hp <= 0.0:
		status = "مدمّرة"
	elif fire:
		status = "حريق! ابتعد"
	elif low:
		status = "حالة خطرة"
	elif frac < 0.6:
		status = "متضررة"
	c.draw_string(font, Vector2(r.position.x, ctr.y + rad + 46.0 * _s), status, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, int(23.0 * _s), col if (low or car_hp <= 0.0) else Color(1, 1, 1, 0.8))
