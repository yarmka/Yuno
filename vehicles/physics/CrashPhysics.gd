class_name CrashPhysics
extends RefCounted
## Car crash physics (cars section 1 + 2). One shared, deterministic impulse model for every car-vs-car / car-vs-wall hit:
##   - the contact comes from the real footprints (oriented boxes): normal, depth and contact POINT (not centre-to-centre),
##   - an impulse-based exchange with both masses, both yaw inertias, restitution and friction (off-centre hit = spin),
##   - a rollover test from physics (impulse height, centre-of-mass height, track width): no random numbers anywhere,
##   - a wall hit that slides along the wall (glancing) instead of stopping dead.
## Everything is planar: Vector2(x, z) in world metres, yaw rate w in rad/s about +Y (heading + = turning left, same as the cars).
## A "state" is a Dictionary {c: Vector2 centre, m: kg (<= 0 = immovable), I: kg*m2 about Y, v: Vector2, w: float}.
## A "box" is {c: Vector2, u: Vector2, v: Vector2 (unit axes), hu: float, hv: float (half sizes along u / v)}.
## Kinematic cars (TrafficCar, PoliceVehicle) offer: crash_boxes() -> Array, crash_state() -> Dictionary,
## crash_apply(v: Vector2, w: float, dv: Vector2, hit_h: float).

const G := 9.8
const E_FIRST := 0.28          # restitution of a fresh car-to-car hit (0 = stick together, 1 = perfect bounce)
const MU_CAR := 0.35           # friction between two car bodies
const E_WALL := 0.15           # restitution against a wall
const MU_WALL := 0.35          # friction against a wall (a glancing hit keeps most of its speed along the wall)
const CONTACT_MARGIN := 0.06   # m: touching = closer than this (the cars' push sensors are this much bigger than their bodies)
const MIN_CLOSING := 0.02      # m/s: a slower approach at the contact point is no hit
const HIT_HEIGHT := 0.5        # m: height of a bumper / door hit above the road (the lever of the rollover test)


static func inertia(mass: float, length: float, width: float) -> float:
	return mass * (length * length + width * width) / 12.0


## y torque of the force f applied at lever r (both planar).
static func cross(r: Vector2, f: Vector2) -> float:
	return r.y * f.x - r.x * f.y


## Velocity of a point at lever r on a body turning with yaw rate w.
static func spin_vel(w: float, r: Vector2) -> Vector2:
	return Vector2(w * r.y, -w * r.x)


static func make_box(c: Vector2, u: Vector2, v: Vector2, hu: float, hv: float) -> Dictionary:
	return {"c": c, "u": u, "v": v, "hu": hu, "hv": hv}


static func make_state(c: Vector2, mass: float, inert: float, vel: Vector2, w: float) -> Dictionary:
	return {"c": c, "m": mass, "I": inert, "v": vel, "w": w}


static func _extent(b: Dictionary, ax: Vector2) -> float:
	return float(b["hu"]) * absf((b["u"] as Vector2).dot(ax)) + float(b["hv"]) * absf((b["v"] as Vector2).dot(ax))


static func _verts(b: Dictionary) -> Array[Vector2]:
	var c: Vector2 = b["c"]
	var du: Vector2 = (b["u"] as Vector2) * float(b["hu"])
	var dv: Vector2 = (b["v"] as Vector2) * float(b["hv"])
	return [c + du + dv, c + du - dv, c - du + dv, c - du - dv]


