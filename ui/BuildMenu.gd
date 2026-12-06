extends CanvasLayer
## Build menu (hammer button). Section 1: the hammer button lives in the top row (TouchControls, after chat) and this
## right-side panel slides in under the map when it is pressed. Press the hammer again or the X to close.
## The panel is NOT modal: you can still walk and look around while it is open, taps on the panel itself never reach
## the HUD / weapon buttons behind it (group "build_panel" + owns_touch).
## Section 2 puts the category icons (roof, walls, door wall, floor, fence, barriers ...) into content_rect().

signal opened
signal closed
## A piece type was picked in a sub-menu (section 3 starts the placement preview from this).
signal piece_selected(category: String, material: String)

const PANEL_W := 300.0        # reference px (1600 x 720 layout, same scale as the HUD)
const PANEL_TOP := 205.0      # just under the minimap + health strip
const MARGIN := 12.0
const HEADER_H := 78.0
const PANEL_COL := Color(0.06, 0.05, 0.05, 0.84)
const EDGE_COL := Color(1, 1, 1, 0.10)
const BTN_COL := Color(0.42, 0.40, 0.40, 0.62)
const Placer = preload("res://ui/BuildPlacer.gd")
const Pieces = preload("res://ui/BuildPieces.gd")
const Manager = preload("res://ui/BuildManager.gd")
const Wallet = preload("res://ui/Wallet.gd")
const UIKit = preload("res://ui/UIKit.gd")
const RED := Color(1.0, 0.35, 0.30)
const ICON_COL := Color(0.86, 0.84, 0.83, 0.94)
const SEL_COL := Color(1.0, 0.82, 0.25, 0.95)

## Main grid (icons only). Tap one -> its sub-menu (MATS) replaces the grid.
## Tool tiles after the categories (tap = aim at a built piece and press the tick).
const TOOLS := ["demolish", "upgrade"]
const CATS := ["roof", "wall", "door_wall", "floor", "fence", "barrier", "stairs", "ramp", "window", "tower"]
const MATS := {
	"roof": ["wood", "iron", "steel", "glass"],
	"wall": ["wood", "iron", "steel", "stone", "brick", "glass"],
	"door_wall": ["wood", "iron", "steel"],
	"floor": ["wood", "iron", "steel", "stone"],
	"fence": ["wood", "iron", "steel"],
	"barrier": ["sandbag", "concrete", "wire", "tank_big", "tank_small", "hedgehog", "oil_drum"],
	"stairs": ["wood", "iron", "steel", "stone"],
	"ramp": ["wood", "iron", "steel", "stone"],
	"window": ["wood", "iron", "steel"],
	"tower": ["wood", "iron", "steel"],
}
## Icon tint of every material in the sub-menus.
const MAT_COL := {
	"wood": Color(0.78, 0.55, 0.30), "iron": Color(0.62, 0.66, 0.71), "steel": Color(0.86, 0.91, 0.97),
	"stone": Color(0.66, 0.64, 0.59), "brick": Color(0.82, 0.38, 0.29), "glass": Color(0.55, 0.88, 0.98),
	"sandbag": Color(0.85, 0.76, 0.50), "concrete": Color(0.72, 0.72, 0.70), "wire": Color(0.58, 0.58, 0.62),
	"tank_big": Color(0.80, 0.55, 0.42), "tank_small": Color(0.80, 0.55, 0.42), "hedgehog": Color(0.70, 0.60, 0.50), "oil_drum": Color(0.55, 0.68, 0.55),
}

var _open: bool = false
var _t: float = 0.0
var _touch: Node
var _canvas: Control
var _close_frame: int = -10
var _cat: String = ""            # "" = main grid, otherwise the open sub-menu
var selected_cat: String = ""    # last picked piece (section 3 reads these)
var selected_mat: String = ""
var _placer: Placer
var _placing: bool = false
var _manager: Manager
var _tool: String = ""   # "" / "demolish" / "upgrade"
var _flash: float = 0.0   # the price blinks red when the wallet cannot pay
## Action buttons while a preview is on screen: reference px (1600 x 720), x from the right edge, y from the top.
const ACT_RAD := 44.0
## Angle bar while placing (same reference px as ACT_POS): centre and length of the track.
const SLIDER_C := Vector2(1145, 630)
const SLIDER_LEN := 310.0
var _sl_drag: bool = false
var _sl_idx: int = -1
const ACT_POS := {"snap": Vector2(1195, 250), "rotate": Vector2(1195, 350), "confirm": Vector2(1195, 450), "cancel": Vector2(1095, 250)}


