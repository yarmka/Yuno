class_name FpsPanel
extends Control
## لوحة قراءات الأداء: مربعات ملونة لكل قراءة مع أيقونة مرسومة بالكود (بدون ملفات صور).
## البيانات من FrameGovernor.stats_data(). الأخضر جيد، الأصفر متوسط، الأحمر بطيء.

const TW := 118.0
const TH := 56.0
const GAP := 6.0
const COLS := 5
const BANNER_H := 30.0
const TOP_H := 30.0
const C_GOOD := Color(0.36, 0.92, 0.52)
const C_MID := Color(1.0, 0.80, 0.26)
const C_BAD := Color(1.0, 0.38, 0.34)
const C_INFO := Color(0.55, 0.78, 1.0)

var _d: Dictionary = {}
var _font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = get_theme_default_font()
	custom_minimum_size = Vector2(COLS * (TW + GAP) - GAP, BANNER_H + GAP + 2.0 * (TH + GAP) + TOP_H)
	size = custom_minimum_size


func set_data(d: Dictionary) -> void:
	if d.is_empty() or d == _d:
		return
	_d = d
	queue_redraw()


static func _sev(v: float, good: float, bad: float) -> Color:   # lower is better
	if v <= good:
		return C_GOOD
	return C_MID if v <= bad else C_BAD


static func _sev_fps(f: float) -> Color:                      # higher is better
	if f >= 50.0:
		return C_GOOD
	return C_MID if f >= 28.0 else C_BAD


func _draw() -> void:
	if _d.is_empty():
		return
	var ms_real: float = float(_d["ms_real"])
	var fps_real: float = float(_d["fps_real"])
	# banner: who limits the frame
	var br := Rect2(0, 0, size.x, BANNER_H)
	var bc: Color = _sev_fps(fps_real)
	_box(br, bc)
	_icon(0, Rect2(br.position + Vector2(6, 4), Vector2(22, 22)), bc)
	var note: String = "   (VSync يقرّب العرض)" if bool(_d["snapped"]) else ""
	_text("الاختناق: %s%s" % [String(_d["who"]), note], br.position + Vector2(34, 21), 15, Color(1, 1, 1))
	var tail := "UI draws: %d   ذروة: %d/%d ms" % [int(_d.get("ui_draws", 0)), int(_d.get("scripts_peak", 0.0)), int(_d.get("physics_peak", 0.0))]
	var tw: float = _font.get_string_size(tail, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	_text(tail, Vector2(br.end.x - tw - 8, 20), 13, Color(1, 1, 1, 0.85))
	# tiles
	var t: Array = [
		[1, "%d" % int(_d["fps_show"]), "FPS معروض", _sev_fps(float(_d["fps_show"]))],
		[2, "%d" % int(fps_real), "FPS حقيقي", _sev_fps(fps_real)],
		[3, "%.1f" % float(_d["work"]), "CPU ms", _sev(float(_d["work"]), 14.0, 28.0)],
		[4, "%.1f" % float(_d["gpu"]), "GPU ms", _sev(float(_d["gpu"]), 14.0, 28.0)],
		[5, "%.1f" % float(_d["cpu_r"]), "تجهيز الرسم ms", _sev(float(_d["cpu_r"]), 6.0, 12.0)],
		[6, "%.1f" % float(_d["scripts"]), "سكربتات (متوسط)", _sev(float(_d["scripts"]), 6.0, 14.0)],
		[7, "%.1f" % float(_d["physics"]), "فيزياء (متوسط)", _sev(float(_d["physics"]), 4.0, 10.0)],
		[8, "%d" % int(_d["draws"]), "Draw calls", _sev(float(_d["draws"]), 200.0, 400.0)],
		[9, "%dk" % int(_d["tris"]), "مثلثات", _sev(float(_d["tris"]), 150.0, 350.0)],
		[10, "%d" % int(_d["mem"]), "ذاكرة MB", _sev(float(_d["mem"]), 500.0, 900.0)],
	]
	for i in t.size():
		var col: int = i % COLS
		var row: int = i / COLS
		var r := Rect2(col * (TW + GAP), BANNER_H + GAP + row * (TH + GAP), TW, TH)
		var c: Color = t[i][3]
		_box(r, c)
		_icon(int(t[i][0]), Rect2(r.position + Vector2(7, 8), Vector2(24, 24)), c)
		_text(String(t[i][1]), r.position + Vector2(38, 30), 22, c)
		_text(String(t[i][2]), r.position + Vector2(8, 49), 12, Color(1, 1, 1, 0.8))
	# top 3 consumers strip (estimate, see FrameGovernor)
	var top: PackedStringArray = _d.get("top3", PackedStringArray())
	if not top.is_empty():
		var tr := Rect2(0, BANNER_H + GAP + 2.0 * (TH + GAP), size.x, TOP_H)
		_box(tr, C_INFO)
		_text("أثقل 3:", tr.position + Vector2(8, 20), 14, C_INFO)
		var slot: float = (tr.size.x - 70.0) / 3.0
		for k in mini(3, top.size()):
			_text(String(top[k]) + " ms", tr.position + Vector2(70.0 + slot * k, 20), 13, Color(1, 1, 1, 0.95))


func _box(r: Rect2, c: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.09, 0.72)
	sb.border_color = Color(c.r, c.g, c.b, 0.9)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(9)
	draw_style_box(sb, r)


func _text(s: String, p: Vector2, fs: int, c: Color) -> void:
	draw_string_outline(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.8))
	draw_string(_font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)