## Separating-axis test of two oriented boxes. {} = apart; else {n: unit normal pointing from a to b, depth: m, p: contact point}.
static func box_contact(a: Dictionary, b: Dictionary, margin: float = 0.0) -> Dictionary:
	var d: Vector2 = (b["c"] as Vector2) - (a["c"] as Vector2)
	var axes: Array[Vector2] = [a["u"], a["v"], b["u"], b["v"]]
	var best: float = INF
	var bn := Vector2.ZERO
	var ref_a: bool = true
	for k in 4:
		var ax: Vector2 = axes[k]
		var dist: float = d.dot(ax)
		var ov: float = _extent(a, ax) + _extent(b, ax) + margin - absf(dist)
		if ov <= 0.0:
			return {}
		if ov < best:
			best = ov
			bn = ax if dist >= 0.0 else -ax
			ref_a = k < 2
	# contact point: the deepest corners of the incident box (the one that does not own the separating axis)
	var inc: Array[Vector2] = _verts(b if ref_a else a)
	var lo: float = INF
	for p in inc:
		lo = minf(lo, p.dot(bn) if ref_a else -p.dot(bn))
	var sum := Vector2.ZERO
	var cnt: int = 0
	for p in inc:
		var pd: float = p.dot(bn) if ref_a else -p.dot(bn)
		if pd <= lo + 0.2:
			sum += p
			cnt += 1
	var pt: Vector2 = sum / float(maxi(cnt, 1))
	pt -= bn * (best * 0.5) if ref_a else -bn * (best * 0.5)
	return {"n": bn, "depth": best, "p": pt}


## Deepest contact between two sets of boxes ({} = none).
static func boxes_contact(la: Array, lb: Array, margin: float = 0.0) -> Dictionary:
	var best: Dictionary = {}
	for a in la:
		for b in lb:
			var ct: Dictionary = box_contact(a, b, margin)
			if not ct.is_empty() and (best.is_empty() or float(ct["depth"]) > float(best["depth"])):
				best = ct
	return best


## Impulse exchange at contact point p, normal n pointing from a to b. Changes a and b IN PLACE (v, w) and returns
## {vn: closing speed at the contact (negative = approaching), j: normal impulse, jt: friction impulse}. {vn: 0, j: 0} = no impulse.
static func impulse(a: Dictionary, b: Dictionary, p: Vector2, n: Vector2, e: float, mu: float) -> Dictionary:
	var ma: float = float(a["m"])
	var mb: float = float(b["m"])
	var ima: float = 1.0 / ma if ma > 0.0 else 0.0
	var imb: float = 1.0 / mb if mb > 0.0 else 0.0
	var iia: float = 1.0 / float(a["I"]) if ma > 0.0 and float(a["I"]) > 0.0 else 0.0
	var iib: float = 1.0 / float(b["I"]) if mb > 0.0 and float(b["I"]) > 0.0 else 0.0
	var ra: Vector2 = p - (a["c"] as Vector2)
	var rb: Vector2 = p - (b["c"] as Vector2)
	var va: Vector2 = (a["v"] as Vector2) + spin_vel(float(a["w"]), ra)
	var vb: Vector2 = (b["v"] as Vector2) + spin_vel(float(b["w"]), rb)
	var vn: float = (vb - va).dot(n)
	if vn >= -MIN_CLOSING:
		return {"vn": 0.0, "j": 0.0, "jt": 0.0}
	var rna: float = cross(ra, n)
	var rnb: float = cross(rb, n)
	var k: float = ima + imb + rna * rna * iia + rnb * rnb * iib
	if k <= 0.0:
		return {"vn": 0.0, "j": 0.0, "jt": 0.0}
	var j: float = -(1.0 + e) * vn / k
	a["v"] = (a["v"] as Vector2) - n * (j * ima)
	a["w"] = float(a["w"]) - rna * j * iia
	b["v"] = (b["v"] as Vector2) + n * (j * imb)
	b["w"] = float(b["w"]) + rnb * j * iib
	# friction along the contact surface (Coulomb: never more than mu * the normal impulse)
	va = (a["v"] as Vector2) + spin_vel(float(a["w"]), ra)
	vb = (b["v"] as Vector2) + spin_vel(float(b["w"]), rb)
	var t := Vector2(-n.y, n.x)
	var vt: float = (vb - va).dot(t)
	var rta: float = cross(ra, t)
	var rtb: float = cross(rb, t)
	var kt: float = ima + imb + rta * rta * iia + rtb * rtb * iib
	var jt: float = 0.0
	if kt > 0.0:
		jt = clampf(-vt / kt, -mu * j, mu * j)
		a["v"] = (a["v"] as Vector2) - t * (jt * ima)
		a["w"] = float(a["w"]) - rta * jt * iia
		b["v"] = (b["v"] as Vector2) + t * (jt * imb)
		b["w"] = float(b["w"]) + rtb * jt * iib
	return {"vn": vn, "j": j, "jt": jt}


