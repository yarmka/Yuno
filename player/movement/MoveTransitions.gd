extends "res://player/movement/MovementModule.gd"
## Section 3: the moments BETWEEN steady movements.
##
## 1. STOP        releasing the stick while running: the body brakes along a fixed curve and the stop clip (run_stop / run_stop_rifle /
##                run_stop_rifle_aim) plays for exactly that long, so legs and body agree. If the clip files are not in the project nothing
##                changes: the old stop is used.
## 2. REVERSAL    a sharp change of direction at speed: the body plants (speed drops fast), swings round, then accelerates out.
##                Player's own turn code (direction_turn_rate, pivot_slowdown, body turn) keeps working; this only adds the plant.
## 3. CROSSFADES  the crossfade time of each animation transition follows the situation (into / out of a stop, a sprint start).
##                The starting values stay Player._xfade_for(); this module only rescales them.
## The START from rest keeps Player's own START_DELAY ramp; the push-off lean comes from LocomotionPhysics (section 2).
## All numbers: MovementTuning.gd, section 3.

const T = preload("res://player/movement/MovementTuning.gd")

## Clips this module needs (name -> loops?). AnimationCatalog loads them, files: res://assets/animations/<name>.fbx
const CLIPS: Dictionary = {
	"run_stop": false,
	"run_stop_rifle": false,
	"run_stop_rifle_aim": false,
}
const STATE_ALIASES: Array[String] = ["run_stop", "run_stop_rifle", "run_stop_rifle_aim"]
const URGENT_STATES: Array[String] = ["run_stop", "run_stop_rifle", "run_stop_rifle_aim"]

var _had_input: bool = false
var _input_gait: float = 0.0     # gait of the last tick that still had input
var _stopping: bool = false
var _stop_t: float = 0.0
var _stop_len: float = 0.5
var _stop_v0: float = 0.0
var _stop_dir: Vector3 = Vector3.ZERO
var _stop_clip: String = ""
var _stop_cool: float = 0.0
var _plant_t: float = -1.0       # < 0 = not planting; otherwise seconds since the plant began
var _plant_cool: float = 0.0
var _xf: Dictionary = {}         # "from>to" -> [transition resource, the xfade_time Player gave it]
var _xf_root: AnimationNodeStateMachine = null


func reset() -> void:
	_had_input = false
	_input_gait = 0.0
	_stopping = false
	_stop_t = 0.0
	_stop_cool = 0.0
	_plant_t = -1.0
	_plant_cool = 0.0


func on_disabled() -> void:
	reset()


func is_stopping() -> bool:
	return _stopping


func is_planting() -> bool:
	return _plant_t >= 0.0


# ------------------------------------------------------------------ physics
func velocity_step(delta: float, on_floor: bool, world_dir: Vector3) -> void:
	_stop_cool = maxf(0.0, _stop_cool - delta)
	_plant_cool = maxf(0.0, _plant_cool - delta)
	var has_input: bool = world_dir.length_squared() > 0.01
	var vel := Vector3(_p.velocity.x, 0.0, _p.velocity.z)
	var speed: float = vel.length()

	if not on_floor or _busy():
		_stopping = false
		_plant_t = -1.0
		_had_input = false
		return

	# --- stop in progress: this module sets the speed
	if _stopping:
		if has_input or _p.is_on_floor() == false:
			_stopping = false   # the stick is pushed again: normal movement takes over at once
		else:
			_stop_t += delta
			var t01: float = clampf(_stop_t / maxf(_stop_len, 0.05), 0.0, 1.0)
			var v: float = _stop_v0 * pow(1.0 - t01, T.STOP_CURVE)
			_set_vel(_stop_dir.x * v, _stop_dir.z * v)
			_p.gait = _p._speed_to_gait(v)
			if t01 >= 1.0:
				_stopping = false
				_p.gait = 0.0
				_set_vel(0.0, 0.0)
			_had_input = false
			return

	# --- begin a stop
	if T.STOP_ENABLED and _had_input and not has_input and _stop_cool <= 0.0 and _input_gait >= T.STOP_MIN_GAIT and speed >= T.STOP_MIN_SPEED \
			and not _flag("_is_crouched"):
		var clip: String = _pick_stop_clip()
		if not clip.is_empty():
			_stopping = true
			_stop_clip = clip
			_stop_t = 0.0
			_stop_v0 = speed
			_stop_dir = vel / speed
			_stop_len = lerpf(T.STOP_TIME_MIN, T.STOP_TIME_MAX, clampf(speed / maxf(_p.sprint_speed, 0.01), 0.0, 1.0))
			_stop_cool = T.STOP_COOLDOWN
			_plant_t = -1.0
			_had_input = false
			return

	# --- reversal: plant, swing round, accelerate out
	if T.PLANT_ENABLED:
		if _plant_t < 0.0 and has_input and speed >= T.PLANT_MIN_SPEED and _plant_cool <= 0.0:
			var angle: float = absf(angle_difference(atan2(vel.x, vel.z), atan2(world_dir.x, world_dir.z)))
			if angle >= T.PLANT_ANGLE:
				_plant_t = 0.0
				_plant_cool = T.PLANT_COOLDOWN
		if _plant_t >= 0.0:
			_plant_t += delta
			var t01: float = clampf(_plant_t / T.PLANT_TIME, 0.0, 1.0)
			var dip: float = smoothstep(0.0, 0.12, t01) * (1.0 - smoothstep(0.35, 1.0, t01))
			var factor: float = 1.0 - (1.0 - T.PLANT_MIN_FACTOR) * dip
			var cur := Vector3(_p.velocity.x, 0.0, _p.velocity.z)
			_set_vel(cur.x * factor, cur.z * factor)
			if t01 >= 1.0 or not has_input:
				_plant_t = -1.0

	if has_input:
		_input_gait = _p.gait
	_had_input = has_input


