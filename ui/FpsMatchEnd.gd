extends CanvasLayer
class_name FpsMatchEnd
## شاشة نهاية مباراة الـFPS: الفريق الفائز والنتيجة، ومكافأة الفائزين، وعدّاد الرجوع لاختيار الفريق.
## تنشئها LanNet لما phase = "over" وتحذفها لما ترجع المباراة لاختيار الفريق. المكافأة تُدفع من LanNet (مرة وحدة لكل لاعب).

const UI = preload("res://ui/UIKit.gd")
const FpsTeams = preload("res://world/maps/FpsTeams.gd")
const WalletScript = preload("res://ui/Wallet.gd")

var winner: String = ""
var red: int = 0
var blue: int = 0
var prize: int = 0          # 0 = ما أخذت مكافأة (فريق خاسر أو مشاهد)
var seconds: float = 10.0   # الوقت المتبقي للرجوع لاختيار الفريق
var _count: Label


func _ready() -> void:
	layer = 225
	process_mode = Node.PROCESS_MODE_ALWAYS
	var size: Vector2 = get_viewport().get_visible_rect().size
	var u: float = clampf(minf(size.y / 720.0, size.x / 1100.0), 0.5, 2.0)
	var col: Color = FpsTeams.team_color(winner)
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.015, 0.03, 0.0)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", int(14.0 * u))
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.modulate.a = 0.0
	add_child(box)
	var head := UI.label("نهاية المباراة", int(22.0 * u), Color(1, 1, 1, 0.6), true)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(head)
	var title := UI.label("فاز %s" % FpsTeams.team_name(winner), int(54.0 * u), col.lightened(0.25), true)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	title.add_theme_constant_override("shadow_offset_x", 3)
	title.add_theme_constant_override("shadow_offset_y", 3)
	box.add_child(title)
	var score := UI.label("%d  -  %d" % [red, blue], int(40.0 * u), Color.WHITE, true)
	score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(score)
	if prize > 0:
		var row: HBoxContainer = WalletScript.price_row("+%s" % WalletScript.fmt(prize), int(34.0 * u))
		box.add_child(row)
	_count = UI.label("", int(18.0 * u), Color(1, 1, 1, 0.65), true)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_count)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(dim, "color:a", 0.82, 0.7)
	tw.tween_property(box, "modulate:a", 1.0, 0.7).set_delay(0.3)
	_refresh()


func _process(delta: float) -> void:
	seconds = maxf(0.0, seconds - delta)
	_refresh()


func _refresh() -> void:
	if _count != null:
		_count.text = "العودة لاختيار الفريق بعد %d ثانية" % ceili(seconds)