## A car hits a wall. `car` is changed in place. wall_n = the wall's normal pointing OUT of the wall (towards the car), p = contact point.
## Head-on: the normal speed is (almost) lost. Glancing: the speed along the wall survives (only friction takes some) and the off-centre
## contact turns the car along the wall. Returns the closing speed along the normal (m/s, 0 = no hit).
static func wall_hit(car: Dictionary, p: Vector2, wall_n: Vector2) -> float:
	var wall := make_state(p, 0.0, 0.0, Vector2.ZERO, 0.0)
	var r: Dictionary = impulse(car, wall, p, -wall_n, E_WALL, MU_WALL)
	return -float(r["vn"])


## Rollover test (energy per unit mass, so the mass cancels). The impulse's speed change dv (m/s, sideways for roll / lengthways for
## pitch) at height hit_h spins the car about the far wheel line; it tips over when that spin lifts the centre of mass (height h_cg)
## over the wheel line (half_track = half the track for roll, half the wheelbase for pitch). i_per_m = (w^2 + h^2) / 12 of the body.
## Result < 1 = stays on its wheels (it only rocks on its suspension), >= 1 = tips onto its side, >= TIP_ROOF = onto its roof.
const TIP_ROOF := 2.2

static func tip_ratio(dv: float, hit_h: float, h_cg: float, half_track: float, i_per_m: float) -> float:
	var reach: float = sqrt(half_track * half_track + h_cg * h_cg)   # centre of mass -> wheel line
	var i_edge: float = i_per_m + reach * reach                       # about the wheel line, per unit mass
	var h: float = maxf(hit_h, 0.15)
	var w0: float = dv * h / i_edge
	var e0: float = 0.5 * i_edge * w0 * w0
	var ec: float = G * maxf(reach - h_cg, 0.02)
	return e0 / ec


# ───────────── the player's RigidBody3D car vs a kinematic car ─────────────

## Footprint of a car chassis (RigidBody3D with the "body_box" meta that CarCollision sets).
static func rb_box(rb: RigidBody3D) -> Dictionary:
	var xf: Transform3D = rb.global_transform
	var bb: AABB = rb.get_meta("body_box") if rb.has_meta("body_box") else AABB(Vector3(-0.9, 0.3, -2.2), Vector3(1.8, 1.2, 4.4))
	var c3: Vector3 = xf * bb.get_center()
	var u := Vector2(xf.basis.x.x, xf.basis.x.z)
	var v := Vector2(xf.basis.z.x, xf.basis.z.z)
	u = u.normalized() if u.length_squared() > 0.0001 else Vector2(1.0, 0.0)
	v = v.normalized() if v.length_squared() > 0.0001 else Vector2(0.0, 1.0)
	return make_box(Vector2(c3.x, c3.z), u, v, bb.size.x * 0.5, bb.size.z * 0.5)


## The car's body as a state. v = its planar velocity BEFORE the engine's contact solver touched it (the best of the last two frames
## towards the contact normal n), so the exchange is computed from the real approach speed.
static func rb_state(rb: RigidBody3D, n: Vector2) -> Dictionary:
	var box: Dictionary = rb_box(rb)
	var lv: Vector3 = rb.get_meta("net_vel") if (rb.freeze and rb.has_meta("net_vel")) else rb.linear_velocity
	var v := Vector2(lv.x, lv.z)
	if not rb.freeze:
		for key in ["v_cur", "v_prev"]:
			if rb.has_meta(key):
				var hv: Vector3 = rb.get_meta(key)
				var h2 := Vector2(hv.x, hv.z)
				if h2.dot(n) > v.dot(n):
					v = h2
	var m: float = maxf(rb.mass, 1.0)
	var inert: float = inertia(m, float(box["hv"]) * 2.0, float(box["hu"]) * 2.0)
	var w: float = 0.0 if rb.freeze else rb.angular_velocity.y
	return make_state(box["c"], m, inert, v, w)