## Hammer pictogram in a 100 x 100 box (k = px per unit). Also used by TouchControls for the top-row button.
static func draw_hammer(c: CanvasItem, p: Vector2, k: float, col: Color) -> void:
	c.draw_polyline(PackedVector2Array([p + Vector2(14, -14) * k, p + Vector2(-30, 30) * k]), col, 9.0 * k, true)
	c.draw_circle(p + Vector2(-30, 30) * k, 4.5 * k, col, true, -1.0, true)
	var head := PackedVector2Array([
		p + Vector2(39.4, -5.4) * k, p + Vector2(26.6, 7.4) * k,
		p + Vector2(-7.4, -26.6) * k, p + Vector2(5.4, -39.4) * k])
	c.draw_colored_polygon(head, col)


static func _rect_line(c: CanvasItem, p: Vector2, k: float, r: Rect2, col: Color, w: float) -> void:
	var a := r.position
	var b := r.end
	c.draw_polyline(PackedVector2Array([p + a * k, p + Vector2(b.x, a.y) * k, p + b * k, p + Vector2(a.x, b.y) * k, p + a * k]), col, w * k, true)


static func _ln(c: CanvasItem, p: Vector2, k: float, pts: Array, col: Color, w: float, closed: bool = false) -> void:
	var v := PackedVector2Array()
	for q in pts:
		v.append(p + (q as Vector2) * k)
	if closed:
		v.append(v[0])
	c.draw_polyline(v, col, w * k, true)


