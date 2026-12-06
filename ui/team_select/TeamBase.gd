extends CanvasLayer
## الثوابت والمتغيرات والإشارات المشتركة

const UI = preload("res://ui/UIKit.gd")
const UiFx = preload("res://ui/UiFx.gd")
const UiSfx = preload("res://ui/UiSfx.gd")
const FpsTeams = preload("res://world/maps/FpsTeams.gd")

const GS = preload("res://ui/GameSettings.gd")

signal team_chosen(team: String)

## false = زر الروبوت يطلع رسالة "قريباً". true = زر الروبوت يفتح اختيار المستوى (سهل / متوسط / صعب).
const BOTS_ENABLED: bool = true
## في الروم فقط: بعد هذي المدة يتوزع اللاعب تلقائياً على الفريق الأقل (0 = بدون توزيع تلقائي)
const AUTO_ASSIGN_SECONDS: float = 30.0
const BAR_FRAC: float = 0.055
## الروم: مدة المؤقت لما الكل يضغط مستعد (لو أحد ألغى استعداده أو دخل لاعب جديد يوقف، ويبدأ من 30 من جديد لما الكل يجهز)
const START_SECONDS: float = 30.0

const TEXT := Color(0.96, 0.97, 0.99)
const MUTED := Color(0.62, 0.66, 0.74)

var _u: float = 1.0
var _size := Vector2.ZERO
var _root: Control
var _backdrop: Backdrop
var _content: Control
var _bar_top: ColorRect
var _bar_bot: ColorRect
var _title: Label
var _sub: Label
var _line: ColorRect
var _vs: VsBadge
var _toast: Label
var _auto_btn: Button
var _bot_btn: Button
var _bot_badge: Label
var _cards: Dictionary = {}   # team -> TeamCard
var _rows: Dictionary = {}    # team -> Array[SlotRow]
var _hits: Array[Button] = []
var _vs_tween: Tween
var _toast_tween: Tween
var _picker: Control = null   # لوحة اختيار مستوى الروبوت (null = مغلقة)

var _map_name: String = ""
var _player_name: String = ""
var _in_room: bool = false
var _opened: bool = false
var _intro_started: bool = false
var _input_ready: bool = false
var _busy: bool = false
var _pending: bool = false   # بانتظار ردّ الهوست على طلب الفريق
var _waiting: bool = false   # الروم: اخترت فريقك وبانتظار استعداد الجميع (شاشة الانتظار)
var _ready_on: bool = false  # أنا ضاغط مستعد
var _cd_left: float = START_SECONDS
var _cd_sec: int = -1        # -1 = المؤقت واقف
var _auto_left: float = 0.0
var _auto_sec: int = -1
var _t: float = 0.0


var _exit_panel: Control = null
var _exit_btn: Button = null


## المؤقت: يمشي بس لما الكل مستعد (كل اللي بالروم)؛ غير كذا يوقف ويحتفظ بالوقت المتبقي. عند الصفر يبدأ الجيم.
const FILL_VALUES: Array[int] = [0, 2, 3, 4]
const FILL_TEXTS: Array[String] = ["الروبوتات: بدون (لاعبين فقط)", "نكمّل الفرق بالروبوتات: 2 ضد 2", "نكمّل الفرق بالروبوتات: 3 ضد 3", "نكمّل الفرق بالروبوتات: 4 ضد 4"]
var _fill_btn: Button
var _lvl_btn: Button


# ───────────────────────────── عناصر مرسومة بالكود ─────────────────────────────

