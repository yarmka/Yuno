extends CanvasLayer
## عداد نتيجة ماب الـFPS في أعلى الشاشة: [الأحمر] الجولة N [الأزرق] (أول فريق يوصل 5 يفوز).
## يقرأ حالته من LanNet.fps (الهوست هو المرجع) ويتحدث مع الإشارة fps_changed. يُنشأ من MainMenu بعد اختيار الفريق (الروم فقط).

const UI = preload("res://ui/UIKit.gd")
const FpsTeams = preload("res://world/maps/FpsTeams.gd")

var _u: float = 1.0
var _root: Control
var _red: Label
var _blue: Label
var _mid: Label
var _sub: Label
var _last_red: int = 0
var _last_blue: int = 0


func _ready() -> void:
	layer = 12   # فوق أزرار اللمس (10)، تحت الشات (20)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	var lan: Node = get_tree().get_first_node_in_group("lan_net")
	if lan != null:
		lan.connect("fps_changed", _refresh)
	_refresh()


func _build() -> void:
	var size: Vector2 = get_viewport().get_visible_rect().size
	_u = clampf(minf(size.y / 720.0, size.x / 1100.0), 0.5, 2.0)
	var u: float = _u
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	var sw: float = 84.0 * u
	var mw: float = 190.0 * u
	var h: float = 54.0 * u
	var gap: float = 6.0 * u
	var x0: float = (size.x - (sw * 2.0 + mw + gap * 2.0)) * 0.5
	var y0: float = 10.0 * u
	_red = _score_box(x0, y0, sw, h, FpsTeams.COLOR_RED)
	_mid = UI.label("", int(17.0 * u), Color(0.96, 0.97, 0.99), true)
	_mid.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mid.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_mid.add_theme_stylebox_override("normal", UI.box(Color(0.03, 0.035, 0.06, 0.72), int(14.0 * u), Color(1, 1, 1, 0.14), 1, 6, 2))
	_mid.position = Vector2(x0 + sw + gap, y0)
	_mid.size = Vector2(mw, h)
	_root.add_child(_mid)
	_blue = _score_box(x0 + sw + gap + mw + gap, y0, sw, h, FpsTeams.COLOR_BLUE)
	_sub = UI.label("الأول إلى %d يفوز" % 5, int(12.0 * u), Color(1, 1, 1, 0.55), true)
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.position = Vector2(x0, y0 + h + 2.0 * u)
	_sub.size = Vector2(sw * 2.0 + mw + gap * 2.0, 18.0 * u)
	_root.add_child(_sub)


func _score_box(x: float, y: float, w: float, h: float, col: Color) -> Label:
	var l := UI.label("0", int(34.0 * _u), Color.WHITE, true)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_stylebox_override("normal", UI.box(Color(col.r, col.g, col.b, 0.80), int(14.0 * _u), col.lightened(0.35), int(2.0 * _u), 6, 2))
	l.position = Vector2(x, y)
	l.size = Vector2(w, h)
	l.pivot_offset = l.size * 0.5
	_root.add_child(l)
	return l


func _refresh() -> void:
	var lan: Node = get_tree().get_first_node_in_group("lan_net")
	if lan == null or not is_instance_valid(_root):
		return
	var d: Dictionary = lan.get("fps")
	_root.visible = bool(d.get("on", false))
	var r: int = int(d.get("red", 0))
	var b: int = int(d.get("blue", 0))
	_red.text = str(r)
	_blue.text = str(b)
	if r > _last_red:
		_pop(_red)
	if b > _last_blue:
		_pop(_blue)
	_last_red = r
	_last_blue = b
	var w: String = String(d.get("winner", ""))
	match String(d.get("phase", "")):
		"playing":
			_mid.text = "الجولة %d" % int(d.get("round", 1))
		"ended":
			_mid.text = ("فاز %s بالجولة" % FpsTeams.team_name(w)) if w != "" else "تعادل"
		"over":
			_mid.text = "فاز %s بالمباراة" % FpsTeams.team_name(w)
		_:
			_mid.text = "بانتظار لاعبين من الفريقين"


func _pop(c: Control) -> void:
	var t := create_tween()
	t.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	t.tween_property(c, "scale", Vector2.ONE * 1.35, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(c, "scale", Vector2.ONE, 0.25)
