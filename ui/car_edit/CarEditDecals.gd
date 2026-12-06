extends "res://ui/car_edit/CarEditControls.gd"


# ═════════════════════════════ ملصقات السيارة (Decal): لوحة التحكم ═════════════════════════════
# كل تغيير: يحدّث القائمة (مسودة في CarDecals) ثم يصدر decals_changed فيتطبق فوراً على السيارة.
# المنزلقات لا تُعاد بناؤها أثناء السحب؛ إعادة البناء فقط عند تغيّر البنية (إضافة/حذف/تحديد/سطح/ترتيب).

func _dc_list() -> Array:
	return CarDecals.get_list(_car_id)


func _dc_save(list: Array) -> void:
	var cid := _car_id
	CarDecals.set_list(cid, list)
	decals_changed.emit(cid)


func _dc_notify(t: String) -> void:
	if _dc_msg == null or not is_instance_valid(_dc_msg):
		return
	_dc_msg.text = t
	var stamp := Time.get_ticks_msec()
	_dc_msg.set_meta("stamp", stamp)
	get_tree().create_timer(3.0).timeout.connect(func() -> void:
		if is_instance_valid(_dc_msg) and int(_dc_msg.get_meta("stamp", 0)) == stamp:
			_dc_msg.text = "")


func _dc_add(sid: String) -> void:
	var list := _dc_list()
	list.append(StickerDB.default_placement(sid))
	_dc_sel = list.size() - 1
	_dc_save(list)
	_dc_build()


## ── واجهة مربع التحكم على السيارة (StickerGizmo) ──
func dc_selected() -> Dictionary:
	if _sel_tab < 0 or String(TABS[_sel_tab][0]) != "الملصقات":
		return {}
	var list := _dc_list()
	if _dc_sel < 0 or _dc_sel >= list.size():
		return {}
	return list[_dc_sel]


func dc_car_id() -> String:
	return _car_id


func dc_gizmo_set(vals: Dictionary) -> void:
	_dc_set_multi(vals)
	var l := _dc_list()
	if _dc_sel >= 0 and _dc_sel < l.size():
		_dc_refresh_sliders(l[_dc_sel])


func dc_gizmo_action(act: String) -> void:
	_dc_action(act)


func dc_gizmo_done() -> void:
	_dc_build()


## يعدّل قيمة/قيم في الملصق المحدد بدون إعادة بناء الواجهة
func _dc_set_multi(vals: Dictionary) -> void:
	var list := _dc_list()
	if _dc_sel < 0 or _dc_sel >= list.size():
		return
	for key in vals:
		list[_dc_sel][key] = vals[key]
	_dc_save(list)


func _dc_set(key: String, v: Variant) -> void:
	_dc_set_multi({key: v})


## أمثلة العرض: حجم الملصق الفعلي بالسنتيمتر
func _dc_dims(p: Dictionary) -> Vector2:
	return StickerDB.final_size(p) * 100.0


func _dc_slider_state(key: String, p: Dictionary) -> Array:
	match key:
		"scale":
			var t := log(float(p["scale"]) / StickerDB.SCALE_MIN) / log(StickerDB.SCALE_MAX / StickerDB.SCALE_MIN)
			return [t, "%d%%" % roundi(float(p["scale"]) * 100.0)]
		"stretch_x":
			var t2 := log(float(p["stretch_x"]) / StickerDB.STRETCH_MIN) / log(StickerDB.STRETCH_MAX / StickerDB.STRETCH_MIN)
			return [t2, "%d سم" % roundi(_dc_dims(p).x)]
		"stretch_y":
			var t3 := log(float(p["stretch_y"]) / StickerDB.STRETCH_MIN) / log(StickerDB.STRETCH_MAX / StickerDB.STRETCH_MIN)
			return [t3, "%d سم" % roundi(_dc_dims(p).y)]
		"rotation":
			return [(float(p["rotation"]) - StickerDB.ROT_MIN) / (StickerDB.ROT_MAX - StickerDB.ROT_MIN), "%d°" % roundi(float(p["rotation"]))]
		"opacity":
			return [float(p["opacity"]), "%d%%" % roundi(float(p["opacity"]) * 100.0)]
		"depth":
			return [(float(p["depth"]) - StickerDB.DEPTH_MIN) / (StickerDB.DEPTH_MAX - StickerDB.DEPTH_MIN), "%d سم" % roundi(float(p["depth"]) * 100.0)]
	return [0.0, ""]


func _dc_refresh_sliders(p: Dictionary) -> void:
	for key in _dc_sliders:
		var sl: DSlider = _dc_sliders[key]
		if is_instance_valid(sl):
			var st := _dc_slider_state(String(key), p)
			sl.set_state(float(st[0]), String(st[1]))


## منزلق بعنوان وقيمة. اللوحة تحوّل 0..1 للقيمة الحقيقية وتحفظها
func _dc_add_slider(key: String, title: String, p: Dictionary) -> void:
	var sl := DSlider.new(title, _font, _k)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var st := _dc_slider_state(key, p)
	sl.set_state(float(st[0]), String(st[1]))
	_dc_box.add_child(sl)
	_dc_sliders[key] = sl
	sl.changed.connect(func(t: float) -> void: _dc_slider_changed(key, t))