# ------------------------------------------------------------------ animation
func animation_step(_delta: float) -> bool:
	if not _stopping:
		return false
	var clip_len: float = float(_p._play_clip([_stop_clip]))
	if clip_len <= 0.0:
		_stopping = false
		return false
	_p._set_time_scale(StringName(_stop_clip), clampf(clip_len / maxf(_stop_len, 0.05), 0.5, 3.0))
	return true


func before_travel(from_state: StringName, to_state: StringName) -> void:
	var entry: Variant = _xfade_entry(from_state, to_state)
	if entry == null:
		return
	var tr: AnimationNodeStateMachineTransition = entry[0]
	var base: float = float(entry[1])
	var value: float = base
	if STATE_ALIASES.has(String(to_state)) and T.XFADE_STOP_IN > 0.0:
		value = T.XFADE_STOP_IN
	elif STATE_ALIASES.has(String(from_state)) and T.XFADE_STOP_OUT > 0.0:
		value = T.XFADE_STOP_OUT
	elif to_state == &"locomotion":
		var speed: float = Vector2(_p.velocity.x, _p.velocity.z).length()
		if speed > T.XFADE_FAST_SPEED:
			value = base * T.XFADE_FAST_SCALE
	tr.xfade_time = value


# ------------------------------------------------------------------ helpers
func _pick_stop_clip() -> String:
	var armed: bool = false
	var wc: Node = _p.get_node_or_null("Weapons")
	if wc != null:
		armed = wc.get("equipped") == true
	var order: Array[String] = ["run_stop"]
	if armed:
		# (a ternary of two array literals is an untyped Array in GDScript: assigning it to Array[String] crashed at run time)
		if _flag("weapon_aim"):
			order = ["run_stop_rifle_aim", "run_stop_rifle", "run_stop"]
		else:
			order = ["run_stop_rifle", "run_stop"]
	for alias in order:
		if not String(_p.call("_find_clip", [alias])).is_empty():
			return alias
	return ""


func _xfade_entry(from_state: StringName, to_state: StringName) -> Variant:
	var tree: AnimationTree = _p.get("_anim_tree") as AnimationTree
	if tree == null:
		return null
	var root: AnimationNodeStateMachine = tree.tree_root as AnimationNodeStateMachine
	if root == null:
		return null
	if root != _xf_root:   # the tree was rebuilt (new skin): read the transitions again
		_xf_root = root
		_xf.clear()
		for i in root.get_transition_count():
			var tr: AnimationNodeStateMachineTransition = root.get_transition(i)
			_xf[String(root.get_transition_from(i)) + ">" + String(root.get_transition_to(i))] = [tr, tr.xfade_time]
	return _xf.get(String(from_state) + ">" + String(to_state), null)


func _set_vel(x: float, z: float) -> void:
	var v: Vector3 = _p.velocity
	v.x = x
	v.z = z
	_p.velocity = v


func _busy() -> bool:
	return _flag("_knocked") or _flag("_rolling") or _flag("_dead") or _flag("swimming") \
		or _flag("car_busy")


## A bool variable of the player; false when the player has no such variable.
func _flag(var_name: String) -> bool:
	return _p.get(var_name) == true
