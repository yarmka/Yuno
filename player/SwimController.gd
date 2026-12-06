extends RefCounted
## Swimming for the local player: swim, hold the ledge, climb out.
##
## Player.gd creates one of these and calls step() from _physics_step() before its ground logic. While step() returns true the
## controller owns the body (movement, facing, animation) and Player.gd skips its normal ground / air logic for that frame.
##
## States
##   SWIM   floating on the water: swim (clip "swim") / tread water (clip "swim_idle"). Weapon is put away.
##   HOLD   near a ledge and pushing towards it: the player grabs it (clip "swim_hold") and rests there. Pull the stick away
##          from the ledge to let go. Jump (or push towards the ledge again after letting the stick go) climbs out.
##   CLIMB  clip "climb_out": the capsule follows the clip's recorded hips motion (AnimationCatalog.climb_offset_at) and is
##          eased onto the exact standing spot on top of the ledge at the end.
##
## The water height comes from WaterQuery.surface_y() (the waves of world/SeaWaves.gd plug in there; see the "waves" block in _step_swim). Swimming only happens over the sea: the
## sea node must have been found (WaterQuery.has_rect) and the player must be outside the city slab.
##
## NOT TESTED IN THE ENGINE. The float heights below depend on the pose of each clip; every number that may need a look in
## the game is a const in the "tuning" block.

const WaterQuery = preload("res://world/WaterQuery.gd")
const SeaWaves = preload("res://world/SeaWaves.gd")
const SeaController = preload("res://world/SeaController.gd")

enum S { NONE, SWIM, HOLD, CLIMB }

# ------------------------------------------------------------------ tuning
const ENTER_DEPTH: float = 1.30        # water depth over the feet (m) where walking turns into swimming
const EXIT_DEPTH: float = 1.00         # swimming ends when the depth is below this AND there is ground under the feet
const SWIM_SPEED: float = 1.7          # m/s
const SWIM_ACCEL: float = 3.0          # m/s^2 when the stick is pushed
const SWIM_DECEL: float = 2.4          # m/s^2 when the stick is released (water drag)
const FLOAT_SPRING: float = 7.0        # how quickly the body finds its float height
const MOVE_ON: float = 0.45            # horizontal speed (m/s) above which the swim clip plays ...
const MOVE_OFF: float = 0.25           # ... and below which the tread-water clip plays again
# Height of the HIPS of each clip above the clip's origin (m at scale 1, from the FBX data) and how far below the water the hips
# should sit. The body origin (feet) is placed at: surface - (hips_below + clip_hips) * body scale.
# ملاحظة: الملفين مبدّلين المحتوى — ملف "swim" فيه وقوفة الماء (وركين 0.96) وملف "swim_idle" فيه السباحة الفعلية (وركين 0.70)،
# لذلك نشغّل swim_idle وقت الحركة و swim وقت الوقوف (انظر _play في _step_swim).
const CLIP_HIPS_SWIM: float = 0.70     # السباحة (محتوى ملف swim_idle)
const CLIP_HIPS_IDLE: float = 0.96     # وقوفة الماء (محتوى ملف swim)
const HIPS_BELOW_SWIM: float = 0.05    # السباحة: الظهر فوق الماء
const HIPS_BELOW_IDLE: float = 0.30    # وقوفة الماء: أعلى من قبل (كان 0.50 يغطس كثير)
const GRAB_REACH: float = 0.90         # how far ahead (m) a ledge is looked for
const GRAB_PROBE_ABOVE: float = 0.08   # the wall probe ray runs this far above the water
const LEDGE_MIN_ABOVE: float = 0.15    # the ledge top must be this high above the water at least ...
const LEDGE_MAX_ABOVE: float = 1.10    # ... and at most this high
const GRAB_COOLDOWN: float = 1.0       # seconds after letting go before the next grab
const HOLD_STANDOFF: float = 0.55      # first guess of the distance between the body origin and the wall while hanging
const HAND_BELOW_TOP: float = 0.04     # the hands sit this far below the top edge
const HAND_LIP: float = -0.06          # hands this far over the lip (negative = towards the wall)
const LAND_INSET: float = 0.55         # standing spot after the climb: this far in from the wall edge
# waves (section 3)
const CURRENT_DRIFT_MIN: float = 0.08  # m/s: the water drifts along the wind even in calm weather ...
const CURRENT_DRIFT_GAIN: float = 0.55 # ... and up to this much more in a storm
const DUNK_START: float = 0.50         # wave height (m above flat sea) where a crest starts to wash over the swimmer
const DUNK_FULL: float = 0.90          # full dunk at this height (only the heaviest weather gets there)
const DUNK_SINK: float = 0.85          # m the body is pushed under at a full dunk
const DUNK_CAMERA: float = 0.90        # m the camera is pulled down at a full dunk (it goes under water)
const SWIM_LIMIT: float = 260.0        # metres from the city slab: further out the sea pushes the swimmer back

