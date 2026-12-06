extends RefCounted
## مؤثرات حركة جاهزة للواجهات (تشتغل حتى واللعبة متوقفة):
##   const UiFx = preload("res://ui/UiFx.gd")
##   UiFx.pop_in(c)  UiFx.slide_in(c, Vector2(-60, 0))  UiFx.stagger(box)  UiFx.attach_buttons(root)  UiFx.overlay_in(o)  UiFx.fade_out_free(o)


static func _tw(n: Node) -> Tween:
	var t := n.create_tween()
	t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	return t


## ظهور بتكبير ناعم + شفافية.
static func pop_in(c: Control, delay := 0.0, dur := 0.38) -> void:
	if not is_instance_valid(c) or not c.is_inside_tree():
		return
	c.modulate.a = 0.0
	c.scale = Vector2(0.86, 0.86)
	await c.get_tree().process_frame
	if not is_instance_valid(c):
		return
	c.pivot_offset = c.size * 0.5
	var t := _tw(c)
	t.set_parallel(true)
	t.tween_property(c, "modulate:a", 1.0, dur * 0.7).set_delay(delay)
	t.tween_property(c, "scale", Vector2.ONE, dur).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## انزلاق من جهة معينة مع ظهور تدريجي (للعناصر المثبتة بالـ anchors).
static func slide_in(c: Control, from: Vector2, delay := 0.0, dur := 0.45) -> void:
	if not is_instance_valid(c) or not c.is_inside_tree():
		return
	c.modulate.a = 0.0
	await c.get_tree().process_frame
	if not is_instance_valid(c):
		return
	var target := c.position
	c.position = target + from
	var t := _tw(c)
	t.set_parallel(true)
	t.tween_property(c, "modulate:a", 1.0, dur * 0.6).set_delay(delay)
	t.tween_property(c, "position", target, dur).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## عناصر الحاوية تظهر واحداً بعد الثاني.
static func stagger(box: Control, step := 0.05, only_panels := false) -> void:
	var i := 0
	for c in box.get_children():
		if c is Control and (not only_panels or c is Panel):
			pop_in(c, minf(i * step, 0.6))
			i += 1


## تكبير عند المرور، تصغير عند الضغط، ورجوع ناعم (مرة واحدة لكل زر).
static func button(b: BaseButton, hover := 1.05) -> void:
	if b.has_meta("fx"):
		return
	b.set_meta("fx", true)
	b.pivot_offset = b.size * 0.5
	b.resized.connect(func(): b.pivot_offset = b.size * 0.5)
	var go := func(to: float, dur: float):
		if b.has_meta("fx_tw"):
			var old = b.get_meta("fx_tw")
			if old is Tween and old.is_valid():
				old.kill()
		var t := _tw(b)
		t.tween_property(b, "scale", Vector2.ONE * to, dur).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		b.set_meta("fx_tw", t)
	b.mouse_entered.connect(func(): go.call(hover, 0.14))
	b.mouse_exited.connect(func(): go.call(1.0, 0.18))
	b.button_down.connect(func(): go.call(0.93, 0.08))
	b.button_up.connect(func(): go.call(hover if b.is_hovered() else 1.0, 0.16))


static func attach_buttons(root: Node) -> void:
	if root == null or not is_instance_valid(root):
		return
	for b in root.find_children("*", "BaseButton", true, false):
		button(b as BaseButton)


## نافذة منبثقة: الخلفية تتعتّم والباقي يطلع واحداً بعد الثاني.
static func overlay_in(o: Control) -> void:
	if not is_instance_valid(o):
		return
	var i := 0
	for c in o.get_children():
		if not (c is Control):
			continue
		if i == 0:
			c.modulate.a = 0.0
			_tw(c).tween_property(c, "modulate:a", 1.0, 0.2)
		else:
			pop_in(c, 0.03 * i, 0.34)
		i += 1
	attach_buttons(o)


static func fade_out_free(o: Control) -> void:
	if not is_instance_valid(o):
		return
	var t := _tw(o)
	t.tween_property(o, "modulate:a", 0.0, 0.16)
	t.tween_callback(o.queue_free)