## The player's (or a remote player's frozen) car `rb` against the kinematic car `kin`. Applies the exchange to both and returns
## {n: Vector3 rb -> kin, p: Vector3 contact point, closing: m/s, j: impulse} or {} when they do not touch / are separating.
## `fresh` = the first physics frame of this contact (the bounce); later frames only keep the two from sinking into each other.
static func _rb_vs_body_legacy(rb: RigidBody3D, kin: Node3D, fresh: bool) -> Dictionary:
	var ct: Dictionary = boxes_contact([rb_box(rb)], kin.call("crash_boxes"), CONTACT_MARGIN)
	if ct.is_empty():
		return {}
	var n: Vector2 = ct["n"]
	var p: Vector2 = ct["p"]
	var a: Dictionary = rb_state(rb, n)
	var b: Dictionary = kin.call("crash_state")
	var a_v0: Vector2 = a["v"]
	var b_v0: Vector2 = b["v"]
	var e: float = (E_FIRST if fresh else 0.0) * float(rb.get_meta("crumple_e", 1.0))   # a dented car bounces less (CarDamage)
	var res: Dictionary = impulse(a, b, p, n, e, MU_CAR)
	if float(res["j"]) <= 0.0:
		return {}
	var j: float = float(res["j"])
	var jt: float = float(res["jt"])
	var tdir := Vector2(-n.y, n.x)
	if not rb.freeze:
		# undo what the engine's solver did this frame (it took the speed into the other car), then give the real impulse at the real
		# contact point: the car slows, spins and (hit high on the side) rolls like a real one
		var lv: Vector3 = rb.linear_velocity
		rb.linear_velocity = Vector3(a_v0.x, lv.y, a_v0.y)
		var imp2: Vector2 = -n * j - tdir * jt
		var org: Vector3 = rb.global_position
		rb.apply_impulse(Vector3(imp2.x, 0.0, imp2.y), Vector3(p.x - org.x, HIT_HEIGHT - 0.1, p.y - org.z))
	var dvb: Vector2 = (b["v"] as Vector2) - b_v0
	kin.call("crash_apply", b["v"], float(b["w"]), dvb, HIT_HEIGHT)
	if fresh and not rb.freeze:
		# the real closing speed of a hit on the LOCAL player's car, for the camera shake and the loss of control (CarDriving): read once per hit
		rb.set_meta("hit_closing", -float(res["vn"]))
		rb.set_meta("hit_dir", Vector3(-n.x, 0.0, -n.y))   # the direction the other car pushed this one
		rb.set_meta("hit_f", Engine.get_physics_frames())
	return {"n": Vector3(n.x, 0.0, n.y), "p": Vector3(p.x, 0.0, p.y), "closing": -float(res["vn"]), "j": j}


