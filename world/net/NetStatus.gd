extends CanvasLayer
## مؤشر الاتصال صغير أعلى الشاشة: بنق حقيقي (من ENet) + تنبيه للاعبين اللي انقطع اتصالهم.
## يديره LanNet (NetProcess) مرة كل ثانية؛ يختفي خارج الروم.

var _label: Label


func _init() -> void:
	layer = 60
	name = "NetStatus"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 16)
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_label.add_theme_constant_override("outline_size", 5)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_label.position.y = 6.0
	_label.modulate.a = 0.85
	_label.visible = false
	add_child(_label)


## ping < 0 = غير معروف. warns = أسماء لاعبين ما وصلت منهم حزم.
func show_info(ping: int, warns: Array) -> void:
	if _label == null:
		return
	var lines: Array[String] = []
	if ping >= 0:
		lines.append("● %d ms" % ping)
	for w in warns:
		lines.append("! %s: ضعف اتصال" % String(w))
	_label.visible = not lines.is_empty()
	_label.text = "\n".join(lines)
	var col := Color(0.4, 1.0, 0.5)
	if not warns.is_empty() or ping >= 160:
		col = Color(1.0, 0.45, 0.4)
	elif ping >= 80:
		col = Color(1.0, 0.85, 0.35)
	_label.add_theme_color_override("font_color", col)


func hide_info() -> void:
	if _label != null:
		_label.visible = false