func _dc_slider_changed(key: String, t: float) -> void:
	var list := _dc_list()
	if _dc_sel < 0 or _dc_sel >= list.size():
		return
	var p: Dictionary = list[_dc_sel]
	match key:
		"scale":
			p["scale"] = StickerDB.SCALE_MIN * pow(StickerDB.SCALE_MAX / StickerDB.SCALE_MIN, t)
		"stretch_x", "stretch_y":
			var other := "stretch_y" if key == "stretch_x" else "stretch_x"
			var old := float(p[key])
			var nv := StickerDB.STRETCH_MIN * pow(StickerDB.STRETCH_MAX / StickerDB.STRETCH_MIN, t)
			if _dc_lock:
				# قفل النسبة: العرض والطول يتغيران بنفس العامل (يوقف عند حد أي منهما)
				var f := nv / old
				f = clampf(f, StickerDB.STRETCH_MIN / old, StickerDB.STRETCH_MAX / old)
				f = clampf(f, StickerDB.STRETCH_MIN / float(p[other]), StickerDB.STRETCH_MAX / float(p[other]))
				p[key] = old * f
				p[other] = float(p[other]) * f
			else:
				p[key] = nv
		"rotation":
			p["rotation"] = lerpf(StickerDB.ROT_MIN, StickerDB.ROT_MAX, t)
			if absf(float(p["rotation"])) < 3.0:
				p["rotation"] = 0.0   # مغناطيس عند الصفر
		"opacity":
			p["opacity"] = t
		"depth":
			p["depth"] = lerpf(StickerDB.DEPTH_MIN, StickerDB.DEPTH_MAX, t)
	list[_dc_sel] = p
	_dc_save(list)
	# نقرأ القيم بعد التصحيح (clamp) ونحدّث باقي المنزلقات (قفل النسبة يحرك العرض والطول معاً)
	var back := _dc_list()
	if _dc_sel < back.size():
		_dc_refresh_sliders(back[_dc_sel])


