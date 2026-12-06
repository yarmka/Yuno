extends RefCounted
## Skull icon drawn with CanvasItem primitives (no texture). Two looks:
##   draw(ci, c, r, false)  a clean skull (normal kill)
##   draw(ci, c, r, true)   HEADSHOT: the same skull broken by a bullet at the top: a hole, red radiating cracks, a red broken edge and
##                          blood running down the forehead.
## Used by the kill feed in the chat (ChatSystem.KillIcon) and by the shooter's HUD when his bullet hits a player's head.
## ci = the CanvasItem that is drawing (call from its _draw), c = centre, r = half size in pixels, a = overall opacity.

const BONE := Color(0.95, 0.93, 0.87)
const SHADE := Color(0.74, 0.70, 0.63)
const DARK := Color(0.07, 0.06, 0.08)
const RED := Color(0.88, 0.10, 0.10)
const DEEP_RED := Color(0.55, 0.03, 0.05)


static func _a(col: Color, a: float) -> Color:
	return Color(col.r, col.g, col.b, col.a * a)


static func draw(ci: CanvasItem, c: Vector2, r: float, broken: bool, a: float = 1.0) -> void:
	var cr := c + Vector2(0.0, -0.14 * r)        # cranium centre
	var jaw := PackedVector2Array([c + Vector2(-0.44 * r, 0.26 * r), c + Vector2(0.44 * r, 0.26 * r), c + Vector2(0.36 * r, 0.90 * r), c + Vector2(-0.36 * r, 0.90 * r)])
	var jaw_o := PackedVector2Array([c + Vector2(-0.51 * r, 0.20 * r), c + Vector2(0.51 * r, 0.20 * r), c + Vector2(0.43 * r, 0.97 * r), c + Vector2(-0.43 * r, 0.97 * r)])
	if broken:
		ci.draw_circle(cr, 0.98 * r, _a(Color(RED.r, RED.g, RED.b, 0.22), a), true, -1.0, true)   # red glow behind it
	# outline (dark) then bone
	ci.draw_circle(cr, 0.79 * r, _a(DARK, a), true, -1.0, true)
	ci.draw_colored_polygon(jaw_o, _a(DARK, a))
	ci.draw_circle(cr, 0.71 * r, _a(BONE, a), true, -1.0, true)
	ci.draw_colored_polygon(jaw, _a(BONE, a))
	# soft shade on the right side + under the cheek bones
	ci.draw_arc(cr, 0.58 * r, -0.9, 0.9, 16, _a(SHADE, a), maxf(1.5, 0.16 * r), true)
	ci.draw_line(c + Vector2(0.30 * r, 0.40 * r), c + Vector2(0.34 * r, 0.86 * r), _a(SHADE, a), maxf(1.2, 0.10 * r), true)
	# eye sockets, nose, teeth
	ci.draw_circle(c + Vector2(-0.28 * r, -0.06 * r), 0.20 * r, _a(DARK, a), true, -1.0, true)
	ci.draw_circle(c + Vector2(0.28 * r, -0.06 * r), 0.20 * r, _a(DARK, a), true, -1.0, true)
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0.0, 0.10 * r), c + Vector2(-0.10 * r, 0.32 * r), c + Vector2(0.10 * r, 0.32 * r)]), _a(DARK, a))
	var tw := maxf(1.2, 0.07 * r)
	ci.draw_line(c + Vector2(-0.30 * r, 0.54 * r), c + Vector2(0.30 * r, 0.54 * r), _a(DARK, a), tw, true)
	for i in 4:
		var x := -0.18 * r + 0.12 * r * float(i)
		ci.draw_line(c + Vector2(x, 0.54 * r), c + Vector2(x, 0.88 * r), _a(DARK, a), tw, true)
	if not broken:
		return
	# ---- the bullet: hole high on the forehead, broken edge, cracks, blood ----
	var h := c + Vector2(0.12 * r, -0.64 * r)
	var chip := PackedVector2Array([
		h + Vector2(-0.30 * r, 0.02 * r), h + Vector2(-0.18 * r, -0.16 * r), h + Vector2(-0.04 * r, -0.10 * r), h + Vector2(0.08 * r, -0.24 * r),
		h + Vector2(0.20 * r, -0.10 * r), h + Vector2(0.34 * r, -0.12 * r), h + Vector2(0.28 * r, 0.08 * r), h + Vector2(0.38 * r, 0.20 * r),
		h + Vector2(0.14 * r, 0.22 * r), h + Vector2(0.02 * r, 0.34 * r), h + Vector2(-0.10 * r, 0.20 * r), h + Vector2(-0.26 * r, 0.24 * r)])
	ci.draw_colored_polygon(chip, _a(DEEP_RED, a))
	var cw := maxf(1.3, 0.075 * r)
	# cracks run out of the hole over the bone (two-segment zigzags, red)
	var cracks := [
		[Vector2(-0.30, 0.18), Vector2(-0.46, 0.30), Vector2(-0.52, 0.52)],
		[Vector2(0.34, 0.20), Vector2(0.50, 0.30), Vector2(0.56, 0.10)],
		[Vector2(-0.16, 0.30), Vector2(-0.10, 0.50), Vector2(-0.22, 0.66)],
		[Vector2(0.10, 0.32), Vector2(0.20, 0.52), Vector2(0.10, 0.70)],
		[Vector2(-0.34, -0.10), Vector2(-0.56, -0.12), Vector2(-0.66, -0.30)]]
	for cr_pts in cracks:
		var p0 := h
		for v in cr_pts:
			var p1: Vector2 = h + (v as Vector2) * r
			ci.draw_line(p0, p1, _a(RED, a), cw, true)
			p0 = p1
	ci.draw_circle(h, 0.12 * r, _a(DARK, a), true, -1.0, true)       # the hole itself
	ci.draw_arc(h, 0.12 * r, 0.0, TAU, 14, _a(RED, a), maxf(1.2, 0.05 * r), true)
	# blood running down the forehead
	var bx := h.x + 0.04 * r
	ci.draw_line(Vector2(bx, h.y + 0.12 * r), Vector2(bx, c.y - 0.20 * r), _a(RED, a), maxf(1.6, 0.09 * r), true)
	ci.draw_circle(Vector2(bx, c.y - 0.20 * r), maxf(1.6, 0.07 * r), _a(RED, a), true, -1.0, true)
	ci.draw_line(Vector2(h.x - 0.20 * r, h.y + 0.14 * r), Vector2(h.x - 0.20 * r, c.y - 0.34 * r), _a(RED, a), maxf(1.3, 0.06 * r), true)
