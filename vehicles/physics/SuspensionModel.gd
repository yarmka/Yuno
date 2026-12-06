class_name SuspensionModel
extends RefCounted
## Spring / damper / bump stop / anti-roll bar of ONE corner (vehicles/car/CarForces.gd), as pure functions.
## The damper is DIGRESSIVE like a real sports damper: stiff at low piston speed (body control: roll, pitch, settling) and softer above a
## knee (a sharp edge or a pothole is swallowed instead of being thrown into the body). Units: N, m, m/s.

const KNEE_BUMP := 0.20          # m/s: piston speed where the compression valve opens
const KNEE_REBOUND := 0.15       # m/s: the same for rebound (extension)
const HI_BUMP := 0.50            # share of the low-speed rate left above the knee (compression)
const HI_REBOUND := 0.70         # ... (rebound: stays harder, the body must not float after a bump)
const STOP_FROM := 0.86          # share of the travel where the progressive bump stop starts
const STOP_GAIN := 3.5           # extra spring rate (x k) inside the bump stop


## Damper contribution to the vertical load (N). vs = vertical speed of the body at the contact (+ = the body moves up = the spring extends).
static func damper_load(vs: float, c_bump: float, c_rebound: float) -> float:
	if vs < 0.0:
		var v: float = -vs
		var lo: float = minf(v, KNEE_BUMP)
		return c_bump * (lo + HI_BUMP * (v - lo))
	var lo2: float = minf(vs, KNEE_REBOUND)
	return -c_rebound * (lo2 + HI_REBOUND * (vs - lo2))


## Vertical load (N) of the corner without the anti-roll bar: spring + damper + bump stop. x = spring compression (m), travel = free spring length (m).
static func wheel_load(x: float, vs: float, k: float, c_bump: float, c_rebound: float, travel: float) -> float:
	var f: float = k * x + damper_load(vs, c_bump, c_rebound)
	var stop_from: float = travel * STOP_FROM
	if x > stop_from:
		f += (x - stop_from) * k * STOP_GAIN
	return f


## Anti-roll bar: the corner is pushed by the difference of the compression of its axle (x_other = 0 when the other wheel is in the air).
static func arb_load(rate: float, x: float, x_other: float) -> float:
	return rate * (x - x_other)


## Static compression of one spring under the car's own weight (m): sets the ride height.
static func rest_compression(corner_mass: float, k: float) -> float:
	return corner_mass * 9.8 / maxf(k, 1.0)