# ------------------------------------------------------------------ state
## Remote readable: true while the player is in any swim state (Player.swimming mirrors it).
var state: int = S.NONE
## Wave system hooks (section 3): an extra velocity that decays by itself, and a multiplier on the swim speed.
var push_velocity: Vector3 = Vector3.ZERO
var speed_mult: float = 1.0

var _pl                      # CharacterPlayer. Untyped on purpose: Player.gd preloads this script (no class cycle)
var _moving: bool = false
var _was_equipped: bool = false
var _saved_snap: float = 0.25
var _world_ready: bool = false
var _prep_cd: float = 0.0
var _enter_cd: float = 0.0
var _grab_cd: float = 0.0
var _slow_t: float = 0.0
var _slow_factor: float = 1.0
var _cur: Vector3 = Vector3.ZERO        # the current (drift + orbital motion of the waves) that is added to the swimmer this frame
var _dunk: float = 0.0                  # 0..1: a big wave is washing over the swimmer
var _dunk_ready: bool = true
var _fx_t: float = 0.0
var _swim_t: float = 0.0                # seconds since the swim started
var _last_splash_ms: int = -100000
var _wall_n: Vector3 = Vector3.ZERO     # horizontal normal of the ledge wall, pointing out into the water
var _wall_p: Vector3 = Vector3.ZERO     # where the probe ray hit the wall
var _top_y: float = 0.0                 # height of the ledge top
var _land: Vector3 = Vector3.ZERO       # where the feet end up after the climb
var _hold_t: float = 0.0
var _push_t: float = 0.0
var _armed: bool = false
var _climb_t: float = 0.0
var _climb_start: Vector3 = Vector3.ZERO
var _bones_ready: bool = false
var _left_hand: int = -1
var _right_hand: int = -1


func setup(player: Node) -> void:
	_pl = player


func is_active() -> bool:
	return state != S.NONE


## A wave (or anything else) shoves the swimmer: `velocity` is added to the swim velocity and decays by itself; for
## `slow_seconds` the swim speed is multiplied by `slow_factor`.
func apply_push(velocity: Vector3, slow_seconds: float = 0.0, slow_factor: float = 1.0) -> void:
	push_velocity += Vector3(velocity.x, 0.0, velocity.z)
	if slow_seconds > 0.0:
		_slow_t = maxf(_slow_t, slow_seconds)
		_slow_factor = minf(_slow_factor, slow_factor)


## Death, ragdoll, car, respawn: leave swimming without any animation (the caller owns the body now).
func reset() -> void:
	if state != S.NONE:
		_was_equipped = false     # dead / ragdoll / in a car: the weapon is not drawn again
		_leave(false)
	push_velocity = Vector3.ZERO
	speed_mult = 1.0
	_cur = Vector3.ZERO
	_dunk = 0.0
	_pl.swim_cam_dip = 0.0


# ------------------------------------------------------------------ main entry
## Returns true when the controller handled this physics frame (Player.gd must then skip its normal logic).
func step(delta: float, move_input: Vector2, jump_pressed: bool) -> bool:
	if _pl == null:
		return false
	_enter_cd = maxf(0.0, _enter_cd - delta)
	_grab_cd = maxf(0.0, _grab_cd - delta)
	# a big wave pulls the camera under water for a moment; back to normal smoothly afterwards
	var dip_target: float = _dunk * DUNK_CAMERA if state == S.SWIM else 0.0
	_pl.swim_cam_dip = lerpf(float(_pl.swim_cam_dip), dip_target, 1.0 - exp(-6.0 * delta))
	if state != S.SWIM:
		_dunk = lerpf(_dunk, 0.0, 1.0 - exp(-4.0 * delta))
	if not _world_ready:
		_prep_cd -= delta
		if _prep_cd <= 0.0:
			_prep_cd = 0.5          # the map may not exist yet: look again twice a second
			_prepare_world()
	if state == S.NONE:
		if not _can_enter():
			return false
		_enter_swim()
	match state:
		S.SWIM:
			_step_swim(delta, move_input)
		S.HOLD:
			_step_hold(delta, move_input, jump_pressed)
		S.CLIMB:
			_step_climb(delta)
	return state != S.NONE