## Pictogram of a build piece in a 100 x 100 box (icons only, no text). mat only matters for the barrier types.
static func draw_piece(c: CanvasItem, cat: String, mat: String, p: Vector2, k: float, col: Color) -> void:
	match cat:
		"roof":
			_ln(c, p, k, [Vector2(-40, 12), Vector2(0, -28), Vector2(40, 12)], col, 9.0)
			_ln(c, p, k, [Vector2(-46, 18), Vector2(46, 18)], col, 7.0)
		"wall":
			_rect_line(c, p, k, Rect2(-38, -26, 76, 52), col, 6.0)
			_ln(c, p, k, [Vector2(-38, -9), Vector2(38, -9)], col, 5.0)
			_ln(c, p, k, [Vector2(-38, 9), Vector2(38, 9)], col, 5.0)
			_ln(c, p, k, [Vector2(0, -26), Vector2(0, -9)], col, 5.0)
			_ln(c, p, k, [Vector2(-19, -9), Vector2(-19, 9)], col, 5.0)
			_ln(c, p, k, [Vector2(19, -9), Vector2(19, 9)], col, 5.0)
			_ln(c, p, k, [Vector2(0, 9), Vector2(0, 26)], col, 5.0)
		"door_wall":
			_rect_line(c, p, k, Rect2(-38, -30, 76, 60), col, 6.0)
			_rect_line(c, p, k, Rect2(-14, -6, 28, 36), col, 6.0)
			c.draw_circle(p + Vector2(6, 14) * k, 3.5 * k, col, true, -1.0, true)
		"floor":
			_ln(c, p, k, [Vector2(-40, 4), Vector2(0, -16), Vector2(40, 4), Vector2(0, 24)], col, 6.0, true)
			_ln(c, p, k, [Vector2(-40, 4), Vector2(-40, 15), Vector2(0, 35), Vector2(40, 15), Vector2(40, 4)], col, 6.0)
			_ln(c, p, k, [Vector2(0, 24), Vector2(0, 35)], col, 6.0)
		"fence":
			for x in [-30.0, 0.0, 30.0]:
				_ln(c, p, k, [Vector2(x, -22), Vector2(x, 32)], col, 8.0)
				c.draw_colored_polygon(PackedVector2Array([p + Vector2(x - 6, -22) * k, p + Vector2(x, -34) * k, p + Vector2(x + 6, -22) * k]), col)
			_ln(c, p, k, [Vector2(-36, -6), Vector2(36, -6)], col, 6.0)
			_ln(c, p, k, [Vector2(-36, 16), Vector2(36, 16)], col, 6.0)
		"barrier":
			if mat == "concrete":
				_ln(c, p, k, [Vector2(-38, 30), Vector2(-28, -22), Vector2(28, -22), Vector2(38, 30)], col, 7.0, true)
				_ln(c, p, k, [Vector2(-33, 4), Vector2(33, 4)], col, 5.0)
			elif mat == "wire":
				_ln(c, p, k, [Vector2(-34, -28), Vector2(-34, 32)], col, 7.0)
				_ln(c, p, k, [Vector2(34, -28), Vector2(34, 32)], col, 7.0)
				_ln(c, p, k, [Vector2(-34, -14), Vector2(-17, 12), Vector2(0, -14), Vector2(17, 12), Vector2(34, -14)], col, 4.5)
				_ln(c, p, k, [Vector2(-34, 6), Vector2(-17, -18), Vector2(0, 6), Vector2(17, -18), Vector2(34, 6)], col, 4.5)
			elif mat == "tank_big":   # long slanted block with a stripe
				_ln(c, p, k, [Vector2(-42, 28), Vector2(-30, -18), Vector2(30, -18), Vector2(42, 28)], col, 7.0, true)
				_ln(c, p, k, [Vector2(-34, 6), Vector2(34, 6)], col, 5.0)
				_ln(c, p, k, [Vector2(0, -18), Vector2(0, 28)], col, 5.0)
			elif mat == "tank_small":   # compact block
				_rect_line(c, p, k, Rect2(-26, -22, 52, 50), col, 7.0)
				_ln(c, p, k, [Vector2(-26, -22), Vector2(26, 28)], col, 5.0)
				_ln(c, p, k, [Vector2(26, -22), Vector2(-26, 28)], col, 5.0)
			elif mat == "hedgehog":   # three crossed bars
				_ln(c, p, k, [Vector2(-36, -30), Vector2(36, 30)], col, 8.0)
				_ln(c, p, k, [Vector2(36, -30), Vector2(-36, 30)], col, 8.0)
				_ln(c, p, k, [Vector2(0, -38), Vector2(0, 36)], col, 8.0)
			elif mat == "oil_drum":   # barrel with two rings
				_rect_line(c, p, k, Rect2(-22, -32, 44, 64), col, 7.0)
				_ln(c, p, k, [Vector2(-22, -14), Vector2(22, -14)], col, 5.0)
				_ln(c, p, k, [Vector2(-22, 14), Vector2(22, 14)], col, 5.0)
			else:
				for x in [-44.0, -14.0, 16.0]:
					_rect_line(c, p, k, Rect2(x, 8, 28, 18), col, 5.0)
				for x in [-29.0, 1.0]:
					_rect_line(c, p, k, Rect2(x, -12, 28, 18), col, 5.0)
		"stairs":
			_ln(c, p, k, [Vector2(-40, 32), Vector2(-40, 14), Vector2(-14, 14), Vector2(-14, -4), Vector2(12, -4), Vector2(12, -22), Vector2(38, -22), Vector2(38, 32)], col, 7.0, true)
		"ramp":
			_ln(c, p, k, [Vector2(-40, 30), Vector2(40, 30), Vector2(40, -22)], col, 8.0, true)
		"window":
			_rect_line(c, p, k, Rect2(-38, -30, 76, 60), col, 6.0)
			_rect_line(c, p, k, Rect2(-18, -16, 36, 32), col, 5.0)
			_ln(c, p, k, [Vector2(0, -16), Vector2(0, 16)], col, 5.0)
			_ln(c, p, k, [Vector2(-18, 0), Vector2(18, 0)], col, 5.0)
		"demolish":   # broken wall: frame with a big cross
			_rect_line(c, p, k, Rect2(-36, -28, 72, 56), col, 6.0)
			_ln(c, p, k, [Vector2(-22, -16), Vector2(22, 16)], col, 9.0)
			_ln(c, p, k, [Vector2(22, -16), Vector2(-22, 16)], col, 9.0)
		"upgrade":   # arrow up on a base
			_ln(c, p, k, [Vector2(-24, -2), Vector2(0, -28), Vector2(24, -2)], col, 9.0)
			_ln(c, p, k, [Vector2(0, -24), Vector2(0, 22)], col, 9.0)
			_ln(c, p, k, [Vector2(-26, 36), Vector2(26, 36)], col, 7.0)
		"tower":
			_ln(c, p, k, [Vector2(-24, 34), Vector2(-14, 2)], col, 7.0)
			_ln(c, p, k, [Vector2(24, 34), Vector2(14, 2)], col, 7.0)
			_ln(c, p, k, [Vector2(-19, 22), Vector2(17, 8)], col, 5.0)
			_ln(c, p, k, [Vector2(-32, 2), Vector2(32, 2)], col, 8.0)
			_rect_line(c, p, k, Rect2(-22, -24, 44, 26), col, 6.0)
			_ln(c, p, k, [Vector2(-30, -26), Vector2(0, -38), Vector2(30, -26)], col, 7.0)