# ───────────── v2: the driven car (RigidBody3D) vs a kinematic car, solved on the REAL collision shapes in 3D ─────────────
## Why: a kinematic body has infinite mass for the engine, so the engine alone made every car hit feel like a wall. CarDriving now tells the
## engine to IGNORE the pair (collision exception, meta "kin_solver") and THIS solver does the whole job once per physics frame:
##   - contact from the real hulls (PhysicsDirectSpaceState3D.collide_shape): normal, depth and the contact point with its true height,
##   - one sequential impulse (normal + Coulomb friction) with both masses and both inertias (full 3D tensor for the driven car, yaw for the
##     kinematic one): the heavier car loses less speed, a hit at the corner spins, a high / side hit rolls the car through the real lever arm,
##   - restitution falls with the closing speed (hard hits are plastic: the cars crumple instead of bouncing like rubber),
##   - penetration is removed softly (the kinematic car is moved out, the rest is a small separating bias), never a teleport of the player,
##   - the real pre-hit velocity is still on the body (the engine never touched it), so there is no "undo what the solver did" step.
const SOLVER_BETA := 0.12        # share of the remaining overlap removed per frame as separating speed
const SOLVER_MAX_BIAS := 1.2     # m/s: the most the overlap bias may add
const SOLVER_SLOP := 0.04        # m: overlap below this is ignored (query margin + shell)
const SOLVER_MARGIN := 0.03      # m: the shape query reports contact this far BEFORE the hulls really touch
const SOLVER_PUSH_OUT := 0.85    # share of the overlap the kinematic car is moved out of the player's car per frame
const SOLVER_MAX_SHIFT := 0.8    # m: the most a kinematic car is moved out in one frame
const E_PLASTIC_SPEED := 22.0    # m/s closing speed at which the bounce is only 25 % of E_FIRST


static func _in_boxes(p: Vector3, boxes: Array, pad: float) -> bool:
	var q := Vector2(p.x, p.z)
	for b in boxes:
		var d: Vector2 = q - (b["c"] as Vector2)
		if absf(d.dot(b["u"] as Vector2)) <= float(b["hu"]) + pad and absf(d.dot(b["v"] as Vector2)) <= float(b["hv"]) + pad:
			return true
	return false


## Real-shape contact between the chassis and the kinematic car: {n: unit, from chassis to kin, p: contact point, depth: m} or {}.
static func _shape_contact(rb: RigidBody3D, kin: Node3D, kin_boxes: Array) -> Dictionary:
	var world := rb.get_world_3d()
	if world == null:
		return {}
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	if space == null:
		return {}
	var q := PhysicsShapeQueryParameters3D.new()
	q.collision_mask = 1
	q.exclude = [rb.get_rid()]
	q.margin = SOLVER_MARGIN
	q.collide_with_bodies = true
	q.collide_with_areas = false
	var xf: Transform3D = rb.global_transform
	var to_kin: Vector3 = (kin.global_position + Vector3.UP * 0.7) - (xf * rb.center_of_mass)
	var sum_p := Vector3.ZERO
	var sum_n := Vector3.ZERO
	var sum_w := 0.0
	var best := 0.0
	for ch in rb.get_children():
		var cs := ch as CollisionShape3D
		if cs == null or cs.disabled or cs.shape == null:
			continue
		q.shape_rid = cs.shape.get_rid()
		q.transform = cs.global_transform
		var pts: Array = space.collide_shape(q, 8)
		var i := 0
		while i + 1 < pts.size():
			var pa: Vector3 = pts[i]
			var pb: Vector3 = pts[i + 1]
			i += 2
			if not _in_boxes(pb, kin_boxes, 0.3):
				continue   # a wall, the road or another car: not this pair
			var d: Vector3 = pa - pb
			var dep: float = d.length()
			if dep < 0.0005:
				continue
			var n: Vector3 = d / dep
			if n.dot(to_kin) < 0.0:
				n = -n
			sum_p += (pa + pb) * 0.5 * dep
			sum_n += n * dep
			sum_w += dep
			best = maxf(best, dep)
	if sum_w <= 0.0 or sum_n.length_squared() < 1e-8:
		return {}
	return {"n": sum_n.normalized(), "p": sum_p / sum_w, "depth": best}


static func _cross2(r: Vector3, f: Vector3) -> float:
	return r.z * f.x - r.x * f.z   # yaw torque of the planar force f at the planar lever r