## أيقونات بسيطة ترسم داخل مربع r (0 تحذير، 1 عداد، 2 صاعقة، 3 معالج، 4 كرت شاشة، 5 تجهيز، 6 سكربت، 7 فيزياء، 8 طبقات، 9 مثلث، 10 ذاكرة)
func _icon(id: int, r: Rect2, c: Color) -> void:
	var p: Vector2 = r.position
	var s: float = r.size.x
	var m: Vector2 = p + r.size * 0.5
	match id:
		0:
			draw_colored_polygon(PackedVector2Array([p + Vector2(s * 0.5, 1), p + Vector2(s - 1, s - 2), p + Vector2(1, s - 2)]), c)
			draw_rect(Rect2(m.x - 1.5, p.y + s * 0.38, 3, s * 0.30), Color(0, 0, 0, 0.8))
			draw_rect(Rect2(m.x - 1.5, p.y + s * 0.74, 3, 3), Color(0, 0, 0, 0.8))
		1:
			draw_arc(m + Vector2(0, 2), s * 0.46, PI * 0.85, PI * 2.15, 24, c, 3.0, true)
			draw_line(m + Vector2(0, 2), m + Vector2(s * 0.30, -s * 0.22), c, 3.0, true)
			draw_circle(m + Vector2(0, 2), 2.5, c)
		2:
			draw_colored_polygon(PackedVector2Array([p + Vector2(s * 0.58, 0), p + Vector2(s * 0.12, s * 0.58), p + Vector2(s * 0.46, s * 0.58), p + Vector2(s * 0.34, s), p + Vector2(s * 0.90, s * 0.38), p + Vector2(s * 0.56, s * 0.38)]), c)
		3:
			draw_rect(Rect2(p + Vector2(s * 0.2, s * 0.2), Vector2(s * 0.6, s * 0.6)), c, false, 2.5)
			draw_rect(Rect2(p + Vector2(s * 0.38, s * 0.38), Vector2(s * 0.24, s * 0.24)), c)
			for k in 3:
				var o: float = s * (0.3 + 0.2 * k)
				draw_line(Vector2(p.x + o, p.y), Vector2(p.x + o, p.y + s * 0.2), c, 2.0)
				draw_line(Vector2(p.x + o, p.y + s * 0.8), Vector2(p.x + o, p.y + s), c, 2.0)
				draw_line(Vector2(p.x, p.y + o), Vector2(p.x + s * 0.2, p.y + o), c, 2.0)
				draw_line(Vector2(p.x + s * 0.8, p.y + o), Vector2(p.x + s, p.y + o), c, 2.0)
		4:
			draw_rect(Rect2(p + Vector2(0, s * 0.2), Vector2(s, s * 0.55)), c, false, 2.5)
			draw_circle(m + Vector2(0, -s * 0.02), s * 0.17, c)
			draw_line(p + Vector2(s * 0.15, s * 0.9), p + Vector2(s * 0.85, s * 0.9), c, 2.5)
		5:
			draw_rect(Rect2(p + Vector2(0, s * 0.15), Vector2(s * 0.7, s * 0.7)), c, false, 2.5)
			draw_line(p + Vector2(s * 0.7, m.y - p.y), p + Vector2(s, m.y - p.y), c, 2.5)
			draw_colored_polygon(PackedVector2Array([p + Vector2(s * 0.82, s * 0.30), p + Vector2(s, s * 0.5), p + Vector2(s * 0.82, s * 0.70)]), c)
		6:
			draw_line(p + Vector2(s * 0.35, s * 0.2), p + Vector2(s * 0.05, s * 0.5), c, 3.0, true)
			draw_line(p + Vector2(s * 0.05, s * 0.5), p + Vector2(s * 0.35, s * 0.8), c, 3.0, true)
			draw_line(p + Vector2(s * 0.65, s * 0.2), p + Vector2(s * 0.95, s * 0.5), c, 3.0, true)
			draw_line(p + Vector2(s * 0.95, s * 0.5), p + Vector2(s * 0.65, s * 0.8), c, 3.0, true)
			draw_line(p + Vector2(s * 0.58, s * 0.1), p + Vector2(s * 0.42, s * 0.9), c, 2.0, true)
		7:
			draw_circle(p + Vector2(s * 0.5, s * 0.28), s * 0.2, c)
			draw_line(p + Vector2(s * 0.5, s * 0.55), p + Vector2(s * 0.5, s * 0.9), c, 2.5)
			draw_line(p + Vector2(s * 0.25, s * 0.75), p + Vector2(s * 0.5, s * 0.95), c, 2.5)
			draw_line(p + Vector2(s * 0.75, s * 0.75), p + Vector2(s * 0.5, s * 0.95), c, 2.5)
		8:
			for k in 3:
				var y: float = s * (0.12 + 0.27 * k)
				draw_colored_polygon(PackedVector2Array([p + Vector2(s * 0.5, y), p + Vector2(s, y + s * 0.2), p + Vector2(s * 0.5, y + s * 0.4), p + Vector2(0, y + s * 0.2)]), Color(c.r, c.g, c.b, 0.35 + 0.25 * k))
		9:
			draw_polyline(PackedVector2Array([p + Vector2(s * 0.5, 1), p + Vector2(s - 1, s - 2), p + Vector2(1, s - 2), p + Vector2(s * 0.5, 1)]), c, 2.5, true)
			draw_line(p + Vector2(s * 0.5, 1), p + Vector2(s * 0.5, s - 2), c, 1.5)
		10:
			draw_rect(Rect2(p + Vector2(0, s * 0.25), Vector2(s, s * 0.5)), c, false, 2.5)
			for k in 4:
				draw_rect(Rect2(p.x + s * (0.1 + 0.22 * k), p.y + s * 0.75, s * 0.1, s * 0.18), c)
			draw_rect(Rect2(p + Vector2(s * 0.2, s * 0.4), Vector2(s * 0.6, s * 0.2)), Color(c.r, c.g, c.b, 0.5))
