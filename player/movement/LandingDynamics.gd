extends "res://player/movement/MovementModule.gd"
## Part 5 (first step): what a landing does to the SPEED of the body.
## Player already plays the landing clip and the knee bend from the fall height and the impact speed. What was missing: the body kept
## running at full speed through a heavy landing. Now a touchdown with a vertical impact speed above LAND_LOSS_MIN_SPEED takes away part of
## the horizontal speed and gives it back smoothly:
##     strength  = smoothstep(LAND_LOSS_MIN_SPEED, LAND_LOSS_FULL_SPEED, vertical impact speed)   (a normal jump gives 0)
##     loss      = LAND_LOSS_MAX * strength, same in every direction (forward, sideways, backwards)
##     recovery  = LAND_RECOVER_MIN..MAX seconds, longer for a harder landing
## It only scales the speed Player computed this tick, so it runs before InertiaSystem, which keeps the drop from being instant.
## Second step: a TRIP. A landing at a fast run can throw the body off balance: chance = LAND_TRIP_CHANCE_MAX x (speed share) x (hardness), where
## the hardness is the stronger of the real impact speed and the real fall height (Player._last_fall_height). A trip is a BalanceSystem.perturb()
## along the real horizontal velocity (so it works the same going forward, sideways or backwards): a light one staggers, a hard one falls.
## Numbers: MovementTuning.gd, section 7. Local player only.

const T = preload("res://player/movement/MovementTuning.gd")

var _was_floor: bool = true
var _t: float = -1.0           # seconds since the touchdown (-1 = no landing in progress)
var _loss: float = 0.0
var _recover: float = 0.3
var strength: float = 0.0      # 0..1 of the last landing (other systems: stumble, camera)
var last_trip_chance: float = 0.0   # chance of the last landing (0..1), for debugging and other systems
var tripped: bool = false           # the last landing threw the body off balance
var rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _on_setup() -> void:
	rng.randomize()


func reset() -> void:
	_was_floor = true
	_t = -1.0
	_loss = 0.0
	strength = 0.0
	last_trip_chance = 0.0
	tripped = false


func on_disabled() -> void:
	reset()


## True while the speed is still being given back.
func is_recovering() -> bool:
	return _t >= 0.0


func velocity_step(delta: float, on_floor: bool, _world_dir: Vector3) -> void:
	if _busy():
		reset()
		return
	if on_floor and not _was_floor:
		_touchdown()
	_was_floor = on_floor
	if _t < 0.0:
		return
	if not on_floor:
		_t = -1.0
		return
	_t += delta
	var k: float = smoothstep(0.0, _recover, _t)
	var factor: float = 1.0 - _loss * (1.0 - k)
	var v: Vector3 = _p.velocity
	v.x *= factor
	v.z *= factor
	_p.velocity = v
	if _t >= _recover:
		_t = -1.0


func _touchdown() -> void:
	var impact: float = absf(float(_p.get("_pre_move_vertical_speed")))
	_try_trip(impact)
	strength = smoothstep(T.LAND_LOSS_MIN_SPEED, T.LAND_LOSS_FULL_SPEED, impact)
	if strength <= 0.0:
		_t = -1.0
		return
	_loss = T.LAND_LOSS_MAX * strength
	_recover = lerpf(T.LAND_RECOVER_MIN, T.LAND_RECOVER_MAX, strength)
	_t = 0.0


## 0..1: how hard the touchdown was, from the real impact speed and the real fall height (the stronger one), after the LAND_TRIP_MIN_HARDNESS floor.
static func trip_hardness(impact: float, fall_height: float) -> float:
	var h: float = maxf(smoothstep(T.LAND_TRIP_IMPACT_MIN, T.LAND_LOSS_FULL_SPEED, impact), smoothstep(T.LAND_TRIP_HEIGHT_MIN, T.LAND_TRIP_HEIGHT_FULL, fall_height))
	return clampf((h - T.LAND_TRIP_MIN_HARDNESS) / maxf(1.0 - T.LAND_TRIP_MIN_HARDNESS, 0.01), 0.0, 1.0)


## Chance 0..1 to trip: speed_frac = horizontal speed / sprint speed before the touchdown, hardness from trip_hardness().
static func trip_chance(speed_frac: float, hardness: float) -> float:
	var s: float = smoothstep(T.LAND_TRIP_SPEED_MIN, T.LAND_TRIP_SPEED_FULL, speed_frac)
	return clampf(T.LAND_TRIP_CHANCE_MAX * s * hardness, 0.0, 1.0)


func _try_trip(impact: float) -> void:
	tripped = false
	last_trip_chance = 0.0
	if not T.LAND_TRIP_ENABLED:
		return
	var fall_h: float = float(_p.get("_last_fall_height"))
	if fall_h < T.LAND_TRIP_MIN_DROP:
		return
	# the REAL horizontal motion of the tick that touched the floor (Player's own velocity of this tick is already recomputed from the stick)
	var rv: Vector3 = _p.get_real_velocity()
	var v := Vector3(rv.x, 0.0, rv.z)
	var frac: float = v.length() / maxf(float(_p.get("sprint_speed")), 0.01)
	var hardness: float = trip_hardness(impact, fall_h)
	last_trip_chance = trip_chance(frac, hardness)
	if last_trip_chance <= 0.0 or rng.randf() >= last_trip_chance:
		return
	var bal: Object = _balance()
	if bal == null:
		return
	tripped = true
	bal.call("perturb", v.normalized(), lerpf(T.LAND_TRIP_SEV_MIN, T.LAND_TRIP_SEV_MAX, hardness), false)


func _balance() -> Object:
	var hub: Object = _p.get("_mv_hub") as Object
	if hub == null or not bool(hub.call("is_enabled", "balance")):
		return null
	return hub.call("get_module", "balance") as Object


func _busy() -> bool:
	return _flag("_knocked") or _flag("_rolling") or _flag("_dead") or _flag("swimming") or _flag("car_busy") or _flag("is_puppet")


func _flag(var_name: String) -> bool:
	return _p.get(var_name) == true