## الخلفية: نصفان مائلان (أحمر / أزرق) + خط قطع متوهج + خطوط مائلة متحركة + جزيئات + إطار معتم.
## خلفية انسيابية: كتل ضبابية حمراء وزرقاء تتحرك وتتمازج ببطء (شيدر واحد على كامل الشاشة، خفيف على الجوال).
## نفس الخصائص القديمة (reveal / shift / flash / seam) عشان ما ينكسر الأنميشن — seam ما عاد ينرسم.
class Backdrop extends Control:
	const CODE := """
shader_type canvas_item;
uniform vec3 col_a = vec3(0.93, 0.22, 0.24);
uniform vec3 col_b = vec3(0.20, 0.52, 0.98);
uniform float tm = 0.0;
uniform float shift = 0.0;
uniform float reveal = 1.0;
uniform float flash = 0.0;
uniform vec2 res = vec2(1280.0, 720.0);

float blob(vec2 p, vec2 c, float r) {
	vec2 d = (p - c) / r;
	return exp(-dot(d, d));
}

void fragment() {
	float ar = res.x / res.y;
	vec2 p = vec2(UV.x * ar, UV.y);
	// التواء ناعم يعطي حركة سائلة
	p += 0.07 * vec2(sin(p.y * 2.6 + tm * 0.42), cos(p.x * 2.2 - tm * 0.37));
	float sh = shift * 0.12 * ar;
	vec3 base = vec3(0.016, 0.018, 0.034);
	vec3 c = base;
	// الأحمر: يسار
	for (int i = 0; i < 3; i++) {
		float f = float(i);
		vec2 ctr = vec2(ar * (0.16 + 0.13 * sin(tm * (0.21 + 0.05 * f) + f * 2.1)) + sh,
			0.5 + 0.38 * cos(tm * (0.17 + 0.04 * f) + f * 1.9));
		c += col_a * (0.62 - 0.08 * f) * blob(p, ctr, 0.34 + 0.05 * f);
	}
	// الأزرق: يمين
	for (int i = 0; i < 3; i++) {
		float f = float(i);
		vec2 ctr = vec2(ar * (0.84 + 0.13 * cos(tm * (0.19 + 0.05 * f) + f * 1.6)) + sh,
			0.5 + 0.38 * sin(tm * (0.16 + 0.04 * f) + f * 2.4));
		c += col_b * (0.62 - 0.08 * f) * blob(p, ctr, 0.34 + 0.05 * f);
	}
	// كتلة بنفسجية تعبر المنتصف وتمزج اللونين
	vec2 mid = vec2(ar * (0.5 + 0.18 * sin(tm * 0.15)) + sh * 0.5, 0.5 + 0.3 * cos(tm * 0.2));
	c += mix(col_a, col_b, 0.5 + 0.5 * sin(tm * 0.3)) * 0.22 * blob(p, mid, 0.42);
	c *= reveal;
	c = vec3(1.0) - exp(-c * 1.35);
	// إطار معتم ناعم
	vec2 q = UV - 0.5;
	c *= 1.0 - 0.55 * smoothstep(0.30, 0.95, dot(q, q) * 2.2);
	// فقاعات ضوء ناعمة تطفو للأعلى وتلمع
	for (int i = 0; i < 14; i++) {
		float f = float(i);
		float h1 = fract(sin(f * 12.9898) * 43758.5453);
		float h2 = fract(sin(f * 78.233) * 12345.6789);
		float h3 = fract(sin(f * 39.346) * 24634.6345);
		vec2 bp = vec2(h1 * ar + 0.03 * sin(tm * 0.5 + f), fract(h2 - tm * (0.014 + 0.02 * h3)));
		float rr = 0.012 + 0.03 * h3;
		float dd = length(vec2(UV.x * ar, UV.y) - bp);
		float a = smoothstep(rr, rr * 0.3, dd) * (0.5 + 0.5 * sin(tm * 0.9 + f * 3.0)) * 0.11 * reveal;
		c += mix(col_a, col_b, smoothstep(ar * 0.35, ar * 0.65, bp.x)) * a;
	}
	c += flash * 0.22;
	// تشتيت خفيف يمنع التدرج من التقطّع
	c += (fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
	COLOR = vec4(c, 1.0);
}
"""
	var col_a := Color(0.93, 0.22, 0.24)
	var col_b := Color(0.20, 0.52, 0.98)
	var t: float = 0.0
	var reveal: float = 1.0
	var seam: float = 1.0
	var shift: float = 0.0
	var flash: float = 0.0
	var _sm: float = 0.0
	var _rect: ColorRect
	var _mat: ShaderMaterial

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		process_mode = Node.PROCESS_MODE_ALWAYS
		var sh := Shader.new()
		sh.code = CODE
		_mat = ShaderMaterial.new()
		_mat.shader = sh
		_rect = ColorRect.new()
		_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_rect.material = _mat
		add_child(_rect)

	func _process(delta: float) -> void:
		t += delta * 1.6   # سرعة حركة الألوان
		_sm = lerpf(_sm, shift, clampf(delta * 3.0, 0.0, 1.0))   # حركة ناعمة بدل القفز
		if _mat == null:
			return
		_mat.set_shader_parameter("col_a", Vector3(col_a.r, col_a.g, col_a.b))
		_mat.set_shader_parameter("col_b", Vector3(col_b.r, col_b.g, col_b.b))
		_mat.set_shader_parameter("tm", t)
		_mat.set_shader_parameter("shift", _sm)
		_mat.set_shader_parameter("reveal", clampf(reveal, 0.0, 1.0))
		_mat.set_shader_parameter("flash", flash)
		_mat.set_shader_parameter("res", size)


