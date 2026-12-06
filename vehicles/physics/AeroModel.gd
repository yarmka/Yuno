class_name AeroModel
extends RefCounted
## Air: drag (a vector against the velocity) and downforce shared between the axles. The downforce acts at the axles, not at the centre of mass,
## so it also stabilises the car at speed (a rear-biased balance keeps the tail planted in a fast corner / under braking).

const FRONT_SHARE := 0.42        # share of the downforce on the front axle (the rest on the rear)


static func drag(vel: Vector3, k: float) -> Vector3:
	return -vel * vel.length() * k


static func downforce(speed_sq: float, k: float) -> float:
	return k * speed_sq