func _ready() -> void:
	layer = 11
	add_to_group("build_panel")
	_canvas = Control.new()
	_canvas.name = "BuildCanvas"
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	_canvas.draw.connect(_draw_panel)
	_canvas.visible = false
	_touch = get_parent()
	_placer = Placer.new()
	_placer.name = "BuildPlacer"
	_placer.validity_changed.connect(func(_ok: bool) -> void: _canvas.queue_redraw())
	_placer.no_money.connect(func(_p: int) -> void:
		_flash = 1.0
		_canvas.queue_redraw())
	_manager = Manager.new()
	_manager.name = "BuildManager"
	_manager.target_changed.connect(func() -> void: _canvas.queue_redraw())
	_manager.no_money.connect(func(_p: int) -> void:
		_flash = 1.0
		_canvas.queue_redraw())
	Wallet.listeners.append(_on_money)
	call_deferred("_attach_placer")
	if _touch != null and _touch.has_signal("button_pressed"):
		_touch.button_pressed.connect(_on_hud_button)
	get_viewport().size_changed.connect(_canvas.queue_redraw)


func _on_money(_delta: int, _tag: String) -> void:
	if _canvas != null:
		_canvas.queue_redraw()


func _exit_tree() -> void:
	Wallet.listeners.erase(_on_money)
	if get_viewport().size_changed.is_connected(_canvas.queue_redraw):
		get_viewport().size_changed.disconnect(_canvas.queue_redraw)


func _attach_placer() -> void:
	var host: Node = get_tree().current_scene
	(host if host != null else self).add_child(_placer)
	(host if host != null else self).add_child(_manager)


func is_placing() -> bool:
	return _placing


func _start_tool(kind: String) -> void:
	_stop_placing()
	_tool = kind
	_manager.start(kind)
	_canvas.visible = true
	_canvas.queue_redraw()


func _stop_tool() -> void:
	if _tool == "":
		return
	_tool = ""
	_manager.stop()
	_canvas.visible = _t > 0.001 or _placing
	_canvas.queue_redraw()


## Buttons shown right now: all four while placing, tick + cancel with a tool.
func _act_ids() -> Array:
	if _placing:
		return ACT_POS.keys()
	if _tool != "":
		return ["confirm", "cancel"]
	return []


func _start_placing() -> void:
	_stop_tool()
	_placing = true
	_placer.start(selected_cat, selected_mat)
	_canvas.visible = true
	_canvas.queue_redraw()


func _stop_placing() -> void:
	if not _placing:
		return
	_placing = false
	_placer.stop()
	_canvas.visible = _t > 0.001 or _tool != ""
	_canvas.queue_redraw()


func _act_center(id: String) -> Vector2:
	var s := _scale()
	var safe := _safe_rect()
	var p: Vector2 = ACT_POS[id]
	return Vector2(safe.end.x - (1600.0 - p.x) * s, safe.position.y + p.y * s)


func _slider_center() -> Vector2:
	var s := _scale()
	var safe := _safe_rect()
	return Vector2(safe.end.x - (1600.0 - SLIDER_C.x) * s, safe.position.y + SLIDER_C.y * s)


## Touch area of the angle bar (a bit taller than it looks so a finger hits it).
func _slider_rect() -> Rect2:
	var s := _scale()
	var c := _slider_center()
	return Rect2(c.x - (SLIDER_LEN * 0.5 + 22.0) * s, c.y - 40.0 * s, (SLIDER_LEN + 44.0) * s, 80.0 * s)


func _slider_set(x: float) -> void:
	var s := _scale()
	var c := _slider_center()
	var t := clampf((x - (c.x - SLIDER_LEN * 0.5 * s)) / (SLIDER_LEN * s), 0.0, 1.0)
	var deg := snappedf(t * 360.0, 1.0)
	for q in [0.0, 90.0, 180.0, 270.0, 360.0]:   # a little magnet on the straight angles
		if absf(deg - float(q)) <= 3.0:
			deg = float(q)
	_placer.set_yaw_deg(deg)
	_canvas.queue_redraw()