# ------------------------------------------------------------------ world
## Finds the sea (level + slab footprint) and removes the invisible wall that used to stop the player at 1.3 m depth.
func _prepare_world() -> void:
	if WaterQuery.lake_mode():
		_world_ready = true     # Mountain Forest: the lake / river is the water (WaterQuery.lake_fn), no sea node needed
		return
	var root: Node = _pl.get_tree().root
	var sea: MeshInstance3D = root.find_child("Sea", true, false) as MeshInstance3D
	if sea != null:
		WaterQuery.register_sea(sea)
		_world_ready = WaterQuery.has_rect
	var limit: CollisionObject3D = root.find_child("SeaLimit", true, false) as CollisionObject3D
	if limit != null:
		limit.collision_layer = 0
		limit.collision_mask = 0


func _can_enter() -> bool:
	if _enter_cd > 0.0:
		return false
	var pos: Vector3 = _pl.global_position
	if WaterQuery.lake_mode():
		return _calm_depth(pos) >= ENTER_DEPTH
	if not WaterQuery.has_rect:
		return false
	if WaterQuery.slab_distance(pos) <= 2.0:
		return false     # over the city slab: never water
	return _calm_depth(pos) >= ENTER_DEPTH


## Depth of the water over the feet with only a third of the wave counted: wading in and out must not flicker with every wave.
func _calm_depth(pos: Vector3) -> float:
	var flat: float = WaterQuery.flat_y(pos)
	if flat <= WaterQuery.NO_WATER * 0.5:
		return -1000.0           # no water here
	var wave: float = WaterQuery.surface_y(pos) - flat
	return flat + wave * 0.3 - pos.y


func _fx() -> Node:
	var fx: Node = SeaController.instance
	return fx if (fx != null and is_instance_valid(fx)) else null


func _enter_swim() -> void:
	state = S.SWIM
	_moving = false
	_pl.swimming = true
	_hold_weapon()
	_saved_snap = _pl.floor_snap_length
	_pl.floor_snap_length = 0.0
	if bool(_pl._is_crouched):
		_pl.set_crouched(false)
	_clear_fall_state()
	var entry_velocity: Vector3 = _pl.velocity
	var fx: Node = _fx()
	if fx != null and Time.get_ticks_msec() - _last_splash_ms > 1500:
		_last_splash_ms = Time.get_ticks_msec()
		var ep: Vector3 = _pl.global_position
		fx.splash(Vector3(ep.x, WaterQuery.surface_y(ep), ep.z), clampf(0.45 + absf(entry_velocity.y) / 9.0, 0.45, 1.4))
	_cur = Vector3.ZERO
	_dunk = 0.0
	_dunk_ready = true
	_swim_t = 0.0
	entry_velocity.y *= 0.25
	_pl.velocity = entry_velocity
	_pl._state_hold = 0.0
	_grab_cd = 0.5
	_slow_t = 0.0
	_slow_factor = 1.0


func _leave(to_locomotion: bool = true) -> void:
	var fx_leave: Node = _fx()
	if fx_leave != null:
		fx_leave.trail(Vector3.ZERO, 0.0)
	_cur = Vector3.ZERO
	_enter_cd = maxf(_enter_cd, 0.8)
	state = S.NONE
	_pl.swimming = false
	_pl.floor_snap_length = _saved_snap
	_restore_weapon()
	_clear_fall_state()
	if to_locomotion and _pl._anim_playback != null:
		_pl._anim_tree.active = true
		_pl._anim_playback.travel(&"locomotion")
		_pl._last_state = &"locomotion"


## No fall damage, scream or landing clip for the time spent in the water.
func _clear_fall_state() -> void:
	_pl._was_airborne = false
	_pl._last_fall_height = 0.0
	_pl._fall_scream_used = false
	_pl._stop_fall_scream()
	_pl._clear_air_and_landing_state()


func _hold_weapon() -> void:
	var wc: Node = _pl.get_node_or_null("Weapons")
	if wc != null and bool(wc.get("equipped")):
		_was_equipped = true
		wc.call("unequip")


func _restore_weapon() -> void:
	if not _was_equipped:
		return
	_was_equipped = false
	var wc: Node = _pl.get_node_or_null("Weapons")
	if wc != null and not bool(wc.get("equipped")):
		wc.call("equip")


func _play(names: Array) -> void:
	_pl._play_clip(names)


