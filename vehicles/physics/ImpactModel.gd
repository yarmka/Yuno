class_name ImpactModel
extends RefCounted
## Shared rules of a crash: how hard a hit was, how much it bounces, how much energy the body takes, and the safety limits that keep a wreck
## from exploding numerically (the cause of the "vibrating / shooting" bodies after a big hit). Pure functions.

const BODY_MAX_SPIN := 16.0      # rad/s: no car spins faster than this (a real car cannot either)
const BODY_MAX_SPEED := 120.0    # m/s
const ABSORB_SHARE := 0.4        # share of 1/2 m dv^2... of m dv^2 the body absorbs in a hit (the rest is the bounce)
const PLASTIC_FROM := 3.0        # m/s of closing speed where a wall starts to keep the car instead of throwing it back
const PLASTIC_TO := 12.0
const WALL_KEEP := 0.65          # share of the rebound a hard wall hit removes


## Closing speed of a wall hit read from the horizontal speed change dv of one physics step.
static func closing_from_dv(dv: float, e_wall: float) -> float:
	return dv / (1.0 + e_wall)


## Share of the rebound that a wall hit of this closing speed removes (a real car is plastic: the body crumples and keeps the energy).
static func rebound_cut(closing: float) -> float:
	return WALL_KEEP * smoothstep(PLASTIC_FROM, PLASTIC_TO, closing)


## Restitution of a fresh car-to-car hit: falls with the closing speed (hard hits are plastic) and with the damage (a dented car bounces less).
static func restitution(e_first: float, closing: float, plastic_speed: float, crumple_e: float) -> float:
	return e_first * clampf(1.0 - closing / plastic_speed, 0.25, 1.0) * crumple_e


## Energy (J) the body absorbs in a hit that changed its speed by dv (m/s).
static func absorbed_energy(mass: float, dv: float) -> float:
	return ABSORB_SHARE * maxf(mass, 1.0) * dv * dv


## Keeps a body inside sane limits (call every physics tick on a driven car): no infinite spin, no infinite speed.
static func limit_body(b: RigidBody3D) -> void:
	var w: Vector3 = b.angular_velocity
	if w.length_squared() > BODY_MAX_SPIN * BODY_MAX_SPIN:
		b.angular_velocity = w.normalized() * BODY_MAX_SPIN
	var v: Vector3 = b.linear_velocity
	if v.length_squared() > BODY_MAX_SPEED * BODY_MAX_SPEED:
		b.linear_velocity = v.normalized() * BODY_MAX_SPEED
