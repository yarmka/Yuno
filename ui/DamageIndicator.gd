extends CanvasLayer
## Red arcs around the screen centre that point at where the damage came from (the direction the hit travelled is reversed).
## Created by the weapon controller for the local player. Hits without a direction (falls, bleeding, explosions) show nothing.

const LIFE := 1.4
const MAX_MARKS := 6

var _player: Node
var _cam_src: Node
var _canvas: Control
var _marks: Array = []   # {"dir": Vector3 (flat, towards the attacker), "t": seconds left}


func setup(player: Node) -> void:
	_player = player
	layer = 12
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_marks)
	add_child(_canvas)
	var health = player.get("health")
	if health != null and not health.damaged.is_connected(_on_damaged):
		health.damaged.connect(_on_damaged)


func _on_damaged(_amount: float, hit_direction: Vector3) -> void:
	var d := Vector3(-hit_direction.x, 0.0, -hit_direction.z)
	if d.length() < 0.2:
		return
	d = d.normalized()
	for m in _marks:
		if (m["dir"] as Vector3).dot(d) > 0.96:   # same side: refresh instead of stacking
			m["t"] = LIFE
			return
	_marks.append({"dir": d, "t": LIFE})
	if _marks.size() > MAX_MARKS:
		_marks.remove_at(0)


func _process(delta: float) -> void:
	if _marks.is_empty():
		return
	for m in _marks:
		m["t"] = float(m["t"]) - delta
	_marks = _marks.filter(func(m): return float(m["t"]) > 0.0)
	if _canvas != null:
		_canvas.queue_redraw()


func _draw_marks() -> void:
	if _player == null or not is_instance_valid(_player) or _marks.is_empty():
		return
	var cam := _player.get("camera") as Camera3D
	if cam == null:
		return
	var fwd := Vector3(-cam.global_basis.z.x, 0.0, -cam.global_basis.z.z)
	var right := Vector3(cam.global_basis.x.x, 0.0, cam.global_basis.x.z)
	if fwd.length() < 0.05:
		return
	fwd = fwd.normalized()
	right = right.normalized()
	var c := _canvas.size * 0.5
	var r := minf(_canvas.size.x, _canvas.size.y) * 0.30
	var w := maxf(4.0, r * 0.05)
	for m in _marks:
		var d: Vector3 = m["dir"]
		var ang := atan2(right.dot(d), fwd.dot(d)) - PI * 0.5   # 0 = straight ahead (up on screen), clockwise
		var a := clampf(float(m["t"]) / LIFE, 0.0, 1.0)
		_canvas.draw_arc(c, r, ang - 0.28, ang + 0.28, 20, Color(0.0, 0.0, 0.0, 0.35 * a), w + 3.0, true)
		_canvas.draw_arc(c, r, ang - 0.28, ang + 0.28, 20, Color(1.0, 0.1, 0.08, 0.85 * a), w, true)