## Returns true when the event belonged to the angle bar.
func _slider_input(event: InputEvent) -> bool:
	if not _placing or _tool != "":
		_sl_drag = false
		return false
	var touch_ok := DisplayServer.is_touchscreen_available()
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and _slider_rect().has_point(st.position):
			_sl_drag = true
			_sl_idx = st.index
			_slider_set(st.position.x)
			return true
		if not st.pressed and _sl_drag and st.index == _sl_idx:
			_sl_drag = false
			return true
	elif event is InputEventScreenDrag and _sl_drag and (event as InputEventScreenDrag).index == _sl_idx:
		_slider_set((event as InputEventScreenDrag).position.x)
		return true
	elif not touch_ok and event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := event as InputEventMouseButton
		if mb.pressed and _slider_rect().has_point(mb.position):
			_sl_drag = true
			_slider_set(mb.position.x)
			return true
		if not mb.pressed and _sl_drag:
			_sl_drag = false
			return true
	elif not touch_ok and event is InputEventMouseMotion and _sl_drag:
		_slider_set((event as InputEventMouseMotion).position.x)
		return true
	return false


func _draw_slider(c: Control, s: float) -> void:
	var ctr := _slider_center()
	var half := SLIDER_LEN * 0.5 * s
	var a := Vector2(ctr.x - half, ctr.y)
	var b := Vector2(ctr.x + half, ctr.y)
	# backing plate
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color(0.0, 0.0, 0.0, 0.38)
	plate.set_corner_radius_all(int(24.0 * s))
	plate.anti_aliasing = true
	c.draw_style_box(plate, Rect2(a.x - 26.0 * s, ctr.y - 34.0 * s, SLIDER_LEN * s + 52.0 * s, 68.0 * s))
	c.draw_line(a, b, Color(1, 1, 1, 0.30), 6.0 * s, true)
	for q in 5:   # ticks at 0 / 90 / 180 / 270 / 360
		var tx := a.x + SLIDER_LEN * s * float(q) / 4.0
		c.draw_line(Vector2(tx, ctr.y - 11.0 * s), Vector2(tx, ctr.y + 11.0 * s), Color(1, 1, 1, 0.45), 2.0 * s, true)
	var t := _placer.yaw_deg / 360.0
	var k := Vector2(a.x + (b.x - a.x) * t, ctr.y)
	c.draw_line(a, k, SEL_COL, 6.0 * s, true)
	c.draw_circle(k, 15.0 * s, SEL_COL if _sl_drag else ICON_COL, true, -1.0, true)
	c.draw_arc(k, 14.0 * s, 0.0, TAU, 24, Color(0, 0, 0, 0.35), 2.0 * s, true)
	var font: Font = UIKit.font(true)
	var txt := "%d°" % int(round(_placer.yaw_deg))
	var px := int(18.0 * s)
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var tp := Vector2(ctr.x - tw * 0.5, ctr.y - 40.0 * s)
	c.draw_string_outline(font, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 4, Color(0, 0, 0, 0.6))
	c.draw_string(font, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color.WHITE)


func _act_hit(pos: Vector2) -> String:
	for id in _act_ids():
		if pos.distance_to(_act_center(id)) <= ACT_RAD * _scale() * 1.1:
			return id
	return ""


func is_open() -> bool:
	return _open


func toggle() -> void:
	if _open:
		close()
	else:
		open()


func open() -> void:
	if _open:
		return
	_open = true
	opened.emit()


func close() -> void:
	if not _open:
		return
	_open = false
	_cat = ""
	closed.emit()


func _on_hud_button(id: String) -> void:
	if id == "build":
		toggle()


func _process(delta: float) -> void:
	if _open and _touch != null and (bool(_touch.get("car_mode")) or bool(_touch.get("drone_mode")) or bool(_touch.get("_dead"))):
		close()   # no building from a vehicle / the drone / while dead
	if _placing and _touch != null and (bool(_touch.get("car_mode")) or bool(_touch.get("drone_mode")) or bool(_touch.get("_dead"))):
		_stop_placing()
	if _tool != "" and _touch != null and (bool(_touch.get("car_mode")) or bool(_touch.get("drone_mode")) or bool(_touch.get("_dead"))):
		_stop_tool()
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 2.5)
		_canvas.queue_redraw()
	var t: float = move_toward(_t, 1.0 if _open else 0.0, delta * 5.0)
	if t != _t:
		_t = t
		_canvas.visible = _t > 0.001 or _placing or _tool != ""
		_canvas.queue_redraw()