## شارة VS: حلقتان دوّارتان بلوني الفريقين.
class VsBadge extends Control:
	var col_a := Color(0.93, 0.22, 0.24)
	var col_b := Color(0.20, 0.52, 0.98)
	var t: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		process_mode = Node.PROCESS_MODE_ALWAYS

	func _process(delta: float) -> void:
		t += delta
		queue_redraw()

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var r: float = minf(size.x, size.y) * 0.5
		for k in 3:   # موجات تنتشر من الشارة
			var ph: float = fposmod(t * 0.45 + float(k) / 3.0, 1.0)
			var rc: Color = col_a if k % 2 == 0 else col_b
			draw_arc(c, r * (0.95 + 0.95 * ph), 0.0, TAU, 56, Color(rc.r, rc.g, rc.b, 0.30 * (1.0 - ph)), 2.0, true)
		draw_circle(c, r * 0.98, Color(1, 1, 1, 0.04))
		draw_circle(c, r * 0.84, Color(0.025, 0.03, 0.05, 0.94))
		var a0: float = t * 1.2
		draw_arc(c, r * 0.93, a0, a0 + PI * 0.92, 36, Color(col_a.r, col_a.g, col_a.b, 0.25), 9.0, true)
		draw_arc(c, r * 0.93, a0, a0 + PI * 0.92, 36, col_a, 4.0, true)
		draw_arc(c, r * 0.93, a0 + PI, a0 + PI * 1.92, 36, Color(col_b.r, col_b.g, col_b.b, 0.25), 9.0, true)
		draw_arc(c, r * 0.93, a0 + PI, a0 + PI * 1.92, 36, col_b, 4.0, true)
		var a1: float = -t * 0.8
		draw_arc(c, r * 0.76, a1, a1 + TAU * 0.28, 24, Color(1, 1, 1, 0.35), 2.0, true)
		draw_arc(c, r * 0.76, a1 + PI, a1 + PI + TAU * 0.28, 24, Color(1, 1, 1, 0.35), 2.0, true)