## The driven car `rb` against the kinematic car `kin` (TrafficCar / PoliceVehicle). Applies the exchange to both and returns
## {n: Vector3 rb -> kin (horizontal), p: contact point, closing: m/s, j: impulse} or {} (no contact / only separating).
static func rb_vs_body(rb: RigidBody3D, kin: Node3D, fresh: bool) -> Dictionary:
	if rb.freeze or not bool(rb.get_meta("kin_solver", false)):
		return _rb_vs_body_legacy(rb, kin, fresh)   # a remote / parked body: the engine still solves that pair, keep the old correction
	var kin_boxes: Array = kin.call("crash_boxes")
	if boxes_contact([rb_box(rb)], kin_boxes, 0.35).is_empty():
		return {}
	var ct: Dictionary = _shape_contact(rb, kin, kin_boxes)
	if ct.is_empty():
		return {}
	var n3: Vector3 = ct["n"]
	var pt: Vector3 = ct["p"]
	var depth: float = float(ct["depth"])
	var on_top: bool = absf(n3.y) >= 0.6   # the car stands / lands on the other one: it is a floor for it, not a body to shove
	var nn: Vector3 = n3 if on_top else Vector3(n3.x, 0.0, n3.z).normalized()
	var kst: Dictionary = kin.call("crash_state")
	var m_a: float = maxf(rb.mass, 1.0)
	var m_b: float = float(kst["m"])
	var im_b: float = 0.0 if on_top or m_b <= 0.0 else 1.0 / m_b
	var ii_b: float = 0.0 if on_top or float(kst["I"]) <= 0.0 else 1.0 / float(kst["I"])
	var xf: Transform3D = rb.global_transform
	var bb: AABB = rb.get_meta("body_box") if rb.has_meta("body_box") else AABB(Vector3(-0.9, 0.3, -2.2), Vector3(1.8, 1.2, 4.4))
	var sz: Vector3 = bb.size
	var rot: Basis = xf.basis.orthonormalized()
	var iinv: Basis = rot * Basis.from_scale(Vector3(12.0 / (m_a * (sz.y * sz.y + sz.z * sz.z)), 12.0 / (m_a * (sz.x * sz.x + sz.z * sz.z)), 12.0 / (m_a * (sz.x * sz.x + sz.y * sz.y)))) * rot.transposed()
	var com: Vector3 = xf * rb.center_of_mass
	var ra: Vector3 = pt - com
	var kc: Vector2 = kst["c"]
	var rbv := Vector3(pt.x - kc.x, 0.0, pt.z - kc.y)
	var va: Vector3 = rb.linear_velocity
	var wa: Vector3 = rb.angular_velocity
	var vb2: Vector2 = kst["v"]
	var vb := Vector3(vb2.x, 0.0, vb2.y)
	var wb: float = float(kst["w"])
	var vpa: Vector3 = va + wa.cross(ra)
	var vpb: Vector3 = vb + Vector3(wb * rbv.z, 0.0, -wb * rbv.x)
	var vn: float = (vpb - vpa).dot(nn)
	var closing: float = maxf(-vn, 0.0)
	var ran: Vector3 = ra.cross(nn)
	var kn: float = 1.0 / m_a + im_b + nn.dot((iinv * ran).cross(ra))
	if not on_top:
		var rbn: float = _cross2(rbv, nn)
		kn += rbn * rbn * ii_b
	if kn <= 0.0:
		return {}
	var e: float = 0.0
	if fresh and closing > MIN_CLOSING:
		e = E_FIRST * clampf(1.0 - closing / E_PLASTIC_SPEED, 0.25, 1.0) * float(rb.get_meta("crumple_e", 1.0))
	var dt: float = 1.0 / float(maxi(Engine.physics_ticks_per_second, 1))
	var bias: float = minf(SOLVER_BETA * maxf(depth - SOLVER_SLOP, 0.0) / dt, SOLVER_MAX_BIAS)
	var j: float = (maxf(e * closing, 0.0) + bias - vn) / kn
	if j <= 0.0:
		return {}
	var jv: Vector3 = nn * j   # impulse ON the kinematic car (the driven car gets the opposite one)
	# Coulomb friction along the contact (horizontal), from the velocities after the normal impulse
	var jt: float = 0.0
	var tdir := Vector3.ZERO
	if not on_top:
		var va2: Vector3 = va - jv / m_a
		var wa2: Vector3 = wa - iinv * ra.cross(jv)
		var vb_2: Vector3 = vb + jv * im_b
		var wb2: float = wb + _cross2(rbv, jv) * ii_b
		var vrel: Vector3 = (vb_2 + Vector3(wb2 * rbv.z, 0.0, -wb2 * rbv.x)) - (va2 + wa2.cross(ra))
		vrel.y = 0.0
		vrel -= nn * vrel.dot(nn)
		var tl: float = vrel.length()
		if tl > 0.01:
			tdir = vrel / tl
			var kt: float = 1.0 / m_a + im_b + tdir.dot((iinv * ra.cross(tdir)).cross(ra))
			var rbt: float = _cross2(rbv, tdir)
			kt += rbt * rbt * ii_b
			if kt > 0.0:
				jt = minf(tl / kt, MU_CAR * j)
	var j_on_b: Vector3 = jv - tdir * jt
	# the driven car (full 3D: the lever arm is the real contact height above its centre of mass -> pitch / roll come out of the physics)
	var org: Vector3 = rb.global_position
	rb.apply_impulse(-j_on_b, pt - org)
	# the kinematic car (planar speed + yaw rate; it rocks / tips by its own rule, see crash_apply)
	var b_v0: Vector2 = vb2
	var nv := Vector2(vb2.x + j_on_b.x * im_b, vb2.y + j_on_b.z * im_b)
	var nw: float = wb + _cross2(rbv, j_on_b) * ii_b
	if not on_top:
		var hit_h: float = clampf(pt.y - kin.global_position.y, 0.15, 1.4)
		kin.call("crash_apply", nv, nw, nv - b_v0, hit_h)
		var depth_out: float = depth - SOLVER_SLOP
		if depth_out > 0.0:
			var shift: Vector3 = nn * minf(depth_out * SOLVER_PUSH_OUT, SOLVER_MAX_SHIFT)
			var kp: Vector3 = kin.get("pos")
			kin.set("pos", kp + shift)
			kin.global_position = Vector3(kp.x + shift.x, kin.global_position.y, kp.z + shift.z)
	var dv_a: float = j_on_b.length() / m_a   # the speed this hit took from / gave to the driven car
	var cdm: Variant = rb.get_meta("car_damage", null)
	if cdm != null and is_instance_valid(cdm) and cdm.has_method("solver_crash") and j > 0.0:
		cdm.call("solver_crash", pt, (-j_on_b).normalized(), dv_a)
	if fresh:
		rb.set_meta("hit_closing", closing)   # camera shake and the loss of control (CarDriving)
		rb.set_meta("hit_dir", Vector3(-nn.x, 0.0, -nn.z))
		rb.set_meta("hit_f", Engine.get_physics_frames())
	return {"n": Vector3(nn.x, 0.0, nn.z), "p": pt, "closing": closing, "j": j}