## Stick -> world direction (camera relative), zero when the stick is at rest.
func _input_dir(move_input: Vector2) -> Vector3:
	if move_input.length() < 0.08:
		return Vector3.ZERO
	var local := Vector3(move_input.x, 0.0, move_input.y)
	return (Basis(Vector3.UP, float(_pl._camera_yaw)) * local).normalized()


func _face(direction: Vector3, rate: float, delta: float) -> void:
	var yaw: float = atan2(-direction.x, -direction.z) + deg_to_rad(float(_pl.model_yaw_degrees))
	var body: Node3D = _pl.visual_root as Node3D
	body.rotation.y = lerp_angle(body.rotation.y, yaw, 1.0 - exp(-rate * delta))


# ------------------------------------------------------------------ SWIM
func _step_swim(delta: float, move_input: Vector2) -> void:
	var pos: Vector3 = _pl.global_position
	var surface: float = WaterQuery.surface_y(pos)
	if surface <= WaterQuery.NO_WATER * 0.5:
		_leave(true)              # swam out of the lake / river area
		return
	var wave_h: float = surface - WaterQuery.flat_y(pos)

	# shallow water again with ground under the feet: walk
	# The body floats WITH the wave, so its depth under the real surface stays constant; only that (or the calm depth, whichever is
	# deeper) may end the swim, and never in the first 0.8 s. (Using the calm depth alone made the swimmer stand up on every crest.)
	_swim_t += delta
	if _swim_t > 0.8 and maxf(surface - pos.y, _calm_depth(pos)) < EXIT_DEPTH and _ground_below(pos):
		_leave(true)
		return

	_pl._state_hold = maxf(0.0, float(_pl._state_hold) - delta)
	_pl._update_bleeding(delta)

	var dir: Vector3 = _input_dir(move_input)
	var mag: float = minf(move_input.length(), 1.0)

	# slow-down timer (big wave) and decaying push
	_slow_t = maxf(0.0, _slow_t - delta)
	if _slow_t <= 0.0:
		_slow_factor = move_toward(_slow_factor, 1.0, delta * 1.5)
	push_velocity = push_velocity * exp(-1.6 * delta)

	# ---- the waves act on the swimmer (world/SeaWaves.gd: the same waves the shader draws)
	#  * current: a drift along the wind plus the orbital motion of the water (forward on a crest, backward in a trough)
	#  * swimming up a wave face is slower, down it faster; rough water tires a little
	#  * a big crest washes over the swimmer: pushed under, camera under water, one shove and a slow-down per wave
	var swell: float = SeaWaves.swell
	var wdir := Vector3(SeaWaves.wind_dir.x, 0.0, SeaWaves.wind_dir.y)
	var cur_target: Vector3 = wdir * (CURRENT_DRIFT_MIN + CURRENT_DRIFT_GAIN * swell + wave_h * (0.5 + 0.6 * swell))
	var cur_prev: Vector3 = _cur
	_cur = _cur.lerp(cur_target, 1.0 - exp(-3.0 * delta))
	var wave_mult: float = 1.0 - 0.16 * swell
	if dir != Vector3.ZERO:
		var sl: Vector2 = SeaWaves.slope(pos.x, pos.z)
		wave_mult *= clampf(1.0 - (dir.x * sl.x + dir.z * sl.y) * 2.2, 0.72, 1.22)
	var big: float = smoothstep(DUNK_START, DUNK_FULL, wave_h)
	_dunk = lerpf(_dunk, big, 1.0 - exp(-(7.0 if big > _dunk else 2.2) * delta))
	if big > 0.6 and _dunk_ready:
		_dunk_ready = false
		apply_push(wdir * (1.2 + 1.0 * swell), 1.3, 0.55)
		var fx_big: Node = _fx()
		if fx_big != null:
			fx_big.splash(Vector3(pos.x, surface, pos.z), 0.9)
	elif big < 0.2:
		_dunk_ready = true

	var hv := Vector3(_pl.velocity.x, 0.0, _pl.velocity.z) - push_velocity - cur_prev   # own swim velocity without push and current
	var target: Vector3 = dir * (SWIM_SPEED * mag * speed_mult * _slow_factor * wave_mult)
	var rate: float = SWIM_ACCEL if dir != Vector3.ZERO else SWIM_DECEL
	hv = hv.move_toward(target, rate * delta)

	# the sea pushes the swimmer back when he is too far out
	var dist: float = WaterQuery.slab_distance(pos)
	if dist > SWIM_LIMIT:
		var inward: Vector3 = WaterQuery.slab_centre() - pos
		inward.y = 0.0
		inward = inward.normalized()
		hv += inward * 6.0 * delta
		var outward: float = hv.dot(-inward)
		if outward > 0.0:
			hv -= -inward * outward

	var speed: float = hv.length()
	if _moving:
		_moving = speed > MOVE_OFF
	else:
		_moving = speed > MOVE_ON

	# float height: hips at a fixed depth below the water surface (the wave included); a dunk pushes the body under
	var body_scale: float = (_pl._visual_scale() as Vector3).y
	var hips_clip: float = CLIP_HIPS_SWIM if _moving else CLIP_HIPS_IDLE
	var hips_below: float = HIPS_BELOW_SWIM if _moving else HIPS_BELOW_IDLE
	var target_y: float = surface - (hips_below + hips_clip) * body_scale - _dunk * DUNK_SINK
	var vy: float = clampf((target_y - pos.y) * FLOAT_SPRING, -4.0, 4.0)

	if speed > 0.2:
		_face(hv, 7.0, delta)

	var total: Vector3 = hv + push_velocity + _cur
	_pl.velocity = Vector3(total.x, vy, total.z)
	_pl.move_and_slide()

	_play(["swim_idle"] if _moving else ["swim"])   # الملفين مبدّلين المحتوى

	# spray at every stroke, a foam trail behind the swimmer
	var fx: Node = _fx()
	if fx != null:
		var np: Vector3 = _pl.global_position
		var ny: float = WaterQuery.surface_y(np)
		fx.trail(Vector3(np.x, ny + 0.04, np.z), speed if _moving else 0.0)
		_fx_t -= delta
		if _moving and _fx_t <= 0.0:
			_fx_t = 0.65
			fx.splash(Vector3(np.x, ny, np.z), 0.2, false)

	if _grab_cd <= 0.0 and dir != Vector3.ZERO:
		_try_grab(_pl.global_position, dir, WaterQuery.surface_y(_pl.global_position))


