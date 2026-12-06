extends CanvasLayer
## The bag counter at the top of the screen (section 8). Added by MineBuilder.gd (child "BagHud").
##
## * A small pill at the top centre:  "الحقيبة 12/30"  + the three ore counts (gold / iron / coal) in their colours.
## * Shown while the player is inside a cave; outside it only appears for a few seconds after the bag changes.
## * Turns red when the bag is full. The ore stops by itself: MineVeins.swing() does not damage a vein while MineBag.is_full().
## * MineBagHud.notify_full() shows the message "الحقيبة ممتلئة" under the pill (MineGear.gd calls it when a swing is refused,
##   or when the last piece did not fit completely).
## NOT TESTED IN THE ENGINE. Sizes are scaled by the screen height (reference 1080).

const MineState = preload("res://world/maps/MineState.gd")
const MineBag = preload("res://world/maps/MineBag.gd")
const MineSites = preload("res://world/maps/MineSites.gd")
const UIKit = preload("res://ui/UIKit.gd")

const SHOW_AFTER_CHANGE: float = 4.0   # seconds the pill stays visible outside a cave after the bag changed
const MSG_TIME: float = 1.6            # seconds the "bag full" message stays
const NORMAL_COL := Color(1.0, 0.82, 0.30)
const FULL_COL := Color(1.0, 0.36, 0.30)
const KIND_ORDER: Array = ["gold", "iron", "coal"]

static var _inst: Node = null

var _root: Control
var _pill: PanelContainer
var _total: Label
var _kind_labels: Dictionary = {}
var _msg: Label
var _show_t: float = 0.0
var _msg_t: float = 0.0
var _alpha: float = 0.0


## Shows "the bag is full" under the counter (does nothing if the HUD does not exist).
static func notify_full() -> void:
	if _inst != null and is_instance_valid(_inst):
		_inst.call("_show_full")


func _ready() -> void:
	_inst = self
	layer = 12   # above the touch HUD (10) and the build menu (11), below chat (20) and the phone (22)
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_pill = PanelContainer.new()
	_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pill.add_theme_stylebox_override("panel", UIKit.box(Color(0.08, 0.07, 0.05, 0.72), 22, Color(NORMAL_COL.r, NORMAL_COL.g, NORMAL_COL.b, 0.7), 2, 18, 8))
	_root.add_child(_pill)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 14)
	_pill.add_child(row)

	_total = Label.new()
	_total.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_total.add_theme_font_override("font", UIKit.font(true))
	_total.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	row.add_child(_total)
	for k in KIND_ORDER:
		var l := Label.new()
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.add_theme_font_override("font", UIKit.font())
		l.add_theme_color_override("font_color", MineSites.KINDS[k]["color"])
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
		row.add_child(l)
		_kind_labels[k] = l

	_msg = Label.new()
	_msg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_msg.text = "الحقيبة ممتلئة"
	_msg.add_theme_font_override("font", UIKit.font(true))
	_msg.add_theme_color_override("font_color", FULL_COL)
	_msg.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_msg.visible = false
	_root.add_child(_msg)

	MineBag.listeners.append(_on_bag_changed)
	get_viewport().size_changed.connect(_layout)
	_refresh()
	_layout()
	_root.modulate.a = 0.0


func _exit_tree() -> void:
	MineBag.listeners.erase(_on_bag_changed)
	if _inst == self:
		_inst = null


func _process(delta: float) -> void:
	_show_t = maxf(0.0, _show_t - delta)
	_msg_t = maxf(0.0, _msg_t - delta)
	var want: float = 1.0 if (MineState.is_inside() or _show_t > 0.0) else 0.0
	_alpha = move_toward(_alpha, want, delta * 5.0)
	_root.modulate.a = _alpha
	_msg.visible = _msg_t > 0.0 and _alpha > 0.05
	if _msg.visible:
		_msg.modulate.a = clampf(_msg_t / 0.4, 0.0, 1.0)   # fades out over the last 0.4 s


func _on_bag_changed(_kind: String, _delta: int) -> void:
	_show_t = SHOW_AFTER_CHANGE
	_refresh()


func _show_full() -> void:
	_msg_t = MSG_TIME
	_show_t = maxf(_show_t, MSG_TIME + 1.0)
	_refresh()


func _refresh() -> void:
	var full: bool = MineBag.is_full()
	var col: Color = FULL_COL if full else NORMAL_COL
	_total.text = "الحقيبة %d/%d" % [MineBag.total(), MineBag.CAPACITY]
	_total.add_theme_color_override("font_color", col)
	_pill.add_theme_stylebox_override("panel", UIKit.box(Color(0.08, 0.07, 0.05, 0.72), 22, Color(col.r, col.g, col.b, 0.7), 2, 18, 8))
	for k in KIND_ORDER:
		var l: Label = _kind_labels[k]
		l.text = "%s %d" % [MineSites.kind_name(k), MineBag.count(k)]
		l.visible = MineBag.count(k) > 0 or MineState.is_inside()
	_layout()


## Size / place everything from the screen height (reference 1080), centred at the top inside the safe area.
func _layout() -> void:
	if _root == null or not is_inside_tree():
		return
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var s: float = clampf(vp.y / 1080.0, 0.5, 1.6)
	var fs: int = int(30.0 * s)
	_total.add_theme_font_size_override("font_size", fs)
	_total.add_theme_constant_override("outline_size", int(5.0 * s))
	for k in KIND_ORDER:
		var l: Label = _kind_labels[k]
		l.add_theme_font_size_override("font_size", int(24.0 * s))
		l.add_theme_constant_override("outline_size", int(4.0 * s))
	_msg.add_theme_font_size_override("font_size", int(32.0 * s))
	_msg.add_theme_constant_override("outline_size", int(6.0 * s))
	var top: float = 14.0 * s
	var safe: Rect2i = DisplayServer.get_display_safe_area()
	if safe.size.y > 0:
		top += float(safe.position.y) * vp.y / float(maxi(1, DisplayServer.window_get_size().y))
	_pill.reset_size()
	_pill.position = Vector2((vp.x - _pill.size.x) * 0.5, top)
	_msg.reset_size()
	_msg.position = Vector2((vp.x - _msg.size.x) * 0.5, top + _pill.size.y + 10.0 * s)
