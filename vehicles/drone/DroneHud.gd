class_name DroneHud
extends CanvasLayer
## Green FPV HUD of the drone camera (section 4). One Control, redrawn every frame while visible.
## Layout (reference 1600x720, same space as ui/TouchControls.gd; the two stick areas at the bottom corners stay free):
##   frame corners (camera frame) + centre cross | top-left: REC dot + time | top-centre: compass tape + heading
##   top-right: battery | left edge: altitude tape | right edge: speed tape | bottom-centre: coordinates
## DroneView.gd calls  begin(drone)  when the view starts (short static burst) and  end()  when it stops.

const GREEN := Color(0.30, 1.0, 0.42, 0.96)
const GREEN_DIM := Color(0.30, 1.0, 0.42, 0.50)
const GREEN_FAINT := Color(0.30, 1.0, 0.42, 0.16)
const SHADOW := Color(0.0, 0.08, 0.02, 0.65)
const REC_RED := Color(1.0, 0.16, 0.14, 1.0)
const WARN := Color(1.0, 0.78, 0.15, 1.0)

var drone: FpvDrone
var _c: Control
var _tc: Node
var _t := 0.0          # seconds since begin()
var _static := 0.0     # seconds of start-up static left
var _lost := false     # section 7: the pilot died, the link is breaking up (continuous static + SIGNAL LOST)
var _rec_time := 0.0
var _redraw_t := 0.0   # the HUD is redrawn 30 times a second (it has many text draws: cheaper on phones)
var _vel_kmh := 0.0
var _last_pos := Vector3.ZERO
var _have_last := false
var _s := 1.0
var _r := Rect2()
var vision: DroneVision          # set by DroneView: the current vision mode (day / night / thermal) is shown on the HUD
var _notice := ""
var _notice_t := 0.0
var _notice_warn := false
var _lock_t := 99.0              # seconds since the target was locked (drives the lock-on animation + the red flash)
var _acq := 0.0                  # 0..1: how "acquired" the designator box is (it closes in on a target under the crosshair)
const LOCK_RED := Color(1.0, 0.18, 0.14, 1.0)


func _ready() -> void:
	layer = 9   # under the touch HUD (10: sticks, buttons), over the DroneView blur / bars (8)
	_c = Control.new()
	_c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_c.draw.connect(_draw_hud)
	add_child(_c)
	visible = false
	set_process(false)


func begin(d: FpvDrone) -> void:
	drone = d
	_t = 0.0
	_static = 0.45
	_rec_time = 0.0
	_have_last = false
	_notice_t = 0.0
	_lock_t = 99.0
	_acq = 0.0
	visible = true
	set_process(true)


## Section 7: the link is breaking up (the pilot died and the drone fell out of control).
func set_lost(on: bool) -> void:
	_lost = on


## A short message in the middle of the lower picture ("THERMAL", "NO TARGET" ...).
func notify(text: String, secs: float = 1.4, warn: bool = false) -> void:
	_notice = text
	_notice_t = secs
	_notice_warn = warn


## DroneView: the target was locked (start of the lock-on animation).
func on_locked() -> void:
	_lock_t = 0.0
	notify("TARGET LOCKED", 1.6, true)


func end() -> void:
	_lost = false
	_notice_t = 0.0
	visible = false
	set_process(false)
	drone = null


func _process(delta: float) -> void:
	if drone == null or not is_instance_valid(drone):
		return
	_t += delta
	_rec_time += delta
	_notice_t = maxf(0.0, _notice_t - delta)
	_lock_t += delta
	_acq = move_toward(_acq, 1.0 if (drone.aim_hit or drone.strike_active) else 0.0, delta * 5.0)
	_static = 0.45 if _lost else maxf(0.0, _static - delta)
	if _have_last:
		var inst := (drone.global_position - _last_pos).length() / maxf(delta, 0.0001) * 3.6
		_vel_kmh = lerpf(_vel_kmh, inst, 1.0 - exp(-10.0 * delta))
	_last_pos = drone.global_position
	_have_last = true
	_redraw_t += delta
	if _redraw_t >= 0.033:
		_redraw_t = 0.0
		_c.queue_redraw()