func _ground_below(pos: Vector3) -> bool:
	var space: PhysicsDirectSpaceState3D = _pl.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.1, pos + Vector3.DOWN * 0.35, _pl.collision_mask, [_pl.get_rid()])
	return not space.intersect_ray(q).is_empty()


# ------------------------------------------------------------------ ledge
## Looks for a wall straight ahead whose top edge is a little above the water. On success the player grabs it.
func _try_grab(pos: Vector3, dir: Vector3, surface: float) -> bool:
	var space: PhysicsDirectSpaceState3D = _pl.get_world_3d().direct_space_state
	var mask: int = _pl.collision_mask
	var exclude: Array[RID] = [_pl.get_rid()]
	var d := Vector3(dir.x, 0.0, dir.z).normalized()
	var from := Vector3(pos.x, surface + GRAB_PROBE_ABOVE, pos.z)
	var wall: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + d * GRAB_REACH, mask, exclude))
	if wall.is_empty():
		return false
	var n: Vector3 = wall["normal"]
	if absf(n.y) > 0.35:
		return false      # a slope or the sea floor, not a wall
	var nh := Vector3(n.x, 0.0, n.z).normalized()
	if nh.dot(-d) < 0.5:
		return false
	var hp: Vector3 = wall["position"]
	# the top of the wall: a ray down, a little behind the wall face
	var top_from := Vector3(hp.x, surface + LEDGE_MAX_ABOVE + 0.5, hp.z) - nh * 0.12
	var top_to := Vector3(top_from.x, surface - 0.2, top_from.z)
	var top: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(top_from, top_to, mask, exclude))
	if top.is_empty() or (top["normal"] as Vector3).y < 0.7:
		return false
	var tp: Vector3 = top["position"]
	var above: float = tp.y - surface
	if above < LEDGE_MIN_ABOVE or above > LEDGE_MAX_ABOVE:
		return false
	var land := Vector3(hp.x, tp.y, hp.z) - nh * LAND_INSET
	var head: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(land + Vector3.UP * 0.05, land + Vector3.UP * 1.7, mask, exclude))
	if not head.is_empty():
		return false      # no room to stand up there
	_wall_n = nh
	_wall_p = hp
	_top_y = tp.y
	_land = land
	state = S.HOLD
	_hold_t = 0.0
	_push_t = 0.0
	_armed = false
	push_velocity = Vector3.ZERO
	_cur = Vector3.ZERO
	_pl.velocity = Vector3.ZERO
	_play(["swim_hold"])
	return true


