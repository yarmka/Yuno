@tool
extends Control

const Icons = preload("res://ui/Icons.gd")
const UIKit = preload("res://ui/UIKit.gd")
const WeaponDB = preload("res://ui/WeaponDB.gd")
const Wallet = preload("res://ui/Wallet.gd")
const FpsMode = preload("res://world/maps/FpsMode.gd")
## Editable minimap panel + health strip (everything here is normal nodes: open ui/Minimap.tscn and move/recolor them).
## Size is 355 x 190 in the 1600x720 reference layout; TouchControls places it at the top-right and scales it.
## Ammo count (magazine / reserve), a direction arrow, a vehicle icon and the weapon icon are drawn directly on the lower part of the map (no dark band).
## Under it: the health bar. Call set_ammo(mag, reserve) to update the numbers, set_weapon(id) to change the weapon icon.
## Behind the band: a radar map. No buildings are drawn; only people close to the player show up, as red dots
## (nodes in the groups radar_target / npc / enemy / remote_player, or another node of the group "player").
## The radar is rotated with the camera, so up on the map = the direction you look.
## Tapping the band opens the weapon wheel (TouchControls does the hit test, see BAND_RECT).

@export var normal_color: Color = Color(0.90, 0.87, 0.86, 0.92)
@export var ammo_mag: int = 32
@export var ammo_reserve: int = 320
@export var panel_color: Color = Color(0.06, 0.05, 0.05, 0.64)
@export var weapon_color: Color = Color(0.93, 0.94, 0.96, 0.96)
@export var map_color: Color = Color(0.43, 0.43, 0.44, 0.90)
@export var map_line_color: Color = Color(0, 0, 0, 0.13)
@export var blip_color: Color = Color(0.95, 0.12, 0.10, 1.0)
## Pixels per metre on the radar (map is 345 x 158 px, the player is in its centre).
@export_range(0.5, 6.0) var radar_px_per_m: float = 1.5
@export var damage_color: Color = Color(0.92, 0.10, 0.08, 0.96)
## Seconds the bar stays fully red after a hit, then it fades back to normal_color over damage_fade seconds.
@export var damage_hold: float = 1.2
@export var damage_fade: float = 0.6
## Recovery: when health goes up the bar turns a little green and fades back to white.
@export var heal_color: Color = Color(0.40, 0.92, 0.45, 0.96)
@export var heal_hold: float = 0.35
@export var heal_fade: float = 0.75
@export_range(0.0, 1.0) var preview_health: float = 1.0:
	set(value):
		preview_health = value
		_ratio = value
		_trail = value
		_apply()

@onready var _fill: ColorRect = get_node_or_null("HealthStrip/Fill")
@onready var _trail_rect: ColorRect = get_node_or_null("HealthStrip/Trail")
@onready var _strip: Control = get_node_or_null("HealthStrip")

const BAND_RECT := Rect2(10.0, 96.0, 345.0, 56.0)
const MAP_RECT := Rect2(0.0, 0.0, 355.0, 152.0)
## Any tap inside this rect (map + band + health bar) opens the weapon wheel.
const PANEL_RECT := Rect2(0.0, 0.0, 355.0, 190.0)
## The map is cut at an angle on its left side (like the reference): x of the left edge at the top and at the bottom of the map.
const CUT_TOP_X := 66.0
const CUT_BOTTOM_X := 0.0
const RADAR_GROUPS := ["radar_target", "npc", "enemy", "remote_player"]

var weapon_id: String = ""
var _player: Node
var _blips: Array = []   # Vector2 offsets from the map centre (px)
var _ratio: float = 1.0
var _trail: float = 1.0
var _red_time: float = 0.0
var _green_time: float = 0.0
var _blip_timer: float = 0.0
var _was_animating: bool = false
var _p_xz := Vector2.ZERO    # player position (world x, z) for the map grid
var _yaw := 0.0              # camera yaw: up on the map = where you look
var _have_pose := false