# ---------------------------------------------------------------- layout helpers (reference 1600x720 -> screen)
func _layout() -> void:
	var vp := _c.size
	_r = Rect2(Vector2.ZERO, vp)
	if _tc == null or not is_instance_valid(_tc):
		_tc = get_tree().get_first_node_in_group("touch_controls")
	if _tc != null:
		var sr: Variant = _tc.get("_safe")
		if sr is Rect2 and (sr as Rect2).size.x > 10.0:
			_r = sr
	_s = clampf(minf(_r.size.x / 1600.0, _r.size.y / 720.0), 0.4, 1.4)


func _L(x: float, y: float) -> Vector2:
	return Vector2(_r.position.x + x * _s, _r.end.y - (720.0 - y) * _s)


func _R(x: float, y: float) -> Vector2:
	return Vector2(_r.end.x - (1600.0 - x) * _s, _r.end.y - (720.0 - y) * _s)


func _C(x: float, y: float) -> Vector2:
	return Vector2(_r.position.x + _r.size.x * 0.5 + (x - 800.0) * _s, _r.end.y - (720.0 - y) * _s)


func _text(p: Vector2, txt: String, size: float, col: Color = GREEN, align: int = 0) -> void:
	var font := ThemeDB.fallback_font
	var fs := int(size * _s)
	var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var q := p
	if align == 1:
		q.x -= w * 0.5
	elif align == 2:
		q.x -= w
	_c.draw_string_outline(font, q, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, SHADOW)
	_c.draw_string(font, q, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _line(a: Vector2, b: Vector2, w: float, col: Color = GREEN) -> void:
	_c.draw_line(a + Vector2(1, 1) * _s, b + Vector2(1, 1) * _s, SHADOW, w * _s + 1.0)   # soft shadow keeps it readable on bright sky
	_c.draw_line(a, b, col, w * _s)


# ---------------------------------------------------------------- drawing
func _draw_hud() -> void:
	if drone == null or not is_instance_valid(drone):
		return
	_layout()
	var flick := 1.0
	if _static > 0.0:
		flick = 0.25 + 0.75 * (1.0 if fmod(_t * 31.0, 1.0) > 0.5 else 0.0)
	var mod := Color(1, 1, 1, flick)
	_c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_frame()
	_draw_rec()
	_draw_compass()
	_draw_battery()
	_draw_tape_altitude()
	_draw_tape_speed()
	_draw_coords()
	_draw_designator()
	_draw_notice()
	if _static > 0.0:
		_draw_static(mod)
	if _lost and fmod(_t * 2.5, 1.0) < 0.7:
		_text(_C(800.0, 330.0), "SIGNAL LOST", 44.0, REC_RED, 1)


## camera frame: four corner brackets (the centre reticle is _draw_reticle)
func _draw_frame() -> void:
	var m := 16.0
	var l := 64.0
	var tl := _L(m, m)
	var br := _R(1600.0 - m, 720.0 - m)
	var tr := Vector2(br.x, tl.y)
	var bl := Vector2(tl.x, br.y)
	var ll := l * _s
	var w := 3.0
	_line(tl, tl + Vector2(ll, 0), w)
	_line(tl, tl + Vector2(0, ll), w)
	_line(tr, tr + Vector2(-ll, 0), w)
	_line(tr, tr + Vector2(0, ll), w)
	_line(bl, bl + Vector2(ll, 0), w)
	_line(bl, bl + Vector2(0, -ll), w)
	_line(br, br + Vector2(-ll, 0), w)
	_line(br, br + Vector2(0, -ll), w)


func _draw_rec() -> void:
	var p := _L(124.0, 36.0)   # right of the pause button
	var on := fmod(_rec_time, 1.0) < 0.62
	if on:
		_c.draw_circle(p + Vector2(0, -8.0 * _s), 9.0 * _s, REC_RED, true, -1.0, true)
	var secs := int(_rec_time)
	_text(p + Vector2(22.0 * _s, 0), "REC  %02d:%02d" % [secs / 60, secs % 60], 26.0)
	if drone.strike_active:
		var blink := fmod(_t, 0.5) < 0.32
		_text(p + Vector2(22.0 * _s, 30.0 * _s), "ATTACK RUN   SPD %d km/h" % int(round(_vel_kmh)), 18.0, LOCK_RED if blink else GREEN_DIM)
	else:
		_text(p + Vector2(22.0 * _s, 30.0 * _s), "LOOK-FLY   THR %d%%" % int(round(drone.thrust_g / FpvDrone.MAX_THRUST_G * 100.0)), 18.0, GREEN_DIM)
	var vname := vision.label() if vision != null else "DAY"
	_text(p + Vector2(22.0 * _s, 56.0 * _s), "VIS  " + vname, 18.0, GREEN_DIM if vname == "DAY" else GREEN)


func _draw_compass() -> void:
	var hdg := drone.heading_deg()
	var cx := _C(800.0, 0.0).x
	var y := _C(800.0, 52.0).y
	var half := 270.0 * _s
	var span := 90.0   # degrees shown
	var ppd := half * 2.0 / span
	_line(Vector2(cx - half, y), Vector2(cx + half, y), 2.0, GREEN_DIM)
	var start := int(floor(hdg - span * 0.5 - 1.0))
	var stop := int(ceil(hdg + span * 0.5 + 1.0))
	for d in range(start, stop + 1):
		if d % 5 != 0:
			continue
		var x := cx + (float(d) - hdg) * ppd
		if absf(x - cx) > half:
			continue
		var deg := posmod(d, 360)
		var major := deg % 15 == 0
		var th := (14.0 if major else 7.0) * _s
		_line(Vector2(x, y), Vector2(x, y - th), 2.0, GREEN if major else GREEN_DIM)
		if deg % 45 == 0:
			var lab := ""
			match deg:
				0: lab = "N"
				45: lab = "NE"
				90: lab = "E"
				135: lab = "SE"
				180: lab = "S"
				225: lab = "SW"
				270: lab = "W"
				315: lab = "NW"
			_text(Vector2(x, y - 20.0 * _s), lab, 24.0, GREEN, 1)
		elif deg % 15 == 0:
			_text(Vector2(x, y - 20.0 * _s), "%d" % deg, 16.0, GREEN_DIM, 1)
	# pointer + heading box
	var pt := PackedVector2Array([Vector2(cx, y + 3.0 * _s), Vector2(cx - 8.0 * _s, y + 15.0 * _s), Vector2(cx + 8.0 * _s, y + 15.0 * _s)])
	_c.draw_colored_polygon(pt, GREEN)
	_text(Vector2(cx, y + 40.0 * _s), "%03d°" % int(round(hdg)) if int(round(hdg)) < 360 else "000°", 24.0, GREEN, 1)


func _draw_battery() -> void:
	var p := _R(1540.0, 40.0)
	var w := 74.0 * _s
	var h := 28.0 * _s
	var frac := clampf(drone.battery / 100.0, 0.0, 1.0)
	var low := frac < 0.2
	var col := GREEN
	if low:
		col = WARN if fmod(_t, 0.8) < 0.5 else GREEN_DIM
	var box := Rect2(p.x - w, p.y - h * 0.5, w, h)
	_c.draw_rect(box, col, false, 2.5 * _s)
	_c.draw_rect(Rect2(box.end.x + 1.0, p.y - h * 0.22, 5.0 * _s, h * 0.44), col)
	var inner := box.grow(-4.0 * _s)
	_c.draw_rect(Rect2(inner.position, Vector2(inner.size.x * frac, inner.size.y)), col)
	_text(Vector2(box.position.x - 12.0 * _s, p.y + 9.0 * _s), "BAT %d%%" % int(round(drone.battery)), 24.0, col, 2)


## left edge: altitude above the ground (scrolling ticks, box with the exact value)
func _draw_tape_altitude() -> void:
	var alt := drone.height_agl()
	var x := _L(70.0, 0.0).x
	var cy := _L(0.0, 262.0).y
	_vertical_tape(x, cy, alt, 2.0, 10.0, 6.0, false, "ALT", "%.1f m" % alt)


## right edge: speed in km/h
func _draw_tape_speed() -> void:
	var x := _R(1530.0, 0.0).x
	var cy := _R(0.0, 262.0).y
	_vertical_tape(x, cy, _vel_kmh, 5.0, 25.0, 2.6, true, "SPD", "%d km/h" % int(round(_vel_kmh)))


func _vertical_tape(x: float, cy: float, value: float, minor: float, major: float, ppu: float, right_side: bool, title: String, readout: String) -> void:
	var half := 110.0 * _s
	var dir := -1.0 if right_side else 1.0   # ticks point inward
	_line(Vector2(x, cy - half), Vector2(x, cy + half), 2.0, GREEN_DIM)
	var span := half / (ppu * _s)
	var v0 := floorf((value - span) / minor) * minor
	var v := v0
	while v <= value + span:
		var y := cy - (v - value) * ppu * _s
		if absf(y - cy) <= half:
			var is_major := is_zero_approx(fmod(v, major))
			var tl := (16.0 if is_major else 8.0) * _s * dir
			_line(Vector2(x, y), Vector2(x + tl, y), 2.0, GREEN if is_major else GREEN_DIM)
			if is_major and absf(y - cy) > 20.0 * _s:
				var tx := x + (24.0 * _s) * dir
				_text(Vector2(tx, y + 6.0 * _s), "%d" % int(v), 16.0, GREEN_DIM, 2 if right_side else 0)
		v += minor
	# value box + pointer
	var bw := 112.0 * _s
	var bh := 30.0 * _s
	var bx := x + (14.0 * _s) * dir if not right_side else x - 14.0 * _s - bw
	var box := Rect2(bx, cy - bh * 0.5, bw, bh)
	_c.draw_rect(box, Color(0.0, 0.08, 0.02, 0.45))
	_c.draw_rect(box, GREEN, false, 2.0 * _s)
	_text(Vector2(box.position.x + bw * 0.5, cy + 8.0 * _s), readout, 19.0, GREEN, 1)
	_text(Vector2(x + (0.0 if not right_side else 0.0), cy - half - 12.0 * _s), title, 17.0, GREEN_DIM, 2 if right_side else 0)


## bottom centre: world coordinates (metres) of the drone
func _draw_coords() -> void:
	var p := drone.global_position
	var y := _C(800.0, 690.0).y
	_text(Vector2(_C(800.0, 0.0).x, y), "X %.1f   Y %.1f   Z %.1f" % [p.x, p.y, p.z], 20.0, GREEN, 1)


# ---------------------------------------------------------------- designator (reticle + thermal track + lock)
## Centre of the picture: the electronic reticle. A heat source near it (car / NPC / player / helicopter) captures it: the reticle dims, an amber
## tracking marker with the exact name sits on the target and follows it. Before the lock: a box closes in on whatever the laser sees (range + class).
## After the strike button: the red lock-on animation that follows the target on the screen, with class, range, time to impact.
func _draw_designator() -> void:
	var cc := _c.size * 0.5
	if drone.strike_active:
		_draw_locked(cc)
		return
	if drone.track_active:
		_draw_reticle(cc, true)
		_draw_track(cc)
		return
	_draw_reticle(cc, false)
	var hit := drone.aim_hit
	var half := lerpf(96.0, 50.0, ease(_acq, 0.4)) * _s
	var col := GREEN if hit else GREEN_DIM
	var bl := 16.0 * _s
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var corner := cc + Vector2(sx * half, sy * half)
			_line(corner, corner + Vector2(-sx * bl, 0.0), 2.5, col)
			_line(corner, corner + Vector2(0.0, -sy * bl), 2.5, col)
	# slow "scanning" tick marks on the box edges when nothing is under the crosshair
	if not hit:
		var o := fmod(_t * 0.8, 1.0)
		_line(cc + Vector2(-half + o * half * 2.0, -half), cc + Vector2(-half + o * half * 2.0, -half + 8.0 * _s), 2.0, GREEN_DIM)
	if hit:
		var tag := drone.aim_class if drone.aim_class != "" else "TARGET"
		_text(cc + Vector2(0.0, half + 30.0 * _s), "%s   %d m" % [tag, int(round(drone.aim_dist))], 21.0, GREEN, 1)
		_text(cc + Vector2(0.0, half + 54.0 * _s), "READY - PRESS STRIKE", 15.0, GREEN_DIM, 1)
	else:
		_text(cc + Vector2(0.0, half + 30.0 * _s), "NO RANGE", 18.0, GREEN_DIM, 1)


## The electronic reticle: a ring made of four arcs (slowly scanning while nothing is seen, still when something is), a crosshair with a gap,
## a ruler scale (ticks) on the four arms, a centre diamond + dot and a range read-out. tracking = true: dimmed (the designator is on a target).
func _draw_reticle(cc: Vector2, tracking: bool) -> void:
	var fade := 0.38 if tracking else 1.0
	var col := Color(GREEN.r, GREEN.g, GREEN.b, GREEN.a * fade)
	var dim := Color(GREEN.r, GREEN.g, GREEN.b, 0.55 * fade)
	var faint := Color(GREEN.r, GREEN.g, GREEN.b, 0.22 * fade)
	var ring := 30.0 * _s
	var spin := 0.0 if (drone.aim_hit or tracking) else _t * 0.6
	for i in 4:
		var a0 := spin + float(i) * PI * 0.5 + 0.28
		_c.draw_arc(cc, ring, a0, a0 + PI * 0.5 - 0.56, 12, col, 2.5 * _s, true)
	_c.draw_arc(cc, ring + 10.0 * _s, 0.0, TAU, 48, faint, 1.5 * _s, true)
	var g := 9.0 * _s
	for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var dv: Vector2 = d
		var nrm := Vector2(-dv.y, dv.x)
		_line(cc + dv * g, cc + dv * (ring - 5.0 * _s), 2.0, col)
		_line(cc + dv * (ring + 14.0 * _s), cc + dv * (ring + 92.0 * _s), 1.5, dim)
		for j in 6:
			var r := ring + (14.0 + float(j) * 15.0) * _s
			var th := (7.0 if j % 2 == 0 else 4.0) * _s
			_line(cc + dv * r + nrm * th, cc + dv * r - nrm * th, 1.5, dim if j % 2 == 0 else faint)
	var dm := 5.5 * _s
	var dia := PackedVector2Array([cc + Vector2(0, -dm), cc + Vector2(dm, 0), cc + Vector2(0, dm), cc + Vector2(-dm, 0), cc + Vector2(0, -dm)])
	_c.draw_polyline(dia, col, 1.5 * _s, true)
	_c.draw_circle(cc, 1.8 * _s, col)
	# range read-out beside the ring
	var rng := "RNG %d m" % int(round(drone.aim_dist)) if drone.aim_hit else "RNG ---"
	_text(cc + Vector2(ring + 106.0 * _s, 6.0 * _s), rng, 16.0, col)


## The thermal track marker: amber brackets on the target (closing animation at the capture, then a slow pulse), side ticks, a small cross,
## the exact name above and class + range below, and a dashed line back to the picture centre when the target is far from it.
func _draw_track(cc: Vector2) -> void:
	var cam := drone.cam
	if cam == null or not is_instance_valid(cam):
		return
	var tp := drone.track_pos
	if cam.is_position_behind(tp):
		return
	var sp := cam.unproject_position(tp)
	var dist := cam.global_position.distance_to(tp)
	var focal := _c.size.y * 0.5 / tan(deg_to_rad(maxf(cam.fov, 20.0)) * 0.5)
	var size_m := 1.9
	if drone.track_class == "VEHICLE":
		size_m = 4.4
	elif drone.track_class == "AIRCRAFT":
		size_m = 9.0
	var half := clampf(size_m * focal / maxf(dist, 1.0) * 0.62, 30.0 * _s, 130.0 * _s)
	var k := clampf(drone.track_age / 0.30, 0.0, 1.0)
	var e := 1.0 - pow(1.0 - k, 3.0)
	var h := lerpf(half * 2.3, half, e) + (sin(_t * 5.0) * 1.8 * _s if k >= 1.0 else 0.0)
	var col := WARN
	if k >= 1.0 and fmod(_t, 1.0) > 0.82:
		col = Color(WARN.r, WARN.g, WARN.b, 0.7)
	# capture animation: a turning diamond closes in
	if k < 1.0:
		var rot := (1.0 - e) * 1.3
		var pts: Array = []
		for i in 4:
			var a := rot + PI * 0.25 + float(i) * PI * 0.5
			pts.append(sp + Vector2(cos(a), sin(a)) * h * 1.3)
		for i in 4:
			_line(pts[i], pts[(i + 1) % 4], 2.0, Color(col.r, col.g, col.b, 0.8 * (1.0 - e)))
	var bl := clampf(h * 0.42, 12.0 * _s, 30.0 * _s)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var corner := sp + Vector2(sx * h, sy * h)
			_line(corner, corner + Vector2(-sx * bl, 0.0), 3.0, col)
			_line(corner, corner + Vector2(0.0, -sy * bl), 3.0, col)
	for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var dv: Vector2 = d
		_line(sp + dv * (h + 5.0 * _s), sp + dv * (h + 15.0 * _s), 2.0, col)
	var m := 9.0 * _s
	_line(sp + Vector2(-m, 0.0), sp + Vector2(-3.0 * _s, 0.0), 2.0, col)
	_line(sp + Vector2(m, 0.0), sp + Vector2(3.0 * _s, 0.0), 2.0, col)
	_line(sp + Vector2(0.0, -m), sp + Vector2(0.0, -3.0 * _s), 2.0, col)
	_line(sp + Vector2(0.0, m), sp + Vector2(0.0, 3.0 * _s), 2.0, col)
	_c.draw_circle(sp, 2.2 * _s, col)
	# dashed link to the picture centre
	var dv2 := sp - cc
	if dv2.length() > h * 2.0:
		var dn := dv2.normalized()
		var d0 := 44.0 * _s
		while d0 < dv2.length() - h * 1.4:
			_line(cc + dn * d0, cc + dn * minf(d0 + 8.0 * _s, dv2.length()), 1.5, Color(col.r, col.g, col.b, 0.45))
			d0 += 18.0 * _s
	_text(sp + Vector2(0.0, -h - 20.0 * _s), drone.track_name, 22.0, col, 1)
	_text(sp + Vector2(0.0, h + 30.0 * _s), "%s   %d m" % [drone.track_class, int(round(dist))], 19.0, col, 1)
	if fmod(_t, 0.8) < 0.5:
		_text(sp + Vector2(0.0, h + 54.0 * _s), "PRESS STRIKE", 15.0, LOCK_RED, 1)


func _draw_locked(cc: Vector2) -> void:
	var cam := drone.cam
	if cam == null or not is_instance_valid(cam):
		return
	var tp := drone.strike_pos
	var behind := cam.is_position_behind(tp)
	var sp := cam.unproject_position(tp)
	var rect := Rect2(_c.size * 0.04, _c.size * 0.92)
	var onscreen := not behind and rect.has_point(sp)
	var blink := fmod(_t, 0.4) < 0.26
	var red := LOCK_RED
	if not onscreen:
		# the target is out of the picture: an arrow at the edge shows where it is
		var dirv := (sp - cc) if not behind else -(sp - cc)
		if dirv.length() < 1.0:
			dirv = Vector2.UP
		dirv = dirv.normalized()
		var edge := cc + dirv * minf(_c.size.x, _c.size.y) * 0.40
		var side := Vector2(-dirv.y, dirv.x)
		var tri := PackedVector2Array([edge + dirv * 26.0 * _s, edge - dirv * 14.0 * _s + side * 18.0 * _s, edge - dirv * 14.0 * _s - side * 18.0 * _s])
		_c.draw_colored_polygon(tri, red)
		_text(edge - dirv * 34.0 * _s + Vector2(0.0, 6.0 * _s), "TARGET", 18.0, red, 1)
		return
	# lock-on animation: the outer diamond closes in and turns, then the box stays and pulses
	var k := clampf(_lock_t / 0.45, 0.0, 1.0)
	var e := 1.0 - pow(1.0 - k, 3.0)
	var size := lerpf(150.0, 46.0, e) * _s + (sin(_t * 9.0) * 2.5 * _s if k >= 1.0 else 0.0)
	var rot := (1.0 - e) * 1.2
	var pts: Array = []
	for i in 4:
		var a := rot + PI * 0.25 + float(i) * PI * 0.5
		pts.append(sp + Vector2(cos(a), sin(a)) * size * 1.35)
	for i in 4:
		_line(pts[i], pts[(i + 1) % 4], 3.0, red)
	var bl := 15.0 * _s
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var corner := sp + Vector2(sx, sy) * size * 0.78
			_line(corner, corner + Vector2(-sx * bl, 0.0), 3.0, red)
			_line(corner, corner + Vector2(0.0, -sy * bl), 3.0, red)
	_c.draw_circle(sp, 3.5 * _s, red)
	_line(sp + Vector2(-12.0, 0.0) * _s, sp + Vector2(-5.0, 0.0) * _s, 2.0, red)
	_line(sp + Vector2(12.0, 0.0) * _s, sp + Vector2(5.0, 0.0) * _s, 2.0, red)
	_line(sp + Vector2(0.0, -12.0) * _s, sp + Vector2(0.0, -5.0) * _s, 2.0, red)
	_line(sp + Vector2(0.0, 12.0) * _s, sp + Vector2(0.0, 5.0) * _s, 2.0, red)
	# dashed line crosshair -> target
	var dv := sp - cc
	if dv.length() > size * 2.0:
		var dn := dv.normalized()
		var d0 := size * 1.5
		while d0 < dv.length() - size * 1.5:
			_line(cc + dn * d0, cc + dn * minf(d0 + 10.0 * _s, dv.length()), 2.0, Color(red.r, red.g, red.b, 0.7))
			d0 += 20.0 * _s
	_text(sp + Vector2(0.0, -size * 1.35 - 12.0 * _s), "TARGET LOCKED" if blink or _lock_t < 1.0 else "", 22.0, red, 1)
	_text(sp + Vector2(0.0, size * 1.35 + 28.0 * _s), "%s   %d m" % [drone.strike_target_name if drone.strike_target_name != "" else "TARGET", int(round(drone.strike_dist))], 21.0, red, 1)
	_text(sp + Vector2(0.0, size * 1.35 + 52.0 * _s), "IMPACT  %.1f s" % drone.strike_eta, 18.0, GREEN, 1)


func _draw_notice() -> void:
	# red flash frame right after the lock
	if _lock_t < 0.5 and drone.strike_active:
		var a := (1.0 - _lock_t / 0.5) * 0.45
		var th := 14.0 * _s
		_c.draw_rect(Rect2(Vector2.ZERO, _c.size), Color(1.0, 0.1, 0.08, a), false, th * 2.0)
	if _notice_t <= 0.0 or _notice == "":
		return
	var a2 := clampf(_notice_t / 0.3, 0.0, 1.0)
	var col := LOCK_RED if _notice_warn else GREEN
	col.a *= a2
	_text(_C(800.0, 560.0), _notice, 34.0, col, 1)


## start-up static: a few random bars + noise lines over the picture (the first ~0.4 s of the link)
func _draw_static(_mod: Color) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_t * 60.0)
	var k := clampf(_static / 0.45, 0.0, 1.0)
	for i in range(int(14.0 * k) + 2):
		var y := rng.randf() * _r.size.y + _r.position.y
		var h := rng.randf_range(1.0, 7.0) * _s
		var x0 := _r.position.x + rng.randf() * _r.size.x * 0.4
		var w := rng.randf_range(0.2, 0.9) * _r.size.x
		_c.draw_rect(Rect2(x0, y, w, h), Color(0.75, 1.0, 0.8, rng.randf_range(0.05, 0.22) * k))
