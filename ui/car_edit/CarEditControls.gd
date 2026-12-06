extends "res://ui/car_edit/CarEditEditor.gd"


func _og(title: String) -> VBoxContainer:
	var g := VBoxContainer.new()
	g.add_theme_constant_override("separation", int(6 * _k))
	if title != "":
		var l := _lbl(title, 21, MUTED)
		l.custom_minimum_size = Vector2(10, 34) * _k
		g.add_child(l)
	var wrap := MarginContainer.new()
	wrap.add_theme_constant_override("margin_top", int(6 * _k))
	wrap.add_child(g)
	_opts_vbox.add_child(wrap)
	return g


## خيار لون: دائرة بلون حالي (قوس قزح حولها)؛ تضغط عليها تنفتح عجلة الألوان وتختار أي لون
func _color(g: VBoxContainer, title: String, key: String, init: Color) -> void:
	var o := ColorOpt.new(title, init, _font, _k)
	g.add_child(o)
	_color_opts.append(o)
	o.opened.connect(func() -> void:
		for other in _color_opts:
			if is_instance_valid(other) and other != o:
				other.collapse())
	o.changed.connect(func(c: Color) -> void:
		color_changed.emit(key, c)
		if key == "glass":
			_glass_update(GlassTint.get_transparency(_car_id), c)
		else:
			_look_set(key, c))


## يسجّل تعديل شكل كمسودة ويطبّقه فوراً على السيارة المعروضة
func _look_set(key: String, v: Variant) -> void:
	var cid := _car_id
	CarLook.set_value(cid, key, v)
	look_changed.emit(cid)


func _flow(g: VBoxContainer) -> HFlowContainer:
	var fl := HFlowContainer.new()
	fl.add_theme_constant_override("h_separation", int(6 * _k))
	fl.add_theme_constant_override("v_separation", int(6 * _k))
	fl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_child(fl)
	return fl


func _swatches(g: VBoxContainer, cols: Array[Color], sel: int, with_wheel := false) -> void:
	var fl := _flow(g)
	var group: Array = []
	if with_wheel:
		var w := Swatch.new(Color.WHITE, true)
		w.custom_minimum_size = Vector2(44, 44) * _k
		fl.add_child(w)
		group.append(w)
	for i in range(cols.size()):
		var s := Swatch.new(cols[i])
		s.custom_minimum_size = Vector2(44, 44) * _k
		s.selected = (i == sel)
		fl.add_child(s)
		group.append(s)
	for s in group:
		s.tapped.connect(func() -> void:
			for o in group:
				o.selected = (o == s)
				o.queue_redraw())


func _chips(g: VBoxContainer, names: Array, sel: int, key := "") -> void:
	var fl := _flow(g)
	var group: Array = []
	for i in range(names.size()):
		var c := Chip.new(names[i], _font, maxi(8, int(22 * _k)), _k)
		c.custom_minimum_size = Vector2(104 if names.size() <= 3 else 150, 56) * _k
		c.selected = (i == sel)
		fl.add_child(c)
		group.append(c)
	for c in group:
		c.tapped.connect(func() -> void:
			for o in group:
				o.selected = (o == c)
				o.queue_redraw()
			if key != "":
				_look_set(key, group.find(c)))


func _toggle(g: VBoxContainer, on: bool, key := "") -> void:
	var tg := Toggle.new(on)
	tg.custom_minimum_size = Vector2(110, 56) * _k
	g.add_child(tg)
	if key != "":
		tg.tapped.connect(func() -> void: _look_set(key, tg.on))   # Toggle يقلب قيمته أولاً (أول اتصال في _init) ثم يصل هذا


func _slider(g: VBoxContainer, v: float) -> void:
	var b := Bar.new(v)
	b.custom_minimum_size = Vector2(320, 56) * _k
	g.add_child(b)


## سلايدر شفافية زجاج الهيكل: يتحفظ لكل سيارة ويتطبّق على السيارة فوراً
func _glass_slider(g: VBoxContainer) -> void:
	var b := Bar.new(GlassTint.get_transparency(_car_id))
	b.custom_minimum_size = Vector2(320, 56) * _k
	b.value_changed.connect(func(v: float) -> void:
		_glass_update(v, GlassTint.get_tint(_car_id)))
	g.add_child(b)


func _glass_update(transparency: float, tint: Color) -> void:
	var cid := _car_id
	GlassTint.save(cid, transparency, tint)
	glass_changed.emit(cid, transparency, tint)


func _stepper(g: VBoxContainer, v: int) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(8 * _k))
	g.add_child(row)
	var minus := Chip.new("−", _font, maxi(8, int(26 * _k)), _k)
	var plus := Chip.new("+", _font, maxi(8, int(26 * _k)), _k)
	for c in [minus, plus]:
		c.custom_minimum_size = Vector2(76, 56) * _k
	var val := _lbl("%d\"" % v, 30, YELLOW, HORIZONTAL_ALIGNMENT_CENTER)
	val.custom_minimum_size = Vector2(96, 56) * _k
	row.add_child(minus)
	row.add_child(val)
	row.add_child(plus)


func _plate(g: VBoxContainer) -> void:
	# لوحة بنفس شكل لوحة السيارة بأربع خانات؛ كل خانة تكتب فيها وتنطبق على السيارة نفس اللحظة
	var pv := PlateView.new(PlateText.get_parts(_car_id))
	pv.custom_minimum_size = Vector2(360, 183) * _k
	pv.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	pv.text_edited.connect(func(t: String) -> void:
		var cid := _car_id
		PlateText.set_text(cid, t)
		plate_changed.emit(cid, PlateText.clean(t)))
	g.add_child(pv)