## Two kinematic cars (a shoved traffic car runs into another car / a police car). Both are changed. Same result as rb_vs_body.
static func body_vs_body(a_body: Node3D, b_body: Node3D, fresh: bool) -> Dictionary:
	var ct: Dictionary = boxes_contact(a_body.call("crash_boxes"), b_body.call("crash_boxes"), CONTACT_MARGIN)
	if ct.is_empty():
		return {}
	var n: Vector2 = ct["n"]
	var p: Vector2 = ct["p"]
	var a: Dictionary = a_body.call("crash_state")
	var b: Dictionary = b_body.call("crash_state")
	var a_v0: Vector2 = a["v"]
	var b_v0: Vector2 = b["v"]
	var res: Dictionary = impulse(a, b, p, n, E_FIRST if fresh else 0.0, MU_CAR)
	if float(res["j"]) <= 0.0:
		return {}
	a_body.call("crash_apply", a["v"], float(a["w"]), (a["v"] as Vector2) - a_v0, HIT_HEIGHT)
	b_body.call("crash_apply", b["v"], float(b["w"]), (b["v"] as Vector2) - b_v0, HIT_HEIGHT)
	return {"n": Vector3(n.x, 0.0, n.y), "p": Vector3(p.x, 0.0, p.y), "closing": -float(res["vn"]), "j": float(res["j"])}