# ------------------------------------------------------------------ layout
func _scale() -> float:
	if _touch != null:
		var v: Variant = _touch.get("_s")
		if v is float and float(v) > 0.0:
			return float(v)
	var vs := get_viewport().get_visible_rect().size
	return clampf(minf(vs.x / 1600.0, vs.y / 720.0), 0.4, 1.4)


func _safe_rect() -> Rect2:
	if _touch != null:
		var v: Variant = _touch.get("_safe")
		if v is Rect2 and (v as Rect2).size.x > 1.0:
			return v as Rect2
	return get_viewport().get_visible_rect()


func panel_rect() -> Rect2:
	var s := _scale()
	var safe := _safe_rect()
	var w := PANEL_W * s
	var x_open := safe.end.x - w - MARGIN * s
	var x_closed := get_viewport().get_visible_rect().size.x + 10.0
	var e := 1.0 - pow(1.0 - _t, 3.0)
	var y := safe.position.y + PANEL_TOP * s
	return Rect2(lerpf(x_closed, x_open, e), y, w, maxf(safe.end.y - y - MARGIN * s, 100.0 * s))


func _close_center(r: Rect2) -> Vector2:
	var s := _scale()
	return Vector2(r.end.x - 14.0 * s - 28.0 * s, r.position.y + HEADER_H * s * 0.5)


## Area under the header where section 2 puts the category icons.
func content_rect() -> Rect2:
	var r := panel_rect()
	var s := _scale()
	var top := HEADER_H * s
	return Rect2(r.position + Vector2(12.0, top + 8.0) * s, r.size - Vector2(24.0 * s, top + 20.0 * s))


## TouchControls / WeaponController ask: does the panel own this touch? (then the buttons behind it stay quiet)
func owns_touch(pos: Vector2) -> bool:
	if _close_frame == Engine.get_process_frames():
		return true
	if (_placing or _tool != "") and _act_hit(pos) != "":
		return true
	if _placing and _tool == "" and (_sl_drag or _slider_rect().has_point(pos)):
		return true
	return _t > 0.02 and panel_rect().has_point(pos)


# ------------------------------------------------------------------ input
func _input(event: InputEvent) -> void:
	if not _open and not _placing and _tool == "":
		return
	if _slider_input(event):
		get_viewport().set_input_as_handled()
		return
	var pos := Vector2.ZERO
	if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		pos = (event as InputEventScreenTouch).position
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and not DisplayServer.is_touchscreen_available():
		pos = (event as InputEventMouseButton).position
	else:
		return
	if _placing or _tool != "":
		var act := _act_hit(pos)
		if act != "":
			match act:
				"snap":
					_placer.snap_enabled = not _placer.snap_enabled
				"rotate":
					_placer.rotate_piece()
				"confirm":
					if _tool != "":
						_manager.apply()
					else:
						_placer.confirm()
				"cancel":
					_stop_placing()
					_stop_tool()
			_canvas.queue_redraw()
			get_viewport().set_input_as_handled()
			return
	if not _open:
		return
	var r := panel_rect()
	if not r.has_point(pos):
		return
	if pos.distance_to(_close_center(r)) <= 32.0 * _scale():
		_close_frame = Engine.get_process_frames()
		close()
	elif _cat != "" and pos.distance_to(_back_center(r)) <= 32.0 * _scale():
		_cat = ""
		_canvas.queue_redraw()
	else:
		var list := _items()
		for i in list.size():
			if _tile_rect(i).has_point(pos):
				_tap_tile(String(list[i]))
				break
	get_viewport().set_input_as_handled()


func _items() -> Array:
	return CATS + TOOLS if _cat == "" else MATS[_cat]


func _tap_tile(id: String) -> void:
	if _cat == "" and TOOLS.has(id):
		_start_tool(id)
		return
	if _cat == "":
		_cat = id
	else:
		selected_cat = _cat
		selected_mat = id
		piece_selected.emit(selected_cat, selected_mat)
		_start_placing()
	_canvas.queue_redraw()