func _step_hold(delta: float, move_input: Vector2, jump_pressed: bool) -> void:
	_hold_t += delta
	_pl._state_hold = maxf(0.0, float(_pl._state_hold) - delta)
	_pl._update_bleeding(delta)
	_pl.velocity = Vector3.ZERO
	_face(-_wall_n, 10.0, delta)

	var dir: Vector3 = _input_dir(move_input)
	var mag: float = minf(move_input.length(), 1.0)
	if mag < 0.2:
		_armed = true

	# 1) place the body: first a standoff guess, then (once the arms are up) the real hands on the real edge
	var pos: Vector3 = _pl.global_position
	var shift: Vector3 = _wall_n * (HOLD_STANDOFF - (pos - _wall_p).dot(_wall_n))
	var hands: Variant = _hands_world()
	if hands != null:
		var w: float = smoothstep(0.5, 1.3, _hold_t)
		var h: Vector3 = hands
		var fit: Vector3 = _wall_n * (HAND_LIP - (h - _wall_p).dot(_wall_n))
		fit.y = (_top_y - HAND_BELOW_TOP) - h.y
		shift = shift.lerp(fit, w)
		shift.y *= w          # no vertical pull until the hands have reached the edge
	else:
		shift.y = 0.0
	_pl.global_position = pos + shift * (1.0 - exp(-6.0 * delta))

	# 2) let go: stick pulled away from the ledge
	if _hold_t > 0.4 and mag > 0.5 and dir.dot(_wall_n) > 0.5:
		state = S.SWIM
		_grab_cd = GRAB_COOLDOWN
		_pl.velocity = _wall_n * 0.9
		_play(["swim"])
		return

	# 3) climb out: jump, or push towards the ledge again after the stick was let go
	if mag > 0.5 and dir.dot(-_wall_n) > 0.6:
		_push_t += delta
	else:
		_push_t = 0.0
	if _hold_t > 0.6 and (jump_pressed or (_armed and _push_t > 0.3)):
		_begin_climb()


func _begin_climb() -> void:
	state = S.CLIMB
	_climb_t = 0.0
	_climb_start = _pl.global_position
	if not AnimationCatalog.has_climb():
		_finish_climb()   # clip missing: just stand up on the ledge
		return
	_pl._state_hold = 0.0
	_play(["climb_out"])


func _step_climb(delta: float) -> void:
	_climb_t += delta
	_pl.velocity = Vector3.ZERO
	_face(-_wall_n, 10.0, delta)
	var length: float = AnimationCatalog.climb_length
	var sc: float = 1.0
	if _pl._target_skeleton != null:
		sc = (_pl._target_skeleton as Skeleton3D).global_basis.get_scale().y
	var off: Vector2 = AnimationCatalog.climb_offset_at(_climb_t)
	var pos: Vector3 = _climb_start + Vector3.UP * (off.x * sc) + (-_wall_n) * (off.y * sc)
	# the last part of the clip eases the feet onto the exact standing spot on the ledge
	var k: float = smoothstep(0.55, 1.0, _climb_t / maxf(length, 0.1))
	_pl.global_position = pos.lerp(_land, k)
	if _climb_t >= length - 0.02:
		_finish_climb()


func _finish_climb() -> void:
	_pl.global_position = _land + Vector3.UP * 0.03
	_pl.velocity = Vector3.ZERO
	_enter_cd = 1.2
	_leave(true)
	_pl._spawn_grace = 0.5       # no landing clip / fall damage for this step
	_pl._ground_lock_frames = 4


# ------------------------------------------------------------------ bones
func _find_bones() -> void:
	_bones_ready = true
	var sk: Skeleton3D = _pl._target_skeleton as Skeleton3D
	if sk == null:
		return
	for i in range(sk.get_bone_count()):
		var n: String = sk.get_bone_name(i).to_lower()
		if n.ends_with("lefthand"):
			_left_hand = i
		elif n.ends_with("righthand"):
			_right_hand = i


## Middle point between the two hands in world space, null when the bones are unknown.
func _hands_world() -> Variant:
	if not _bones_ready:
		_find_bones()
	var sk: Skeleton3D = _pl._target_skeleton as Skeleton3D
	if sk == null or _left_hand < 0 or _right_hand < 0:
		return null
	var a: Vector3 = (sk.global_transform * sk.get_bone_global_pose(_left_hand)).origin
	var b: Vector3 = (sk.global_transform * sk.get_bone_global_pose(_right_hand)).origin
	return (a + b) * 0.5