## ONLINE: two player cars. `a` = the car of THIS device (a free body), `b` = the other player's car as it is drawn here (frozen, speed from
## "net_vel": it is never touched by the hit, its owner's device applies the result to the real car, see apply_remote_hit).
## `resolver` = this device decides this pair: it applies the exchange to `a` and returns what `b` got (dv_b: planar speed change of b's centre,
## w_b: its new yaw rate, p: contact point, closing) so the other device can apply it. The other side only takes back what the engine's solver
## did to `a` and waits for that result, so a hit is never counted twice.
static func rb_vs_rb(a: RigidBody3D, b: RigidBody3D, fresh: bool, resolver: bool) -> Dictionary:
	var ct: Dictionary = boxes_contact([rb_box(a)], [rb_box(b)], CONTACT_MARGIN)
	if ct.is_empty():
		return {}
	var n: Vector2 = ct["n"]
	var p: Vector2 = ct["p"]
	var sa: Dictionary = rb_state(a, n)
	var sb: Dictionary = rb_state(b, n)
	var a_v0: Vector2 = sa["v"]
	var b_v0: Vector2 = sb["v"]
	var e: float = (E_FIRST if fresh else 0.0) * minf(float(a.get_meta("crumple_e", 1.0)), float(b.get_meta("crumple_e", 1.0)))
	var res: Dictionary = impulse(sa, sb, p, n, e, MU_CAR)
	if float(res["j"]) <= 0.0:
		return {}
	var lv: Vector3 = a.linear_velocity
	if not a.freeze:
		a.linear_velocity = Vector3(a_v0.x, lv.y, a_v0.y)   # undo the solver (it treated the other car as a wall)
		if resolver:
			var j: float = float(res["j"])
			var tdir := Vector2(-n.y, n.x)
			var imp2: Vector2 = -n * j - tdir * float(res["jt"])
			var org: Vector3 = a.global_position
			a.apply_impulse(Vector3(imp2.x, 0.0, imp2.y), Vector3(p.x - org.x, HIT_HEIGHT - 0.1, p.y - org.z))
			if fresh:
				a.set_meta("hit_closing", -float(res["vn"]))
				a.set_meta("hit_dir", Vector3(-n.x, 0.0, -n.y))
				a.set_meta("hit_f", Engine.get_physics_frames())
	return {"resolver": resolver, "closing": -float(res["vn"]), "p": p, "dv_b": (sb["v"] as Vector2) - b_v0, "w_b": float(sb["w"])}


## The result of a hit decided on another device arrives for THIS device's car `rb`: its speed change, yaw rate change and the roll push of a
## high hit (like rb_vs_body does for a traffic car). The hit is also written as "hit_*" so the camera shake / loss of control react to it.
static func apply_remote_hit(rb: RigidBody3D, dv: Vector2, dw: float, p: Vector2, closing: float) -> void:
	if rb == null or rb.freeze:
		return
	var j3 := Vector3(dv.x, 0.0, dv.y) * rb.mass
	rb.linear_velocity += Vector3(dv.x, 0.0, dv.y)
	rb.angular_velocity.y += dw
	rb.apply_torque_impulse(Vector3(0.0, HIT_HEIGHT - 0.1, 0.0).cross(j3))
	rb.set_meta("hit_closing", closing)
	rb.set_meta("hit_dir", Vector3(dv.x, 0.0, dv.y).normalized())
	rb.set_meta("hit_p", Vector3(p.x, 0.0, p.y))
	rb.set_meta("hit_f", Engine.get_physics_frames())