func _tile_rect(i: int) -> Rect2:
	var cr := content_rect()
	var gap := 8.0 * _scale()
	var sz := (cr.size.x - 2.0 * gap) / 3.0
	return Rect2(cr.position + Vector2(float(i % 3) * (sz + gap), float(floori(float(i) / 3.0)) * (sz + gap)), Vector2(sz, sz))


func _back_center(r: Rect2) -> Vector2:
	var s := _scale()
	return Vector2(r.position.x + 14.0 * s + 28.0 * s, r.position.y + HEADER_H * s * 0.5)


# ------------------------------------------------------------------ drawing
## "<number> <riyal logo>" centred on cx, text baseline at base.
func _price_line(c: Control, cx: float, base: float, price: int, px: int, col: Color, prefix: String = "") -> void:
	var font: Font = UIKit.font(true)
	var txt := prefix + Wallet.fmt(price)
	var lh := float(px) * 0.86
	var lw := Wallet.icon_width(lh)
	var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var x0 := cx - (tw + 5.0 + lw) * 0.5
	c.draw_string_outline(font, Vector2(x0, base), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 4, Color(0, 0, 0, 0.6))
	c.draw_string(font, Vector2(x0, base), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
	Wallet.draw_icon(c, Vector2(x0 + tw + 5.0, base - lh * 0.92), lh, col)


func _draw_actions(c: Control, s: float) -> void:
	var tool_mode := _tool != ""
	var ok: bool
	if tool_mode:
		ok = _manager != null and _manager.can_apply()
	else:
		ok = _placer != null and _placer.valid
	for id in _act_ids():
		var p := _act_center(id)
		var rad := ACT_RAD * s
		var fill := BTN_COL
		if id == "confirm":
			fill = Color(0.18, 0.55, 0.25, 0.80) if ok else Color(0.30, 0.30, 0.30, 0.55)
		elif id == "cancel":
			fill = Color(0.60, 0.18, 0.18, 0.75)
		elif id == "snap" and _placer != null and _placer.snap_enabled:
			fill = Color(0.18, 0.40, 0.60, 0.80)
		c.draw_circle(p, rad, fill, true, -1.0, true)
		c.draw_arc(p, rad - 1.0, 0.0, TAU, 48, Color(1, 1, 1, 0.12), 2.0 * s, true)
		var w := 5.0 * s
		var col := ICON_COL if (id != "confirm" or ok) else Color(0.6, 0.6, 0.6, 0.8)
		match id:
			"confirm":
				c.draw_polyline(PackedVector2Array([p + Vector2(-17, 1) * s, p + Vector2(-5, 13) * s, p + Vector2(18, -13) * s]), col, w, true)
			"cancel":
				c.draw_line(p + Vector2(-14, -14) * s, p + Vector2(14, 14) * s, col, w, true)
				c.draw_line(p + Vector2(-14, 14) * s, p + Vector2(14, -14) * s, col, w, true)
			"snap":   # magnet; crossed out when snapping is off
				c.draw_arc(p + Vector2(0, -2) * s, 15.0 * s, PI, TAU, 20, col, w, true)
				c.draw_line(p + Vector2(-15, -2) * s, p + Vector2(-15, 14) * s, col, w, true)
				c.draw_line(p + Vector2(15, -2) * s, p + Vector2(15, 14) * s, col, w, true)
				c.draw_line(p + Vector2(-15, 9) * s, p + Vector2(-15, 15) * s, Color(0.95, 0.25, 0.25), w, true)
				c.draw_line(p + Vector2(15, 9) * s, p + Vector2(15, 15) * s, Color(0.95, 0.95, 0.95), w, true)
				if _placer != null and not _placer.snap_enabled:
					c.draw_line(p + Vector2(-20, 18) * s, p + Vector2(20, -20) * s, Color(0.95, 0.30, 0.30), w * 0.8, true)
			"rotate":
				c.draw_arc(p, 17.0 * s, -0.3, 4.6, 24, col, w, true)
				var tip := p + Vector2(cos(-0.3), sin(-0.3)) * 17.0 * s
				c.draw_colored_polygon(PackedVector2Array([tip + Vector2(-9, -3) * s, tip + Vector2(9, -3) * s, tip + Vector2(2, 13) * s]), col)
		if id == "confirm":
			# price under the tick: green when you can pay it, red (blinking after a refused confirm) when not;
			# demolish shows the refund with a plus
			var price := 0
			var prefix := ""
			var show := true
			if tool_mode:
				if not ok:
					show = false
				elif _tool == "demolish":
					price = _manager.refund()
					prefix = "+"
				else:
					price = _manager.upgrade_cost()
			else:
				price = Pieces.price(_placer.category, _placer.material)
			if show:
				var can: bool = (_tool == "demolish") or Wallet.balance() >= price
				var pcol: Color = Wallet.GREEN if can else RED
				var px := int((19.0 + 6.0 * _flash) * s)
				if _flash > 0.0:
					pcol = RED.lerp(Color.WHITE, 0.5 * (0.5 + 0.5 * sin(_flash * 22.0)))
				_price_line(c, p.x, p.y + rad + 24.0 * s, price, px, pcol, prefix)


func _draw_panel() -> void:
	var c := _canvas
	var s := _scale()
	if _placing:
		_draw_actions(c, s)
		if _tool == "":
			_draw_slider(c, s)
	if _t <= 0.001:
		return
	var r := panel_rect()
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL_COL
	sb.border_color = EDGE_COL
	sb.set_border_width_all(maxi(1, int(2.0 * s)))
	sb.set_corner_radius_all(int(22.0 * s))
	sb.anti_aliasing = true
	c.draw_style_box(sb, r)
	# header: hammer on the left, X on the right, a thin line under it
	if _cat == "":
		draw_hammer(c, Vector2(r.position.x + 52.0 * s, r.position.y + HEADER_H * s * 0.5), 0.5 * s, ICON_COL)
	else:
		var bc := _back_center(r)
		c.draw_circle(bc, 24.0 * s, BTN_COL, true, -1.0, true)
		var e := 9.0 * s
		c.draw_polyline(PackedVector2Array([bc + Vector2(e * 0.5, -e * 1.3), bc + Vector2(-e * 0.7, 0), bc + Vector2(e * 0.5, e * 1.3)]), ICON_COL, 3.5 * s, true)
		draw_piece(c, _cat, "", Vector2(r.position.x + 128.0 * s, r.position.y + HEADER_H * s * 0.5), 0.42 * s, ICON_COL)
	var cc := _close_center(r)
	c.draw_circle(cc, 24.0 * s, BTN_COL, true, -1.0, true)
	var d := 9.0 * s
	c.draw_line(cc + Vector2(-d, -d), cc + Vector2(d, d), ICON_COL, 3.5 * s, true)
	c.draw_line(cc + Vector2(-d, d), cc + Vector2(d, -d), ICON_COL, 3.5 * s, true)
	c.draw_line(r.position + Vector2(18.0 * s, HEADER_H * s), r.position + Vector2(r.size.x - 18.0 * s, HEADER_H * s), EDGE_COL, 2.0 * s)
	# tiles: main grid or the sub-menu of the open category
	var items := _items()
	for i in items.size():
		var id := String(items[i])
		var tr := _tile_rect(i)
		var sel: bool = (_cat == "" and ((_placing and selected_cat == id) or _tool == id)) or (_cat != "" and _placing and selected_cat == _cat and selected_mat == id)
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0.42, 0.40, 0.40, 0.45) if not sel else Color(0.55, 0.48, 0.22, 0.55)
		box.border_color = SEL_COL if sel else EDGE_COL
		box.set_border_width_all(maxi(1, int((3.0 if sel else 1.0) * s)))
		box.set_corner_radius_all(int(16.0 * s))
		box.anti_aliasing = true
		c.draw_style_box(box, tr)
		var k := tr.size.x / 100.0 * 0.82
		if _cat == "":
			var icol := ICON_COL
			if id == "demolish":
				icol = RED
			elif id == "upgrade":
				icol = SEL_COL
			draw_piece(c, id, "", tr.get_center(), k, icol)
		else:
			# material icon a little higher, its price in the bottom of the tile
			draw_piece(c, _cat, id, tr.get_center() + Vector2(0, -tr.size.y * 0.09), k * 0.78, MAT_COL[id])
			var pr := Pieces.price(_cat, id)
			_price_line(c, tr.get_center().x, tr.end.y - 8.0 * s, pr, int(15.0 * s), Wallet.GREEN if Wallet.balance() >= pr else RED)