## بطاقة الفريق: زجاج مدوّر ناعم + ظل ملوّن + شارة مدوّرة + نقاط العدد + زر انضمام بشكل حبة.
class TeamCard extends Control:
	var team: String = ""
	var col := Color.WHITE
	var u: float = 1.0
	var font: Font
	var hover: float = 0.0
	var pick: float = 0.0
	var dim: float = 0.0
	var count: int = 0
	var locked: bool = false
	var cta_label: Label
	var _t: float = 0.0
	var _pop: float = 0.0
	var _last_count: int = 0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		process_mode = Node.PROCESS_MODE_ALWAYS
		_t = randf() * 3.0

	func _process(delta: float) -> void:
		_t += delta
		if count != _last_count:
			if count > _last_count:
				_pop = 1.0
			_last_count = count
		_pop = maxf(0.0, _pop - delta * 2.2)
		queue_redraw()

	## نقطة على محيط المستطيل المدوّر (d من 0 إلى 1، مع عقارب الساعة)
	func _perim_pt(d: float, w: float, h: float, r: float) -> Vector2:
		var sx: float = w - 2.0 * r
		var sy: float = h - 2.0 * r
		var arc: float = PI * 0.5 * r
		var s: float = fposmod(d, 1.0) * (2.0 * sx + 2.0 * sy + 4.0 * arc)
		var a: float = 0.0
		if s < sx:
			return Vector2(r + s, 0.0)
		s -= sx
		if s < arc:
			a = -PI * 0.5 + s / r
			return Vector2(w - r, r) + Vector2(cos(a), sin(a)) * r
		s -= arc
		if s < sy:
			return Vector2(w, r + s)
		s -= sy
		if s < arc:
			a = s / r
			return Vector2(w - r, h - r) + Vector2(cos(a), sin(a)) * r
		s -= arc
		if s < sx:
			return Vector2(w - r - s, h)
		s -= sx
		if s < arc:
			a = PI * 0.5 + s / r
			return Vector2(r, h - r) + Vector2(cos(a), sin(a)) * r
		s -= arc
		if s < sy:
			return Vector2(0.0, h - r - s)
		s -= sy
		a = PI + s / r
		return Vector2(r, r) + Vector2(cos(a), sin(a)) * r

	## شريط ضوء ناعم يعبر (لمعة): يتلاشى عند الأطراف
	func _band(x: float, bw: float, y0: float, y1: float, alpha: float, xmin: float, xmax: float) -> void:
		var xs: Array = [x, x + bw * 0.5, x + bw]
		var al: Array = [0.0, alpha, 0.0]
		for i in 3:
			if xs[i] < xmin:
				xs[i] = xmin
				al[i] = 0.0
			elif xs[i] > xmax:
				xs[i] = xmax
				al[i] = 0.0
		for k in 2:
			if xs[k + 1] - xs[k] < 0.5:
				continue
			draw_polygon(PackedVector2Array([Vector2(xs[k], y0), Vector2(xs[k + 1], y0), Vector2(xs[k + 1], y1), Vector2(xs[k], y1)]),
				PackedColorArray([Color(1, 1, 1, al[k]), Color(1, 1, 1, al[k + 1]), Color(1, 1, 1, al[k + 1]), Color(1, 1, 1, al[k])]))

	func _box(c: Color, r: float, border: Color = Color(0, 0, 0, 0), bw: float = 0.0, sh: Color = Color(0, 0, 0, 0), ss: float = 0.0) -> StyleBoxFlat:
		var b := StyleBoxFlat.new()
		b.bg_color = c
		b.set_corner_radius_all(int(r))
		b.anti_aliasing = true
		if bw > 0.0:
			b.border_color = border
			b.set_border_width_all(maxi(1, int(bw)))
		if ss > 0.0:
			b.shadow_color = sh
			b.shadow_size = int(ss)
			b.shadow_offset = Vector2(0, 6.0 * u)
		return b

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var rad: float = 30.0 * u
		var base: Color = col
		if locked:
			base = col.lerp(Color(0.5, 0.5, 0.55), 0.7)
		var dm: float = 1.0 - dim
		var act: float = maxf(hover, pick)
		var rect := Rect2(0, 0, w, h)
		# لوحة زجاجية + ظل ملوّن ناعم
		var shadow := Color(base.r, base.g, base.b, (0.16 + 0.30 * act + 0.04 * sin(_t * 1.6)) * dm)
		draw_style_box(_box(Color(0.06, 0.07, 0.11, 0.58 * dm + 0.08), rad, Color(1, 1, 1, (0.10 + 0.16 * act) * dm), 1.5 * u, shadow, 30.0 * u), rect)
		# صبغة لون الفريق فوق الزجاج
		draw_style_box(_box(Color(base.r, base.g, base.b, (0.10 + 0.08 * act) * dm), rad), rect)
		# توهج ناعم خلف الشارة
		for k in 5:
			draw_circle(Vector2(50.0 * u, 47.0 * u), (70.0 - 11.0 * float(k)) * u, Color(base.r, base.g, base.b, 0.035 * dm))
		# لمعة انعكاس تعبر الزجاج كل بضع ثوان
		var sweep: float = fposmod(_t * 0.22, 1.0)
		var sx0: float = lerpf(-160.0 * u, w + 40.0 * u, sweep)
		_band(sx0, 150.0 * u, rad * 0.7, h - rad * 0.7, (0.05 + 0.05 * act) * dm, rad * 0.5, w - rad * 0.5)
		# نقطة ضوء تدور على حافة البطاقة بذيل متلاشي
		var head: float = fposmod(_t * (0.12 + 0.10 * act) + (0.0 if team == FpsTeams.RED else 0.5), 1.0)
		var tc: Color = base.lightened(0.55)
		for k in 22:
			var fk: float = float(k)
			var d0: float = head - fk * 0.0055
			var d1: float = head - (fk + 1.0) * 0.0055
			draw_line(_perim_pt(d0, w, h, rad), _perim_pt(d1, w, h, rad), Color(tc.r, tc.g, tc.b, (1.0 - fk / 22.0) * (0.35 + 0.5 * act) * dm), maxf(1.0, (3.4 - fk * 0.11) * u), true)
		# الشارة: مربع مدوّر + سهمين
		var ex: float = 20.0 * u
		var ey: float = 18.0 * u
		var es: float = 58.0 * u
		draw_style_box(_box(Color(base.r, base.g, base.b, 0.95 * dm), 18.0 * u), Rect2(ex, ey, es, es))
		for i in 2:
			var y0: float = ey + es * (0.34 + 0.2 * float(i))
			draw_polyline(PackedVector2Array([
				Vector2(ex + es * 0.28, y0 + es * 0.12), Vector2(ex + es * 0.5, y0 - es * 0.03),
				Vector2(ex + es * 0.72, y0 + es * 0.12)]), Color(1, 1, 1, 0.95 * dm), 3.6 * u, true)
		# مؤشر العدد: 4 نقاط
		var d: float = 15.0 * u
		var pg: float = 8.0 * u
		var total: float = 4.0 * d + 3.0 * pg
		var px0: float = w - 24.0 * u - total
		var py: float = 30.0 * u
		for i in 4:
			var cc := Vector2(px0 + float(i) * (d + pg) + d * 0.5, py + d * 0.5)
			if i < count:
				var pr: float = d * 0.5 * (1.0 + 0.7 * _pop) if i == count - 1 else d * 0.5
				if i == count - 1 and _pop > 0.0:
					draw_circle(cc, pr * (1.0 + 0.9 * _pop), Color(base.r, base.g, base.b, 0.30 * _pop * dm))
				draw_circle(cc, pr, Color(base.r, base.g, base.b, dm))
			else:
				draw_circle(cc, d * 0.5, Color(1, 1, 1, 0.08))
				draw_arc(cc, d * 0.5 - 0.75 * u, 0.0, TAU, 24, Color(1, 1, 1, 0.28 * dm), 1.5 * u, true)
		if font != null:
			draw_string(font, Vector2(px0, py + d + 24.0 * u), "%d / 4" % count, HORIZONTAL_ALIGNMENT_LEFT, -1, int(16.0 * u), Color(1, 1, 1, 0.55 * dm))
		# زر الانضمام: حبة مدوّرة
		var cr := Rect2(16.0 * u, h - 64.0 * u, w - 32.0 * u, 48.0 * u)
		var cc2: Color = base.lerp(Color.WHITE, 0.14 * hover + 0.10 * pick)
		if locked:
			cc2 = Color(0.22, 0.23, 0.27)
		cc2.a = dm
		draw_style_box(_box(cc2, 24.0 * u, Color(0, 0, 0, 0), 0.0, Color(base.r, base.g, base.b, 0.30 * dm), 12.0 * u), cr)
		if not locked:
			var cs: float = fposmod(_t * 0.5 + 0.35, 1.0)
			_band(lerpf(cr.position.x - 80.0 * u, cr.end.x, cs), 90.0 * u, cr.position.y + 4.0 * u, cr.end.y - 4.0 * u, 0.22 * dm, cr.position.x + 18.0 * u, cr.end.x - 18.0 * u)
		if cta_label != null:
			cta_label.modulate.a = dm


