extends "res://player/movement/MovementModule.gd"
## Section 2: ties the physical state of the body to the way it moves and leans during ordinary walking / running.
##
## 1. SLOPE     uphill slows the body, downhill speeds it up a little. Only the velocity changes: Player._anim_gait already follows
##              the REAL speed, so the legs slow down with the body and the feet do not slide.
## 2. LEAN      the torso leans from the REAL acceleration of the body (push-off, braking, curve) and from the slope, instead of from
##              the gait value. Player._update_pose_layers uses lean_target() while this module is enabled and falls back to its
##              old lean code when it is off.
## Everything is tuned in MovementTuning.gd (section 2). The module never touches the animation tree or the skeleton.

const T = preload("res://player/movement/MovementTuning.gd")

var _slope: float = 0.0              # smoothed rise/run along the travel direction (+ uphill, - downhill)
var _v_prev: Vector3 = Vector3.ZERO  # horizontal velocity at the previous tick
var _accel: Vector3 = Vector3.ZERO   # smoothed horizontal acceleration in world space (m/s^2)
var _last_tick: int = -10


func reset() -> void:
	_slope = 0.0
	_accel = Vector3.ZERO
	_last_tick = -10


func on_disabled() -> void:
	reset()


func provides_lean() -> bool:
	return true


## Measures the real acceleration of the body from the velocity it ended the last tick with.
func physics_step(delta: float) -> void:
	if delta <= 0.0:
		return
	var v := Vector3(_p.velocity.x, 0.0, _p.velocity.z)
	var tick: int = Engine.get_physics_frames()
	if tick - _last_tick == 1:
		var a: Vector3 = (v - _v_prev) / delta
		_accel = _accel.lerp(a, 1.0 - exp(-T.ACCEL_SMOOTH * delta))
	else:
		_accel = Vector3.ZERO   # the module was not running (slide, ragdoll, car, swimming): no acceleration spike from the gap
	_v_prev = v
	_last_tick = tick


func velocity_step(delta: float, on_floor: bool, _world_dir: Vector3) -> void:
	var target: float = 0.0
	if on_floor and not _busy():
		var vx: float = _p.velocity.x
		var vz: float = _p.velocity.z
		var speed: float = sqrt(vx * vx + vz * vz)
		var n: Vector3 = _p.get_floor_normal()
		if speed > T.SLOPE_MIN_SPEED and n.y > 0.3:
			# rise per metre of run along the direction of travel: the ground normal tilts AWAY from the uphill side
			target = clampf(-(n.x * vx + n.z * vz) / (speed * n.y), -1.5, 1.5)
	_slope = lerpf(_slope, target, 1.0 - exp(-T.SLOPE_SMOOTH * delta))
	if not on_floor or _busy():
		return
	var amount: float = smoothstep(T.SLOPE_DEADZONE, T.SLOPE_FULL, absf(_slope))
	if amount <= 0.0:
		return
	var factor: float = 1.0 - T.UPHILL_SLOW * amount if _slope > 0.0 else 1.0 + T.DOWNHILL_BOOST * amount
	var vel: Vector3 = _p.velocity
	vel.x *= factor
	vel.z *= factor
	_p.velocity = vel


func lean_target(basis: Basis, no_speed_lean: bool) -> Vector2:
	var local: Vector3 = basis.inverse() * _accel   # character space: -z = forward, +x = right
	var forward_accel: float = -local.z
	var side_accel: float = local.x
	var speed: float = Vector2(_p.velocity.x, _p.velocity.z).length()

	var lean: float = 0.0
	if forward_accel >= 0.0:
		lean = clampf(forward_accel / T.LEAN_PUSH_REF, 0.0, 1.0) * T.LEAN_PUSH_MAX
	else:
		lean = -clampf(-forward_accel / T.LEAN_BRAKE_REF, 0.0, 1.0) * T.LEAN_BRAKE_MAX
	if not no_speed_lean:
		lean += T.LEAN_SPEED * clampf(speed / maxf(_p.sprint_speed, 0.01), 0.0, 1.0)
	var slope_angle: float = atan(_slope)
	if slope_angle > 0.0:
		lean += minf(slope_angle * T.LEAN_SLOPE_GAIN, T.LEAN_SLOPE_MAX)
	else:
		lean -= minf(-slope_angle * T.LEAN_SLOPE_DOWN_GAIN, T.LEAN_SLOPE_MAX)
	if _p._mv_hub != null:
		lean += _p._mv_hub.lean_extra()   # e.g. the recovery sway after a sharp turn (TurnDynamics)
	lean = clampf(lean, -T.LEAN_BACK_LIMIT, T.LEAN_FORWARD_LIMIT)

	var roll: float = clampf(side_accel / T.ROLL_SIDE_REF, -1.0, 1.0) * T.ROLL_SIDE_MAX
	return Vector2(lean, roll)


## States where the body is not walking on its own legs: no slope effect.
func _busy() -> bool:
	return _flag("_knocked") or _flag("_rolling") or _flag("_dead") or _flag("swimming")


## A bool variable of the player; false when the player has no such variable.
func _flag(var_name: String) -> bool:
	return _p.get(var_name) == true
