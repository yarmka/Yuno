extends RefCounted
## أيقونات الكراج المرسومة بالكود (تُستدعى من داخل _draw لأي CanvasItem)

static func draw_icon(ci: CanvasItem, kind: String, r: Rect2, col: Color, lw: float) -> void:
	var P := func(x: float, y: float) -> Vector2:
		return r.position + Vector2(x * r.size.x, y * r.size.y)
	var ctr: Vector2 = P.call(0.5, 0.5)
	var rad := minf(r.size.x, r.size.y)
	match kind:
		"bumper":
			ci.draw_polyline(PackedVector2Array([P.call(0.04, 0.66), P.call(0.10, 0.44), P.call(0.28, 0.30), P.call(0.72, 0.30), P.call(0.90, 0.44), P.call(0.96, 0.66)]), col, lw, true)
			ci.draw_polyline(PackedVector2Array([P.call(0.04, 0.66), P.call(0.04, 0.82), P.call(0.96, 0.82), P.call(0.96, 0.66), P.call(0.04, 0.66)]), col, lw, true)
			ci.draw_line(P.call(0.28, 0.58), P.call(0.72, 0.58), col, lw)
			ci.draw_line(P.call(0.12, 0.52), P.call(0.26, 0.52), col, lw)
			ci.draw_line(P.call(0.74, 0.52), P.call(0.88, 0.52), col, lw)
		"wheel":
			ci.draw_arc(ctr, rad * 0.46, 0.0, TAU, 32, col, lw, true)
			ci.draw_arc(ctr, rad * 0.14, 0.0, TAU, 16, col, lw, true)
			for n in range(5):
				var a := TAU * n / 5.0 - PI * 0.5
				ci.draw_line(ctr + Vector2(cos(a), sin(a)) * rad * 0.18, ctr + Vector2(cos(a), sin(a)) * rad * 0.44, col, lw * 1.4)
		"light":
			ci.draw_arc(P.call(0.38, 0.5), rad * 0.30, -PI * 0.5, PI * 0.5, 16, col, lw, true)
			ci.draw_line(P.call(0.38, 0.2), P.call(0.38, 0.8), col, lw)
			for n in range(3):
				var yy := 0.28 + n * 0.22
				ci.draw_line(P.call(0.74, yy), P.call(0.96, yy), col, lw)
		"spring":
			var pts := PackedVector2Array([P.call(0.5, 0.04), P.call(0.5, 0.16)])
			for n in range(6):
				pts.append(P.call(0.28 if n % 2 == 0 else 0.72, 0.22 + n * 0.12))
			pts.append(P.call(0.5, 0.92))
			pts.append(P.call(0.5, 0.98))
			ci.draw_polyline(pts, col, lw, true)
			ci.draw_line(P.call(0.3, 0.04), P.call(0.7, 0.04), col, lw)
			ci.draw_line(P.call(0.3, 0.98), P.call(0.7, 0.98), col, lw)
		"can":
			ci.draw_polyline(PackedVector2Array([P.call(0.30, 0.38), P.call(0.30, 0.94), P.call(0.70, 0.94), P.call(0.70, 0.38), P.call(0.30, 0.38)]), col, lw, true)
			ci.draw_polyline(PackedVector2Array([P.call(0.38, 0.38), P.call(0.38, 0.24), P.call(0.62, 0.24), P.call(0.62, 0.38)]), col, lw, true)
			ci.draw_line(P.call(0.44, 0.24), P.call(0.44, 0.10), col, lw)
			ci.draw_line(P.call(0.44, 0.12), P.call(0.30, 0.12), col, lw)
			ci.draw_circle(P.call(0.16, 0.12), lw * 0.6, col)
			ci.draw_circle(P.call(0.10, 0.26), lw * 0.6, col)
		"roller":
			ci.draw_polyline(PackedVector2Array([P.call(0.12, 0.12), P.call(0.78, 0.12), P.call(0.78, 0.40), P.call(0.12, 0.40), P.call(0.12, 0.12)]), col, lw, true)
			ci.draw_polyline(PackedVector2Array([P.call(0.78, 0.26), P.call(0.92, 0.26), P.call(0.92, 0.56), P.call(0.50, 0.56), P.call(0.50, 0.70)]), col, lw, true)
			ci.draw_polyline(PackedVector2Array([P.call(0.44, 0.70), P.call(0.56, 0.70), P.call(0.56, 0.96), P.call(0.44, 0.96), P.call(0.44, 0.70)]), col, lw, true)
		"star":
			var sp := PackedVector2Array()
			for n in range(11):
				var a := -PI * 0.5 + n * PI / 5.0
				var rr := rad * (0.48 if n % 2 == 0 else 0.20)
				sp.append(ctr + Vector2(cos(a), sin(a)) * rr)
			ci.draw_polyline(sp, col, lw, true)
		"steer":
			ci.draw_arc(ctr, rad * 0.46, 0.0, TAU, 32, col, lw, true)
			ci.draw_arc(ctr, rad * 0.12, 0.0, TAU, 12, col, lw, true)
			ci.draw_line(ctr + Vector2(-rad * 0.44, 0), ctr + Vector2(-rad * 0.12, 0), col, lw)
			ci.draw_line(ctr + Vector2(rad * 0.12, 0), ctr + Vector2(rad * 0.44, 0), col, lw)
			ci.draw_line(ctr + Vector2(0, rad * 0.12), ctr + Vector2(0, rad * 0.44), col, lw)
		"kg":
			ci.draw_polyline(PackedVector2Array([P.call(0.16, 0.94), P.call(0.30, 0.34), P.call(0.70, 0.34), P.call(0.84, 0.94), P.call(0.16, 0.94)]), col, lw, true)
			ci.draw_arc(P.call(0.5, 0.26), rad * 0.16, PI, TAU, 10, col, lw, true)
		"engine":
			ci.draw_polyline(PackedVector2Array([P.call(0.16, 0.38), P.call(0.74, 0.38), P.call(0.74, 0.86), P.call(0.16, 0.86), P.call(0.16, 0.38)]), col, lw, true)
			ci.draw_polyline(PackedVector2Array([P.call(0.30, 0.38), P.call(0.30, 0.22), P.call(0.60, 0.22), P.call(0.60, 0.38)]), col, lw, true)
			ci.draw_line(P.call(0.74, 0.52), P.call(0.94, 0.52), col, lw)
			ci.draw_line(P.call(0.74, 0.72), P.call(0.94, 0.72), col, lw)
			ci.draw_line(P.call(0.02, 0.50), P.call(0.16, 0.50), col, lw)
		"gauge":
			ci.draw_arc(P.call(0.5, 0.72), rad * 0.46, PI * 1.05, PI * 1.95, 20, col, lw, true)
			ci.draw_line(P.call(0.5, 0.72), P.call(0.72, 0.42), col, lw)
			ci.draw_circle(P.call(0.5, 0.72), lw * 0.9, col)
		"carview":
			ci.draw_polyline(PackedVector2Array([P.call(0.30, 0.08), P.call(0.70, 0.08), P.call(0.78, 0.30), P.call(0.78, 0.82), P.call(0.70, 0.94), P.call(0.30, 0.94), P.call(0.22, 0.82), P.call(0.22, 0.30), P.call(0.30, 0.08)]), col, lw, true)
			ci.draw_polyline(PackedVector2Array([P.call(0.30, 0.36), P.call(0.70, 0.36), P.call(0.66, 0.60), P.call(0.34, 0.60), P.call(0.30, 0.36)]), col, lw, true)
		"carexit":
			ci.draw_polyline(PackedVector2Array([P.call(0.06, 0.62), P.call(0.14, 0.36), P.call(0.34, 0.26), P.call(0.58, 0.26), P.call(0.72, 0.40), P.call(0.72, 0.62), P.call(0.06, 0.62)]), col, lw, true)
			ci.draw_line(P.call(0.78, 0.50), P.call(0.96, 0.50), col, lw)
			ci.draw_polyline(PackedVector2Array([P.call(0.88, 0.40), P.call(0.97, 0.50), P.call(0.88, 0.60)]), col, lw, true)
		_:
			ci.draw_arc(ctr, rad * 0.4, 0.0, TAU, 16, col, lw, true)