## خانة لاعب: حبة مدوّرة ناعمة + نقطة بلون الفريق + رقم + اسم. الفارغة تنبض وتلمع، والمشغولة تظهر بقفزة.
class SlotRow extends Control:
	var idx: int = 0
	var col := Color.WHITE
	var u: float = 1.0
	var font: Font
	var name_label: Label
	var filled: bool = false
	var is_me: bool = false
	var is_rdy: bool = false
	var glow: float = 0.0
	var animate: bool = false
	var _t: float = 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		process_mode = Node.PROCESS_MODE_ALWAYS
		_t = float(idx) * 0.7

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func set_player(player_name: String, me: bool, rdy: bool = false) -> void:
		var was: bool = filled
		filled = true
		is_me = me
		is_rdy = rdy
		name_label.text = player_name + ("   •   أنت" if me else "") + ("   ✓ مستعد" if rdy else "")
		name_label.add_theme_color_override("font_color", Color.WHITE)
		if animate and not was:
			flash_in()
			pivot_offset = size * 0.5
			scale = Vector2(1.06, 1.06)
			var tp := create_tween()
			tp.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			tp.tween_property(self, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		queue_redraw()

	func clear() -> void:
		filled = false
		is_me = false
		is_rdy = false
		name_label.text = "— بانتظار لاعب —"
		name_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.30))
		queue_redraw()

	func flash_in() -> void:
		glow = 1.0
		var t := create_tween()
		t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		t.tween_method(_set_glow, 1.0, 0.25, 1.1)

	func _set_glow(v: float) -> void:
		glow = v
		queue_redraw()

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var b := StyleBoxFlat.new()
		b.set_corner_radius_all(int(h * 0.5))
		b.anti_aliasing = true
		b.bg_color = Color(1, 1, 1, 0.05)
		if filled:
			b.bg_color = Color(col.r, col.g, col.b, 0.18 + 0.32 * glow)
		if is_me:
			b.border_color = Color(col.r, col.g, col.b, 0.60 + 0.30 * sin(_t * 2.4))
			b.set_border_width_all(maxi(1, int(2.0 * u)))
		draw_style_box(b, Rect2(0, 0, w, h))
		var dc := Vector2(h * 0.5, h * 0.5)
		if filled:
			draw_circle(dc, 4.5 * u, Color(col.r, col.g, col.b, 1.0))
			if is_rdy:
				draw_circle(dc, 8.0 * u, Color(0.3, 1.0, 0.5, 0.30))
				draw_circle(dc, 4.5 * u, Color(0.3, 1.0, 0.5, 1.0))
			if is_me:
				draw_circle(dc, (6.5 + 2.0 * sin(_t * 2.4)) * u, Color(col.r, col.g, col.b, 0.22))
		else:
			# خانة فارغة: نقطة تنبض + لمعة بطيئة
			var pu: float = 0.5 + 0.5 * sin(_t * 2.0)
			draw_circle(dc, (4.0 + 1.5 * pu) * u, Color(col.r, col.g, col.b, 0.22 + 0.25 * pu))
			var sx: float = fposmod(_t * 0.35, 1.0) * (w + 120.0 * u) - 120.0 * u
			var xs: Array = [sx, sx + 60.0 * u, sx + 120.0 * u]
			var al: Array = [0.0, 0.07, 0.0]
			for i in 3:
				if xs[i] < h * 0.5:
					xs[i] = h * 0.5
					al[i] = 0.0
				elif xs[i] > w - h * 0.5:
					xs[i] = w - h * 0.5
					al[i] = 0.0
			for k in 2:
				if xs[k + 1] - xs[k] < 0.5:
					continue
				draw_polygon(PackedVector2Array([Vector2(xs[k], 3.0 * u), Vector2(xs[k + 1], 3.0 * u), Vector2(xs[k + 1], h - 3.0 * u), Vector2(xs[k], h - 3.0 * u)]),
					PackedColorArray([Color(1, 1, 1, al[k]), Color(1, 1, 1, al[k + 1]), Color(1, 1, 1, al[k + 1]), Color(1, 1, 1, al[k])]))
		if font != null:
			draw_string(font, Vector2(h * 0.5 + 14.0 * u, h * 0.5 + 7.0 * u), str(idx + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, int(20.0 * u), Color(1, 1, 1, 0.45 if filled else 0.22))


## انفجار جزيئات بلون الفريق عند التأكيد.
class Burst extends Control:
	var _p: Array = []
	var _age: float = 0.0
	var _col := Color.WHITE
	var _origin := Vector2.ZERO

	func setup(c: Color, origin: Vector2, u: float) -> void:
		_col = c
		_origin = origin
		for i in 56:
			var a: float = randf() * TAU
			var sp: float = randf_range(120.0, 520.0) * u
			_p.append([Vector2(cos(a), sin(a)) * sp, randf_range(2.0, 6.0) * u, randf_range(0.7, 1.4)])

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		process_mode = Node.PROCESS_MODE_ALWAYS
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _process(delta: float) -> void:
		_age += delta
		if _age > 1.5:
			queue_free()
			return
		queue_redraw()

	func _draw() -> void:
		for q in _p:
			var life: float = q[2]
			var k: float = _age / life
			if k >= 1.0:
				continue
			var vel: Vector2 = q[0]
			var pos: Vector2 = _origin + vel * _age * (1.0 - 0.35 * k) + Vector2(0.0, 160.0 * _age * _age)
			var a: float = 1.0 - k
			draw_circle(pos, float(q[1]) * (1.0 + 1.5 * a), Color(_col.r, _col.g, _col.b, 0.22 * a))
			draw_circle(pos, float(q[1]) * 0.6, Color(1, 1, 1, 0.85 * a))
