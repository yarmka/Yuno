class_name TyreModel
extends RefCounted
## Tyre force model shared by all four wheels of a car (vehicles/car/CarForces.gd).
##   - lateral force from a FILTERED slip angle (tyre relaxation: the force follows the slip with a short delay, so the car answers the wheel
##     smoothly instead of snapping), Pacejka-like curve: peak at ~6 deg, then a progressive fall when the tyre slides,
##   - longitudinal force from the wheel's own spin (slip ratio) with the wheel integrated implicitly (stable at 60 Hz even with a stiff tyre),
##   - grip that falls when the vertical load grows (load sensitivity: weight transfer costs total grip, which is what makes understeer /
##     oversteer depend on braking, throttle and cornering),
##   - friction ellipse for combined slip (braking while turning leaves less cornering force).
## Everything here is a pure function of its arguments: no node, no state (the car keeps the state).

const SLIP_C := 1.45               # curve shape: peak ~1.0, then ~0.8 when fully sliding
const SLIP_E := 0.25               # curvature after the peak
const LAT_STIFF := 12.0            # how hard a slow tyre kills sideways sliding (1/s x corner mass)
const LONG_STIFF := 14.0           # longitudinal tyre stiffness (1/s x corner mass)
const LOW_SPEED := 2.0             # m/s: below this the damped linear law is used (no jitter at a standstill)
const FULL_SPEED := 7.0            # m/s: from here on only the slip-angle curve
const RELAX_LEN := 0.45            # m: relaxation length of the tyre (the slip angle needs this much road to build up)
const LOAD_SENS := 0.14            # grip lost per +100 % of vertical load above the reference load
const LOAD_MIN := 0.70
const LOAD_MAX := 1.12
const SLIDE_FALL := 0.83           # share of the peak force left when the tyre slides completely
const ELLIPSE_X := 1.06            # longitudinal peak / lateral peak of the friction ellipse
const WHEEL_I_FREE := 1.8          # kg*m2: inertia of a wheel that is not driven (wheel + brake disc only)
const WHEEL_I_ENGINE := 4.0        # kg*m2: inertia of a driven wheel in the highest gear (wheel + brake disc + the driveline)
const WHEEL_I_GEARED := 8.0        # kg*m2: what the engine adds in first gear (it is seen through the gear ratio squared)


## 0.7 .. 1.12: friction multiplier of a tyre carrying `load_n` newtons when its reference (static) load is `ref_n`.
static func load_factor(load_n: float, ref_n: float) -> float:
	var r: float = load_n / maxf(ref_n, 1.0)
	return clampf(1.0 - LOAD_SENS * (r - 1.0), LOAD_MIN, LOAD_MAX)


## Slip angle (rad) of a wheel moving with the sideways speed vl and the forward speed vf (+ = the wheel moves to its right).
static func slip_angle(vl: float, vf: float) -> float:
	return atan2(vl, maxf(absf(vf), 1.0))


## Relaxation: the filtered slip angle moves towards the target by the share of RELAX_LEN the wheel rolled this tick.
static func relax(alpha: float, target: float, vf: float, dt: float) -> float:
	var k: float = clampf(absf(vf) * dt / RELAX_LEN, 0.0, 1.0)
	return alpha + (target - alpha) * k


## Sideways force (N, + = to the wheel's right... the sign already opposes the slip). `limit` = the most the tyre can give (mu x load),
## cm = the corner mass, b = the curve stiffness of the axle.
static func lateral(vl: float, vf: float, alpha: float, limit: float, cm: float, b: float) -> float:
	var lin: float = clampf(-vl * cm * LAT_STIFF, -limit, limit)
	var bx: float = b * alpha
	var curve: float = sin(SLIP_C * atan(bx - SLIP_E * (bx - atan(bx))))
	return lerpf(lin, -limit * curve, smoothstep(LOW_SPEED, FULL_SPEED, absf(vf)))


## Friction ellipse: (fx, fy) that ask for more than the tyre has are brought back onto the ellipse and lose a little more when the demand is far
## above the limit (the tyre slides: less grip than at its peak).
static func combine(fx: float, fy: float, limit: float) -> Vector2:
	if limit <= 0.0:
		return Vector2.ZERO
	var ex: float = fx / (limit * ELLIPSE_X)
	var ey: float = fy / limit
	var d: float = sqrt(ex * ex + ey * ey)
	if d <= 1.0:
		return Vector2(fx, fy)
	var s: float = lerpf(1.0, SLIDE_FALL, smoothstep(1.0, 2.2, d)) / d
	return Vector2(fx * s, fy * s)


## One step of a wheel's rotation. w0 = spin speed (rad/s), vf = ground speed along the wheel, drive_torque = N*m of the engine on this wheel,
## brake_n = brake force at the tread (N), inertia = kg*m2, radius = m, kk = longitudinal tyre stiffness (N per m/s of slip), locked = handbrake.
## Returns Vector3(w_new, force, w_free): force = the longitudinal force of the tyre on the car (before the friction limit), w_free = the spin
## the wheel would have without the road (used when the tyre saturates and the wheel is free to spin up).
static func wheel_step(w0: float, vf: float, drive_torque: float, brake_n: float, inertia: float, radius: float, kk: float, dt: float, locked: bool) -> Vector3:
	var w_free: float = w0 + dt / inertia * drive_torque
	if brake_n > 0.0:
		w_free = move_toward(w_free, 0.0, dt / inertia * brake_n * radius)
	if locked:
		return Vector3(0.0, kk * (0.0 - vf), w_free)
	var w_new: float = (w_free + dt / inertia * radius * kk * vf) / (1.0 + dt * radius * radius * kk / inertia)
	return Vector3(w_new, kk * (w_new * radius - vf), w_free)


## After the friction limit cut the longitudinal force to f_real, the wheel is no longer held to the road speed: its spin follows the torque balance.
static func saturated_spin(w_free: float, f_real: float, inertia: float, radius: float, dt: float) -> float:
	return w_free - dt / inertia * radius * f_real