## يبني قسم الملصقات: قائمة ملصقات السيارة + أزرار + (للمحدد) لوحة التحكم الكاملة
func _dc_build() -> void:
	if _dc_box == null or not is_instance_valid(_dc_box):
		return
	for c in _dc_box.get_children():
		_dc_box.remove_child(c)
		if c != _dc_msg:   # رسالة التنبيه تبقى وتُعاد إضافتها
			c.queue_free()
	_dc_sliders.clear()
	_dc_pad = null
	var list := _dc_list()
	if list.is_empty():
		_dc_sel = -1
	elif _dc_sel < 0 or _dc_sel >= list.size():
		_dc_sel = list.size() - 1
	_dc_box.add_child(_lbl("ملصقات السيارة  (%d)" % CarDecals.slots_used(list), 22, YELLOW))
	if _dc_msg != null and is_instance_valid(_dc_msg):
		if _dc_msg.get_parent() != null:
			_dc_msg.get_parent().remove_child(_dc_msg)
		_dc_box.add_child(_dc_msg)
	if list.is_empty():
		var hint := _lbl("اضغط ملصقاً من الشريط السفلي لإضافته، وبعدها تظهر أدوات التحكم هنا.", 20, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.custom_minimum_size = Vector2(300, 90) * _k
		_dc_box.add_child(hint)
		return
	# قائمة الملصقات (الأعلى بالترتيب = فوق الباقي): اضغط لتحديد ملصق
	var fl := _flow(_dc_box)
	var tiles: Array = []
	for i in range(list.size()):
		var t := DecalTile.new(String(list[i]["id"]), i, _k, _sticker_checker(), _font)
		t.custom_minimum_size = Vector2(78, 78) * _k
		t.selected = (i == _dc_sel)
		fl.add_child(t)
		tiles.append(t)
	for t in tiles:
		t.tapped.connect(func() -> void:
			var idx := tiles.find(t)
			if idx == _dc_sel:
				return
			_dc_sel = idx
			_dc_build())
	var p: Dictionary = list[_dc_sel]
	# أزرار: نسخ / حذف / فوق / تحت
	var row := _flow(_dc_box)
	for spec in [["نسخ", "copy"], ["حذف", "del"], ["فوق ▲", "up"], ["تحت ▼", "down"]]:
		var b := Chip.new(String(spec[0]), _font, maxi(8, int(21 * _k)), _k)
		b.custom_minimum_size = Vector2(82, 52) * _k
		row.add_child(b)
		var act := String(spec[1])
		b.tapped.connect(func() -> void: _dc_action(act))
	# الموضع على الهيكل بالسحب
	_dc_box.add_child(_lbl("الموضع على الهيكل — اسحب", 21, MUTED))
	var pad := DPad.new(_font, _k)
	pad.custom_minimum_size = Vector2(10, 230) * _k
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad.setup(StickerDB.thumb(String(p["id"])), StickerDB.name_of_surface(String(p["surface"])), float(p["u"]), float(p["v"]))
	pad.moved.connect(func(u: float, v: float) -> void: _dc_set_multi({"u": u, "v": v}))
	_dc_box.add_child(pad)
	_dc_pad = pad
	# السطح
	var sfl := _flow(_dc_box)
	var sgroup: Array = []
	for s in StickerDB.SURFACES:
		var c := Chip.new(String(s["name"]), _font, maxi(8, int(20 * _k)), _k)
		c.custom_minimum_size = Vector2(104, 50) * _k
		c.selected = (String(s["id"]) == String(p["surface"]))
		sfl.add_child(c)
		sgroup.append(c)
	for c in sgroup:
		var sid := String(StickerDB.SURFACES[sgroup.find(c)]["id"])
		c.tapped.connect(func() -> void:
			if sid == String(_dc_list()[_dc_sel]["surface"]):
				return
			_dc_set_multi({"surface": sid, "u": 0.0, "v": 0.0})
			_dc_build())
	# الحجم / العرض / الطول (مع قفل النسبة) / الزاوية / الشفافية / العمق
	_dc_add_slider("scale", "الحجم", p)
	_dc_add_slider("stretch_x", "العرض", p)
	_dc_add_slider("stretch_y", "الطول", p)
	var lk := Chip.new("قفل النسبة", _font, maxi(8, int(21 * _k)), _k)
	lk.custom_minimum_size = Vector2(10, 50) * _k
	lk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lk.selected = _dc_lock
	_dc_box.add_child(lk)
	lk.tapped.connect(func() -> void:
		_dc_lock = not _dc_lock
		lk.selected = _dc_lock
		lk.queue_redraw())
	_dc_add_slider("rotation", "الزاوية", p)
	_dc_add_slider("opacity", "الشفافية", p)
	_dc_add_slider("depth", "عمق الإسقاط (للانحناءات)", p)
	# قلب أفقي / عمودي / تناظر
	var ffl := _flow(_dc_box)
	for spec2 in [["قلب أفقي", "flip_x"], ["قلب عمودي", "flip_y"], ["تناظر", "mirror"]]:
		var key := String(spec2[1])
		var fc := Chip.new(String(spec2[0]), _font, maxi(8, int(21 * _k)), _k)
		fc.custom_minimum_size = Vector2(104, 52) * _k
		fc.selected = bool(p[key])
		ffl.add_child(fc)
		fc.tapped.connect(func() -> void: _dc_toggle(key, fc))
	# تلوين الملصق: يصبغ الملصق بلون واحد (الشفافية الأصلية للصورة تبقى)
	var init_col: Color = p["tint"] if float(p["tint_amount"]) > 0.001 else Color.WHITE
	var co := ColorOpt.new("تلوين الملصق", init_col, _font, _k)
	_dc_box.add_child(co)
	co.changed.connect(func(c: Color) -> void: _dc_set_multi({"tint": c, "tint_amount": 1.0}))
	if float(p["tint_amount"]) > 0.001:
		var rm := Chip.new("إزالة اللون", _font, maxi(8, int(21 * _k)), _k)
		rm.custom_minimum_size = Vector2(10, 50) * _k
		rm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_dc_box.add_child(rm)
		rm.tapped.connect(func() -> void:
			_dc_set_multi({"tint_amount": 0.0})
			_dc_build())


func _dc_toggle(key: String, chip: Chip) -> void:
	var list := _dc_list()
	if _dc_sel < 0 or _dc_sel >= list.size():
		return
	var nv := not bool(list[_dc_sel][key])
	if key == "mirror" and nv:
		list[_dc_sel][key] = true
	list[_dc_sel][key] = nv
	_dc_save(list)
	chip.selected = nv
	chip.queue_redraw()


func _dc_action(act: String) -> void:
	var list := _dc_list()
	if _dc_sel < 0 or _dc_sel >= list.size():
		return
	match act:
		"del":
			list.remove_at(_dc_sel)
			_dc_sel = mini(_dc_sel, list.size() - 1)
		"copy":
			var c: Dictionary = (list[_dc_sel] as Dictionary).duplicate(true)
			list.insert(_dc_sel + 1, c)
			c["u"] = clampf(float(c["u"]) + 0.12, StickerDB.UV_MIN, StickerDB.UV_MAX)
			c["v"] = clampf(float(c["v"]) + 0.12, StickerDB.UV_MIN, StickerDB.UV_MAX)
			_dc_sel += 1
		"up":
			if _dc_sel >= list.size() - 1:
				return
			var tmp: Variant = list[_dc_sel]
			list[_dc_sel] = list[_dc_sel + 1]
			list[_dc_sel + 1] = tmp
			_dc_sel += 1
		"down":
			if _dc_sel <= 0:
				return
			var tmp2: Variant = list[_dc_sel]
			list[_dc_sel] = list[_dc_sel - 1]
			list[_dc_sel - 1] = tmp2
			_dc_sel -= 1
	_dc_save(list)
	_dc_build()