# ---------------------------------------------------------------- baked picture
# The whole panel (map, lanes, money, ammo, icons) is painted into a SubViewport ONLY when something changes.
# Every other frame the screen draws one textured quad. In the editor it still paints directly.
const BAKE_RECT := Rect2(-300.0, 0.0, 660.0, 168.0)   # money sits left of the panel, so the picture is wider than it
const BAKED_SHADER: Shader = preload("res://ui/baked_ui.gdshader")
var _c: CanvasItem = self      # where the paint calls go
var _vp: SubViewport = null


func _setup_bake() -> void:
	if Engine.is_editor_hint():
		return
	_vp = SubViewport.new()
	_vp.disable_3d = true
	_vp.transparent_bg = true
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_vp)
	var surface := Control.new()
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	surface.draw.connect(_paint)
	_vp.add_child(surface)
	_c = surface
	var m := ShaderMaterial.new()
	m.shader = BAKED_SHADER
	material = m   # only this node: the health strip children keep the normal material
	item_rect_changed.connect(_request_bake)
	get_viewport().size_changed.connect(_request_bake)


func _request_bake() -> void:
	if _vp == null:
		queue_redraw()
		return
	# real screen pixels per panel unit, so the baked text stays sharp
	var k: float = clampf(get_viewport().get_final_transform().get_scale().x * scale.x, 0.5, 3.0)
	var px := Vector2i((BAKE_RECT.size * k).ceil())
	if _vp.size != px:
		_vp.size = px
	_vp.canvas_transform = Transform2D(0.0, Vector2(k, k), 0.0, -BAKE_RECT.position * k)
	(_c as Control).queue_redraw()
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	queue_redraw()


func _draw() -> void:
	if _vp == null:
		_paint()
		return
	draw_texture_rect(_vp.get_texture(), Rect2(BAKE_RECT.position, Vector2(_vp.size) / _vp.canvas_transform.get_scale()), false)


func _ready() -> void:
	_setup_bake()
	_apply()
	_request_bake()
	if not Engine.is_editor_hint():
		Wallet.listeners.append(_on_money)
		tree_exiting.connect(func() -> void: Wallet.listeners.erase(_on_money))


## Money counter: top-left of the map (just left of the panel), right-aligned, green, with the riyal logo after the number.
## A popup ("+50" green / "-40" red) slides down under it for _GAIN_TIME seconds. Move it with MONEY_RIGHT / MONEY_TOP.
const _GAIN_TIME := 1.8
const MONEY_RIGHT := -16.0   # x of the right edge of the money, in panel pixels (negative = left of the panel)
const MONEY_TOP := 8.0       # y of the top of the money line
const MONEY_PX := 28         # number size
var _gain_t := 0.0
var _gain_amt := 0
var _gain_head := false


func _on_money(delta: int, tag: String) -> void:
	if tag == "refund":
		_request_bake()
		return
	if delta != 0:
		_gain_t = _GAIN_TIME
		_gain_amt = delta
		_gain_head = tag == "headshot"
	_request_bake()


