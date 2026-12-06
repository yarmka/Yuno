class_name SteeringModel
extends RefCounted
## Steering of the front axle: speed-sensitive lock, steering speed, counter-steer help in a slide and Ackermann geometry (the inner wheel turns more).
## Angles are radians, + = left (+X, the driver's side), like everywhere in the car code.

const LOCK_LOW := 0.82           # full lock at a standstill
const LOCK_HIGH := 0.26          # what is left at very high speed
const LOCK_SPEED := 32.0         # m/s: the lock has fallen to about half here
const LOCK_POWER := 1.4


## Largest steering angle at the speed `aspd` (m/s): a smooth fall, no cliff. At 14 m/s ~0.69 rad, 20 m/s ~0.63, 38 m/s ~0.51.
static func lock(aspd: float) -> float:
	return LOCK_HIGH + (LOCK_LOW - LOCK_HIGH) / (1.0 + pow(maxf(aspd, 0.0) / LOCK_SPEED, LOCK_POWER))


## How fast the steering moves (rad/s): slower at speed; the wheel returns to centre faster than it is turned.
static func rate(aspd: float, has_input: bool) -> float:
	var sf: float = clampf(aspd / 30.0, 0.0, 1.0)
	return lerpf(8.0, 5.5, sf) if has_input else lerpf(9.0, 6.5, sf)


## Counter-steer that holds the car when the tail slides (a touch screen cannot counter-steer fast enough). beta = body slip angle (+ = the car
## moves to its right of the nose), spd = forward speed.
static func slide_assist(beta: float, spd: float) -> float:
	if spd <= 2.0:
		return 0.0
	return clampf(-beta * 0.85, -0.32, 0.32) * smoothstep(3.0, 9.0, spd)


## Ackermann: the steering value `steer` is the angle of an imaginary centre wheel. Returns Vector2(left wheel, right wheel): the wheel on the
## inside of the turn gets the larger angle, so the four tyres roll on circles round the same centre (no scrub in a slow turn).
static func ackermann(steer: float, wheelbase: float, half_track: float) -> Vector2:
	if absf(steer) < 0.0005:
		return Vector2(steer, steer)
	var t: float = tan(absf(steer))
	var inner: float = atan(wheelbase * t / maxf(wheelbase - half_track * t, wheelbase * 0.25))
	var outer: float = atan(wheelbase * t / (wheelbase + half_track * t))
	if steer > 0.0:
		return Vector2(inner, outer)
	return Vector2(-outer, -inner)