## Draws "<text> <logo>" with the right edge at `right_x` and the text baseline at `base_y`.
func _money_line(font: Font, right_x: float, base_y: float, txt: String, px: int, col: Color, outline: Color) -> void:
	var logo_h: float = float(px) * 0.86
	var lw: float = Wallet.icon_width(logo_h)
	var tw: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var tp := Vector2(right_x - lw - 7.0 - tw, base_y)
	_c.draw_string_outline(font, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 5, outline)
	_c.draw_string(font, tp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
	var lp := Vector2(right_x - lw, base_y - logo_h * 0.92)
	# dark halo under the logo so it stays readable on any background, then the logo itself
	for o in [Vector2(1.5, 1.5), Vector2(-1.5, 1.5), Vector2(1.5, -1.5), Vector2(-1.5, -1.5)]:
		Wallet.draw_icon(_c, lp + o, logo_h, Color(outline.r, outline.g, outline.b, outline.a * 0.7))
	Wallet.draw_icon(_c, lp, logo_h, col)


func _draw_money() -> void:
	var font: Font = UIKit.font(true)
	var bal: int = 0 if Engine.is_editor_hint() else Wallet.balance()
	var ol := Color(0, 0, 0, 0.6)
	var base := MONEY_TOP + float(MONEY_PX)
	_money_line(font, MONEY_RIGHT, base, Wallet.fmt(bal), MONEY_PX, Wallet.GREEN, ol)
	if _gain_t > 0.0:
		var k: float = 1.0 - _gain_t / _GAIN_TIME
		var a: float = clampf(_gain_t / 0.5, 0.0, 1.0)
		var loss: bool = _gain_amt < 0
		var gcol: Color = Color(1.0, 0.30, 0.28, a) if loss else (Color(1.0, 0.82, 0.25, a) if _gain_head else Color(Wallet.GREEN.r, Wallet.GREEN.g, Wallet.GREEN.b, a))
		var gtxt := ("-%d" % absi(_gain_amt)) if loss else ("+%d" % _gain_amt)
		_money_line(font, MONEY_RIGHT, base + 30.0 + 12.0 * k, gtxt, 22, gcol, Color(0, 0, 0, 0.6 * a))


func set_health(ratio: float) -> void:
	var new_ratio := clampf(ratio, 0.0, 1.0)
	if new_ratio > _ratio + 0.0005 and _red_time <= 0.0:
		_green_time = heal_hold + heal_fade
	_ratio = new_ratio
	if _ratio > _trail:
		_trail = _ratio
	_apply()


func flash_damage() -> void:
	_red_time = damage_hold + damage_fade
	_green_time = 0.0


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_blip_timer -= delta
	if _blip_timer <= 0.0:
		_blip_timer = 1.0 / 10.0   # was 30 Hz: the radar redraws (grid + lanes + routes) whenever the pose changes, so this sets the redraw rate while moving
		_update_blips()
	var animating: bool = _red_time > 0.0 or _green_time > 0.0 or absf(_trail - _ratio) > 0.0001
	if _gain_t > 0.0:
		_gain_t = maxf(0.0, _gain_t - delta)
		_request_bake()
	_red_time = maxf(0.0, _red_time - delta)
	_green_time = maxf(0.0, _green_time - delta)
	_trail = move_toward(_trail, _ratio, delta * 0.35)
	if animating or _was_animating:
		_apply() # layout / colour only while the bar is actually changing
	_was_animating = animating


func _apply() -> void:
	if _fill == null or _strip == null:
		return
	var w := _strip.size.x
	_fill.size.x = w * _ratio
	if _trail_rect != null:
		_trail_rect.size.x = w * maxf(_trail, _ratio)
	var blend := clampf(_red_time / maxf(damage_fade, 0.01), 0.0, 1.0) if _red_time > 0.0 else 0.0
	var col := normal_color.lerp(damage_color, blend)
	if _green_time > 0.0 and blend <= 0.0:
		var g := clampf(_green_time / maxf(heal_fade, 0.01), 0.0, 1.0)
		g = g * g * (3.0 - 2.0 * g) # smooth ease back to white
		col = normal_color.lerp(heal_color, g)
	_fill.color = col


func set_ammo(mag: int, reserve: int) -> void:
	ammo_mag = mag
	ammo_reserve = reserve
	_request_bake()


## Show a weapon in the band (icon + its ammo from WeaponDB). Fists have no ammo, so the numbers disappear.
func set_weapon(id: String) -> void:
	weapon_id = id
	var a: Array = WeaponDB.ammo(id)
	ammo_mag = int(a[0])
	ammo_reserve = int(a[1])
	_request_bake()


func _update_blips() -> void:
	var before: Array = _blips.duplicate()
	_blips.clear()
	if _player == null or not is_instance_valid(_player):
		_player = null
		var players := get_tree().get_nodes_in_group("player")
		if not players.is_empty():
			_player = players[0]
	if _player == null or not (_player is Node3D):
		if not before.is_empty():
			_request_bake()
		return
	var me := _player as Node3D
	var yaw_v = _player.get("_camera_yaw")
	var yaw_now: float = float(yaw_v) if yaw_v != null else 0.0
	var inv := Basis(Vector3.UP, yaw_now).inverse()
	var pose_changed: bool = not _have_pose or (Vector2(me.global_position.x, me.global_position.z) - _p_xz).length() > 0.8 or absf(angle_difference(yaw_now, _yaw)) > 0.03
	if pose_changed:
		_have_pose = true
		_p_xz = Vector2(me.global_position.x, me.global_position.z)
		_yaw = yaw_now
	var seen := {}
	var all: Array = []
	for g in RADAR_GROUPS:
		all.append_array(get_tree().get_nodes_in_group(g))
	all.append_array(get_tree().get_nodes_in_group("player"))
	var half := MAP_RECT.size * 0.5 - Vector2(6.0, 6.0)
	for n in all:
		if n == _player or seen.has(n) or not (n is Node3D) or not is_instance_valid(n):
			continue
		seen[n] = true
		var h = n.get("health")
		if h != null and h.get("is_dead") == true:
			continue
		var rel: Vector3 = inv * ((n as Node3D).global_position - me.global_position)
		var off := Vector2(rel.x, rel.z) * radar_px_per_m   # forward (-z) is up on the map
		if absf(off.x) <= half.x and absf(off.y) <= half.y:
			_blips.append(off)
	if before != _blips or pose_changed:
		_request_bake() # nothing moved: the radar is exactly the same, no need to rebuild it


## The band above the health bar: ammo | arrow + vehicle | weapon.
var car_mode := false   # driving: no ammo / arrow / weapon band (the speed is drawn by TouchControls)


func set_car_mode(on: bool) -> void:
	car_mode = on
	_request_bake()


func _paint() -> void:
	_draw_map()
	if not FpsMode.active:   # FPS team map: no money system, the balance is hidden
		_draw_money()
	if car_mode:
		return
	var band := BAND_RECT
	# no dark band any more: ammo / arrows / weapon are drawn directly on the map (like the reference)
	var font: Font = UIKit.font(true)
	var cy: float = band.position.y + band.size.y * 0.5
	# ammo: magazine in white, reserve in grey
	var has_ammo: bool = bool(WeaponDB.data(WeaponDB.index_of(weapon_id if weapon_id != "" else WeaponDB.current_id()))["ammo"])
	var mag_text: String = str(ammo_mag) if has_ammo else "-"
	if not has_ammo:
		ammo_reserve = 0
	var mag_w: float = font.get_string_size(mag_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
	var ol := Color(0, 0, 0, 0.55)
	_c.draw_string_outline(font, Vector2(band.position.x + 44.0, cy + 11.0), mag_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, 5, ol)
	_c.draw_string(font, Vector2(band.position.x + 44.0, cy + 11.0), mag_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color(1, 1, 1, 0.98))
	if has_ammo:
		_c.draw_string_outline(font, Vector2(band.position.x + 44.0 + mag_w + 8.0, cy + 9.0), ("∞" if FpsMode.active else str(ammo_reserve)), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, 4, ol)
		_c.draw_string(font, Vector2(band.position.x + 44.0 + mag_w + 8.0, cy + 9.0), ("∞" if FpsMode.active else str(ammo_reserve)), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, Color(1, 1, 1, 0.62))
	# direction arrow and vehicle
	Icons.draw(_c, "nav", Rect2(band.position.x + 160.0, cy - 15.0, 30.0, 30.0), Color(1, 1, 1, 0.92))
	Icons.draw(_c, "car", Rect2(band.position.x + 196.0, cy - 14.0, 28.0, 28.0), Color(1, 1, 1, 0.95))
	# weapon icon of the equipped weapon, fitted into a 112 x 44 box at the right end of the band
	var wid: String = weapon_id if weapon_id != "" else WeaponDB.current_id()
	var tex: Texture2D = WeaponDB.icon(wid)
	if tex != null:
		var box := Vector2(112.0, 44.0)
		var tsz := tex.get_size()
		var k := minf(box.x / tsz.x, box.y / tsz.y)
		var sz := tsz * k
		var cx: float = band.end.x - 12.0 - box.x * 0.5
		var wp := Vector2(cx - sz.x * 0.5, cy - sz.y * 0.5)
		_c.draw_texture_rect(tex, Rect2(wp + Vector2(1.5, 2.0), sz), false, Color(0, 0, 0, 0.40))   # soft shadow
		_c.draw_texture_rect(tex, Rect2(wp, sz), false, weapon_color)


## Quad between two heights whose left edge follows the slanted cut.
func _cut_poly(y0: float, y1: float) -> PackedVector2Array:
	var w := MAP_RECT.end.x
	var h := MAP_RECT.size.y
	var x0: float = lerpf(CUT_TOP_X, CUT_BOTTOM_X, y0 / h)
	var x1: float = lerpf(CUT_TOP_X, CUT_BOTTOM_X, y1 / h)
	return PackedVector2Array([Vector2(x0, y0), Vector2(w, y0), Vector2(w, y1), Vector2(x1, y1)])


## Radar: map with a soft gradient, a world-anchored street-like grid (moves and turns with you), range rings,
## north marker, your arrow with a view cone, and red dots for people nearby.
func _draw_map() -> void:
	var poly := _cut_poly(0.0, MAP_RECT.end.y)
	var c_top := map_color.lightened(0.10)
	var c_bot := map_color.darkened(0.10)
	_c.draw_polygon(poly, PackedColorArray([c_top, c_top, c_bot, c_bot]))
	var ctr := MAP_RECT.position + MAP_RECT.size * 0.5
	_draw_grid(ctr)
	_flush_segments()
	_draw_npc_routes(ctr)
	_flush_segments()
	_draw_car_lanes(ctr)
	_flush_segments()
	for r in [20.0 * radar_px_per_m, 50.0 * radar_px_per_m]:
		if r < MAP_RECT.size.y * 0.5:
			_c.draw_arc(ctr, r, 0.0, TAU, 56, map_line_color, 1.0, true)
	# view cone + your arrow
	var cone := PackedVector2Array([ctr])
	for i in 13:
		var a := deg_to_rad(-34.0 + 68.0 * float(i) / 12.0)
		cone.append(ctr + Vector2(sin(a), -cos(a)) * 58.0)
	_c.draw_colored_polygon(cone, Color(1, 1, 1, 0.11))
	for b in _blips:
		var p: Vector2 = ctr + (b as Vector2)
		_c.draw_circle(p, 6.5, Color(0, 0, 0, 0.50), true, -1.0, true)
		_c.draw_circle(p, 5.0, blip_color, true, -1.0, true)
	var arrow := PackedVector2Array([ctr + Vector2(0, -10), ctr + Vector2(7, 8), ctr + Vector2(0, 4), ctr + Vector2(-7, 8)])
	var arrow_sh := PackedVector2Array()
	for q in arrow:
		arrow_sh.append(q + Vector2(0.0, 1.8))
	_c.draw_colored_polygon(arrow_sh, Color(0, 0, 0, 0.45))
	_c.draw_colored_polygon(arrow, Color(1, 1, 1, 0.97))
	# north marker on the map edge (turns as the camera turns)
	var rel_n: Vector3 = Basis(Vector3.UP, _yaw).inverse() * Vector3(0, 0, -1)
	var dn := Vector2(rel_n.x, rel_n.z)
	if dn.length() > 0.01:
		var np: Vector2 = ctr + dn.normalized() * (MAP_RECT.size.y * 0.5 - 13.0)
		var font: Font = UIKit.font(true)
		_c.draw_string_outline(font, np + Vector2(-6.0, 6.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, 4, Color(0, 0, 0, 0.5))
		_c.draw_string(font, np + Vector2(-6.0, 6.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(1, 1, 1, 0.80))
	# border: dark outline + thin light inner line
	var outline := poly.duplicate()
	outline.append(poly[0])
	_c.draw_polyline(outline, Color(0, 0, 0, 0.30), 2.0, true)


## Screen position on the map of a world point (x, z): rotated by the camera yaw, centred on the player.
func _w2m(wx: float, wz: float, ctr: Vector2) -> Vector2:
	var rel: Vector3 = Basis(Vector3.UP, _yaw).inverse() * Vector3(wx - _p_xz.x, 0.0, wz - _p_xz.y)
	return ctr + Vector2(rel.x, rel.z) * radar_px_per_m


## World grid: thin lines every 25 m, stronger every 100 m. Each segment is clipped to the (slanted) map shape.
func _draw_grid(ctr: Vector2) -> void:
	if not _have_pose:
		return
	var reach := 100.0
	var step := 25.0
	var i0 := int(floor((_p_xz.x - reach) / step))
	var i1 := int(ceil((_p_xz.x + reach) / step))
	for i in range(i0, i1 + 1):
		var major := i % 4 == 0
		_grid_line(_w2m(float(i) * step, _p_xz.y - reach, ctr), _w2m(float(i) * step, _p_xz.y + reach, ctr), major)
	var j0 := int(floor((_p_xz.y - reach) / step))
	var j1 := int(ceil((_p_xz.y + reach) / step))
	for j in range(j0, j1 + 1):
		var major := j % 4 == 0
		_grid_line(_w2m(_p_xz.x - reach, float(j) * step, ctr), _w2m(_p_xz.x + reach, float(j) * step, ctr), major)


func _grid_line(p0: Vector2, p1: Vector2, major: bool) -> void:
	if major:
		_clipped_line(p0, p1, Color(1, 1, 1, 0.20), 2.0)
	else:
		_clipped_line(p0, p1, Color(1, 1, 1, 0.08), 1.0)


## Draws p0 -> p1 clipped to the (slanted) map shape.
var _planes: Array = []
var _seg: Dictionary = {}   # "color|width" -> [Color, float, Array of Vector2]: all segments of one style become ONE draw command


func _clipped_line(p0: Vector2, p1: Vector2, color: Color, width: float) -> void:
	if _planes.is_empty():
		var h0 := MAP_RECT.size.y
		var w0 := MAP_RECT.end.x
		# half-planes f = a*x + b*y + c >= 0: top, bottom, right, slanted left edge
		_planes = [[0.0, 1.0, 0.0], [0.0, -1.0, h0], [-1.0, 0.0, w0], [1.0, (CUT_TOP_X - CUT_BOTTOM_X) / h0, -CUT_TOP_X]]
	var t0 := 0.0
	var t1 := 1.0
	for pl in _planes:
		var f0: float = float(pl[0]) * p0.x + float(pl[1]) * p0.y + float(pl[2])
		var f1: float = float(pl[0]) * p1.x + float(pl[1]) * p1.y + float(pl[2])
		if f0 < 0.0 and f1 < 0.0:
			return
		if f0 < 0.0:
			t0 = maxf(t0, f0 / (f0 - f1))
		elif f1 < 0.0:
			t1 = minf(t1, f0 / (f0 - f1))
	if t0 >= t1:
		return
	var key := "%s|%s" % [color.to_html(true), width]
	if not _seg.has(key):
		_seg[key] = [color, width, []]
	var pts: Array = _seg[key][2]   # plain Array = shared by reference (a Packed array copy here would lose the points)
	pts.append(p0.lerp(p1, t0))
	pts.append(p0.lerp(p1, t1))


## Draws the collected segments (one draw_multiline per colour/width) and clears the buckets.
func _flush_segments() -> void:
	for key in _seg:
		var e: Array = _seg[key]
		var pts: Array = e[2]
		if not pts.is_empty():
			_c.draw_multiline(PackedVector2Array(pts), e[0], float(e[1]), false)
			pts.clear()


## The sidewalk routes of the citizens (world/npc/NpcPathData.gd): a thin blue line, only the part near the player.
const NPC_ROUTE_COLOR := Color(0.30, 0.78, 1.0, 0.60)
const NPC_ROUTE_REACH := 100.0

func _draw_npc_routes(ctr: Vector2) -> void:
	if not _have_pose or not NpcPathData.show_on_minimap:
		return
	var p_local: Vector2 = _p_xz - NpcPathData.world_offset
	for i in NpcPathData.count():
		if not NpcPathData.bounds(i).grow(NPC_ROUTE_REACH).has_point(p_local):
			continue                      # the whole route is out of reach: skip its segments
		var pts: PackedVector2Array = NpcPathData.raw_points(i)
		var n: int = pts.size()
		var segs: int = n if NpcPathData.is_closed(i) else n - 1
		for k in segs:
			var a: Vector2 = NpcPathData.to_world(pts[k])
			var b: Vector2 = NpcPathData.to_world(pts[(k + 1) % n])
			if absf(a.x - _p_xz.x) > NPC_ROUTE_REACH and absf(b.x - _p_xz.x) > NPC_ROUTE_REACH:
				continue
			if absf(a.y - _p_xz.y) > NPC_ROUTE_REACH and absf(b.y - _p_xz.y) > NPC_ROUTE_REACH:
				continue
			_clipped_line(_w2m(a.x, a.y, ctr), _w2m(b.x, b.y, ctr), NPC_ROUTE_COLOR, 2.0)


## The car lanes (world/traffic/TrafficLanes.gd): two thin orange lines per street (one per direction) and a dot at each
## junction, only the part near the player.
const CAR_LANE_COLOR := Color(1.0, 0.62, 0.18, 0.60)
const CAR_JUNCTION_COLOR := Color(1.0, 0.80, 0.30, 0.85)
const CAR_LANE_REACH := 100.0

func _draw_car_lanes(ctr: Vector2) -> void:
	if not _have_pose or not TrafficLanes.show_on_minimap:
		return
	for k in TrafficLanes.edge_count():
		var ends: Vector2i = TrafficLanes.edge_ends(k)
		for dir in 2:
			var a: int = ends.x if dir == 0 else ends.y
			var b: int = ends.y if dir == 0 else ends.x
			var lane: PackedVector2Array = TrafficLanes.lane_points(a, b)
			var w0: Vector2 = TrafficLanes.to_world(lane[0])
			var w1: Vector2 = TrafficLanes.to_world(lane[1])
			if absf(w0.x - _p_xz.x) > CAR_LANE_REACH and absf(w1.x - _p_xz.x) > CAR_LANE_REACH:
				continue
			if absf(w0.y - _p_xz.y) > CAR_LANE_REACH and absf(w1.y - _p_xz.y) > CAR_LANE_REACH:
				continue
			_clipped_line(_w2m(w0.x, w0.y, ctr), _w2m(w1.x, w1.y, ctr), CAR_LANE_COLOR, 2.0)
	for i in TrafficLanes.node_count():
		if not TrafficLanes.is_junction(i):
			continue
		var w: Vector2 = TrafficLanes.to_world(TrafficLanes.node_pos(i))
		if absf(w.x - _p_xz.x) > CAR_LANE_REACH or absf(w.y - _p_xz.y) > CAR_LANE_REACH:
			continue
		var m: Vector2 = _w2m(w.x, w.y, ctr)
		if MAP_RECT.grow(-3.0).has_point(m):
			_c.draw_rect(Rect2(m - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), CAR_JUNCTION_COLOR)
