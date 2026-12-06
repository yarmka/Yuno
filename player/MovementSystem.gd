extends RefCounted
const HandIKModifier = preload("res://player/movement/HandIKModifier.gd")
const GameSfx = preload("res://audio/GameSfx.gd")
## نظام الحركة (Movement System): كل الحركات الإضافية في مكان واحد بدل ما تتبعثر داخل Player.gd.
## Extra movement for the local player, kept OUT of Player.gd (same pattern as SwimController):
##   1. CLIPS / STATE_ALIASES   the extra Mixamo clips (AnimationCatalog and Player.gd register them from here).
##   2. Crouch directions       crouch_clip() picks the crouch-walk clip that matches the travel direction.
##   3. Injured gait            injured_idle + injured_walk below INJURED_BELOW of max health, speed capped.
##   4. Slide                   sprint + crouch button -> clip "running_slide"; the capsule follows a speed curve.
##
## Player.gd only calls: setup(), step(), try_slide(), crouch_clip(), is_injured(), speed_cap(), reset().
## NOT TESTED IN THE GAME YET: every number that may need a look is a const in the "tuning" block.

# name -> loop?   File = res://assets/animations/<name>.fbx (Mixamo, Y Bot skeleton, same as the other clips)
const CLIPS: Dictionary = {
	"crouch_walk_back": true,        # Walk Crouching Backward
	"crouch_walk_back_right": true,  # Walk Crouching Backward Right
	"crouch_walk_right": true,       # Walk Crouching Right
	"crouch_strafe_left": true,      # Crouch Walk Strafe Left
	"injured_idle": true,            # Injured Idle
	"injured_walk": true,            # Injured Walk
	"running_slide": false,          # Running Slide
	"cover_enter": false,            # Start of taking cover (with a weapon): runs to the wall, turns, back to the wall
	"cover_idle": true,              # Taking Cover Idle
	"hang_to_crouch": false,         # Braced Hang To Crouch: the climb-up (hang on the ledge, pull up, kneel on top). CLIMB below
	"run_rifle_aim": true,          # Mixamo run while holding a rifle and aiming, 0.73 s, in place (added 2026-11-26)
}
## Clips that become AnimationTree states (every one is wrapped in a time-scale node: speed matching).
const STATE_ALIASES: Array[String] = [
	"crouch_walk_back", "crouch_walk_back_right", "crouch_walk_right", "crouch_strafe_left",
	"injured_idle", "injured_walk", "running_slide", "run_rifle_aim",
	"cover_enter", "cover_idle", "hang_to_crouch",
]
## Mixamo files that are already in assets/animations but NOT loaded yet (loading every clip costs start-up time and the game does not play
## them yet). To use one: move it into CLIPS above (name -> loops?) and play it with Player._play_clip([name]).
##   (run_stop / run_stop_rifle / run_stop_rifle_aim are loaded now, see player/movement/MoveTransitions.gd)
##   hang_to_crouch (Braced Hang To Crouch)           climbing up from a ledge hang
##   turning, injured_turn_left, injured_turn_right, injured_back_turn_right
##   walk_forward_left, walk_right, walking_backwards  (walking with a weapon)
const UNLOADED_FILES: Array[String] = [
	"turning",
	"injured_turn_left", "injured_turn_right", "injured_back_turn_right",
	"walk_forward_left", "walk_right", "walking_backwards",
]
## Clips that must start at once (no state hold), like jump / roll.
const URGENT_STATES: Array[String] = ["running_slide", "cover_enter", "cover_idle", "hang_to_crouch"]

# ------------------------------------------------------------------ tuning
## Real ground speed (m/s, Y Bot size) of the stance foot of each clip. Measured with tools/test_movement.gd (forward kinematics,
## same method as AnimationCatalog.MEASURED_FOOT_SPEEDS; its raw readings are about 8 % high on the old clips, so x0.92 here).
## AnimationCatalog copies these into natural_speeds, which Player.gd uses to match the animation speed to the body speed.
const FOOT_SPEEDS: Dictionary = {
	"crouch_walk_back": 1.86,
	"crouch_walk_back_right": 1.90,
	"crouch_walk_right": 1.87,
	"crouch_strafe_left": 1.03,
	"injured_walk": 1.16,
	"run_rifle_aim": 4.9,   # ESTIMATE, not measured (same as sprint_speed / fast_run). If the feet slide, adjust this number.
}
## Crouch: direction in the character's space (x = right, y = back; forward is "sneak_walk") -> clip.
const CROUCH_DIRS: Array = [
	[Vector2(0.0, -1.0), "sneak_walk"],
	[Vector2(-1.0, 0.0), "crouch_strafe_left"],
	[Vector2(1.0, 0.0), "crouch_walk_right"],
	[Vector2(0.0, 1.0), "crouch_walk_back"],
	[Vector2(0.707, 0.707), "crouch_walk_back_right"],
]
const INJURED_BELOW: float = 0.35      # health fraction where the injured gait starts ...
const INJURED_ABOVE: float = 0.45      # ... and where it ends again (hysteresis, no flicker)
const INJURED_SPEED: float = 1.15      # m/s cap while injured = the real foot speed of "injured_walk" (feet do not slide)
const SLIDE_MIN_SPEED: float = 4.0     # m/s needed to start a slide (run, not walk)
const SLIDE_START_SPEED: float = 6.5   # m/s at the start of the slide
const SLIDE_END_SPEED: float = 1.2     # m/s at the end
const SLIDE_TIME: float = 1.15         # seconds the slide lasts (the clip is 1.53 s; it is sped up to fit)
const SLIDE_COOLDOWN: float = 1.2
const SLIDE_AIR_ABORT: float = 0.25    # seconds in the air that cancel the slide (slid off a ledge)

# climb: stand in front of an obstacle up to CLIMB_MAX_H (2 m) and press jump twice -> hang on the edge, pull up, kneel on top.
const CLIMB_MIN_H: float = 0.5         # lower than this: jump / kerb
const CLIMB_MAX_H: float = 3.0         # metres (real, not scaled by the skin)
const CLIMB_REACH: float = 1.6         # how far ahead of the body the wall is searched (x skin scale)
const CLIMB_MIN_DEPTH: float = 0.45    # the top must be at least this deep to kneel on
const CLIMB_DOUBLE_WINDOW: float = 0.45   # seconds between the two presses (Player.gd measures it)
const CLIMB_COOLDOWN: float = 0.6
const CLIMB_SPEED: float = 0.95        # playback speed of the pull-up clip
const CLIMB_LEAD: float = 0.26         # seconds of the jump-up that gets the hands to a high ledge
const CLIMB_AIR_MAX: float = 0.6       # the 2nd press may come while the first jump is still in the air (seconds after take-off)
## Numbers measured from assets/animations/hang_to_crouch.fbx (Y Bot size, clip units, every 0.1 s): hips height, hips forward travel,
## lowest ankle height. The clip is a 1.76 m ledge: hands on the edge at the start, kneeling on top at the end (soles at ~1.76).
const CLIMB_HIPS_Y: PackedFloat32Array = [0.63, 0.74, 1.01, 1.34, 1.61, 1.83, 1.97, 2.07, 2.16, 2.23, 2.24, 2.18]
const CLIMB_HIPS_Z: PackedFloat32Array = [0.02, -0.07, 0.03, 0.12, 0.16, 0.17, 0.18, 0.22, 0.31, 0.41, 0.50, 0.56]
const CLIMB_FEET_Y: PackedFloat32Array = [0.31, 0.19, 0.32, 0.67, 0.87, 1.04, 1.22, 1.43, 1.71, 1.91, 1.84, 1.84]
const CLIMB_STEP: float = 0.1
const CLIMB_TOP: float = 1.76          # clip height of the surface it kneels on
const CLIMB_EDGE_Z: float = 0.36       # clip forward position of the wall edge
const CLIMB_SOLE: float = 0.10         # ankle bone height above the sole
const CLIMB_HANG_RAISE: float = 0.19   # the hang is drawn this much higher so the fingers are over the edge (fades while pulling up)
const HAND_ON_SURFACE: float = 0.06    # wrist height above the top surface while the hands push up (clip units; was missing -> parse error; ESTIMATE, adjust if the hands float or sink)
# cover (only with a weapon in hand): crouch button facing a wall closer than COVER_REACH -> run to it and stand with the back against it.
const COVER_REACH: float = 2.2
const COVER_STANDOFF: float = 0.45     # distance of the capsule centre from the wall at the end of the run
const COVER_LEAVE_DELAY: float = 0.5   # seconds before the move stick leaves the cover

var _p: Node            # the Player
var _saved_mask: int = 0
var _covering: bool = false
var _cover_phase: int = 0   # 0 = running in (cover_enter), 1 = standing in cover (cover_idle)
var _cover_t: float = 0.0
var _cover_len: float = 1.0
var _cover_dir: Vector3 = Vector3.FORWARD
var _cover_dist: float = 0.0
var _cover_prev: float = 0.0
var _hand_ik: SkeletonModifier3D = null
var _climbing: bool = false
var _climb_t: float = 0.0          # seconds since the climb started (lead included)
var _climb_clip_t0: float = 0.0    # clip time the pull-up starts at (later for a low ledge)
var _climb_lead: float = 0.0
var _climb_total: float = 1.0
var _climb_dir: Vector3 = Vector3.FORWARD
var _climb_edge: Vector3 = Vector3.ZERO     # world point on the top edge (xz of the wall face, y = top)
var _climb_start: Vector3 = Vector3.ZERO    # feet at the start
var _climb_stand: Vector3 = Vector3.ZERO    # where the player stands at the end (on top)
var _climb_depth: float = 0.0
var _climb_cool: float = 0.0
var _climb_s: float = 1.0
var _climb_end_dy: float = 0.0     # drawn-body offset (m, negative) at the end of the pull-up
var _climb_settle: float = 0.0     # seconds left of the smooth hand-over from the kneel pose to the standing pose
const CLIMB_SETTLE: float = 0.55     # = the idle crossfade time in PlayerAnimTree._xfade_for (must match, see step())
var _airborne_t: float = 0.0
var _injured: bool = false
var _sliding: bool = false
var _slide_t: float = 0.0
var _slide_dir: Vector3 = Vector3.ZERO
var _slide_cool: float = 0.0
var _air_t: float = 0.0


func setup(player: Node) -> void:
	_p = player


func reset() -> void:
	_climb_settle = 0.0
	_end_climb()
	_covering = false
	if _sliding:
		_end_slide()
	_sliding = false
	_injured = false


func has_clip(alias: String) -> bool:
	return _p != null and not String(_p.call("_find_clip", [alias])).is_empty()


# ------------------------------------------------------------------ crouch directions
## Clip alias for crouch-walking along `input_local` (travel direction in the character's space, x right, z back).
## Falls back to "sneak_walk" when the matching clip was not loaded.
func crouch_clip(input_local: Vector3) -> String:
	var dir := Vector2(input_local.x, input_local.z)
	if dir.length_squared() < 0.0001:
		return "sneak_walk"
	dir = dir.normalized()
	var best: String = "sneak_walk"
	var best_dot: float = -2.0
	for entry in CROUCH_DIRS:
		var d: float = dir.dot(entry[0] as Vector2)
		if d > best_dot and (entry[1] == "sneak_walk" or has_clip(entry[1])):
			best_dot = d
			best = entry[1]
	return best


# ------------------------------------------------------------------ injured gait
func is_injured() -> bool:
	# The limp starts only when Player.limping is set (more than 4 bullets on the legs); health level no longer matters.
	if _p == null:
		return false
	var h: Object = _p.get("health")
	if h == null or bool(h.get("is_dead")) or not bool(_p.get("limping")) or not has_clip("injured_walk"):
		_injured = false
		return false
	_injured = true
	return true


## Ground speed limit (m/s) for `wanted` this frame (the injured limp is slow).
func speed_cap(wanted: float) -> float:
	return minf(wanted, INJURED_SPEED) if _injured else wanted


# ------------------------------------------------------------------ slide
func is_sliding() -> bool:
	return _sliding


## Called when the crouch button is pressed. True = a slide started (Player.gd then does NOT toggle the crouch).
func try_slide() -> bool:
	if _p == null or _sliding or _climbing or _slide_cool > 0.0 or not has_clip("running_slide"):
		return false
	if not _p.is_on_floor() or bool(_p.get("_is_crouched")) or bool(_p.get("_rolling")) or bool(_p.get("swimming")):
		return false
	if bool(_p.get("_knocked")) or bool(_p.get("_dead")) or bool(_p.get("car_busy")):
		return false
	var v: Vector3 = _p.velocity
	var flat := Vector3(v.x, 0.0, v.z)
	if flat.length() < SLIDE_MIN_SPEED:
		return false
	_slide_dir = flat.normalized()
	_slide_t = 0.0
	_air_t = 0.0
	_sliding = true
	_p.call("set_crouched", true)   # smaller capsule + lower camera for the whole slide
	GameSfx.play(_p, "player_slide")   # recorded scrape (audio/sfx/player/slide.ogg); silent if the file is missing
	var clip_len: float = float(_p.call("_play_clip", ["running_slide"]))
	if clip_len > 0.0:
		_p.call("_set_time_scale", &"running_slide", clip_len / SLIDE_TIME)
	return true


func _end_slide() -> void:
	_sliding = false
	_slide_cool = SLIDE_COOLDOWN
	_p.call("set_crouched", false)   # stays crouched by itself when there is no headroom; the crouch walk takes over


## Called every physics frame BEFORE the ground logic. True = the slide owns the body this frame.
func step(delta: float, move_input: Vector2, jump_pressed: bool) -> bool:
	_slide_cool = maxf(0.0, _slide_cool - delta)
	_climb_cool = maxf(0.0, _climb_cool - delta)
	if _p == null:
		return false
	_airborne_t = 0.0 if _p.is_on_floor() else _airborne_t + delta
	if _climb_settle > 0.0:
		if _climbing or bool(_p.get("_rolling")) or bool(_p.get("_knocked")) or bool(_p.get("_dead")) or bool(_p.get("swimming")):
			_climb_settle = 0.0
			if not _climbing:
				_p.set("_roll_visual_dy", 0.0)
		else:
			_climb_settle = maxf(0.0, _climb_settle - delta)
			# LINEAR on purpose: the pose crossfades kneel -> idle linearly over the same time, and the hips' world height is
			# (1-w)*kneel + w*idle + offset; only a linear offset keeps it a straight line (smoothstep made the body dip, then pop up).
			var kk: float = 1.0 - _climb_settle / CLIMB_SETTLE
			_p.set("_roll_visual_dy", lerpf(_climb_end_dy, 0.0, kk))
	if _climbing:
		return _step_climb(delta)
	if _covering:
		return _step_cover(delta, move_input, jump_pressed)
	if not _sliding:
		return false
	if bool(_p.get("_knocked")) or bool(_p.get("_dead")) or bool(_p.get("car_busy")) or bool(_p.get("swimming")):
		_end_slide()
		return false
	_slide_t += delta
	if _slide_t >= SLIDE_TIME or jump_pressed:
		_end_slide()
		return false
	var k: float = _slide_t / SLIDE_TIME
	var speed: float = lerpf(SLIDE_START_SPEED, SLIDE_END_SPEED, k * k)   # fast at first, then drags
	var vy: float = _p.velocity.y
	if _p.is_on_floor():
		_air_t = 0.0
		vy = -1.0   # keeps the body glued to the ground / slopes
	else:
		_air_t += delta
		vy -= float(_p.get("gravity")) * delta
		if _air_t > SLIDE_AIR_ABORT:
			_end_slide()
			return false
	_p.velocity = Vector3(_slide_dir.x * speed, vy, _slide_dir.z * speed)
	_p.move_and_slide()
	return true


# ------------------------------------------------------------------ helpers (cover)
# AnimationCatalog preloads this file, so naming it here directly made a cyclic reference (this script failed to compile ->
# "Nonexistent function 'new' in base 'GDScript'" in PlayerSetup). It is loaded lazily at run time instead.
static var _catalog: GDScript = null


static func _motion_progress(clip_name: String, t: float) -> float:
	if _catalog == null:
		_catalog = load("res://player/AnimationCatalog.gd") as GDScript
	return float(_catalog.call("motion_progress", clip_name, t))


func _busy() -> bool:
	if not _p.is_on_floor() or bool(_p.get("_rolling")) or bool(_p.get("swimming")):
		return true
	return bool(_p.get("_knocked")) or bool(_p.get("_dead")) or bool(_p.get("car_busy"))


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to)
	var excluded: Array[RID] = [_p.get_rid()]
	query.exclude = excluded
	query.collision_mask = int(_p.collision_mask)
	return _p.get_world_3d().direct_space_state.intersect_ray(query)


## The way the character looks, flat.
func _facing() -> Vector3:
	var b: Basis = _p.call("_character_basis")
	var f: Vector3 = b * Vector3.FORWARD
	f.y = 0.0
	return f.normalized() if f.length_squared() > 0.0001 else Vector3.FORWARD


func _face(dir: Vector3) -> void:
	var local: Vector3 = _p.global_basis.inverse() * dir
	_p.visual_root.rotation.y = atan2(local.x, local.z)


func _gravity_vy(delta: float) -> float:
	if _p.is_on_floor():
		return -1.0
	return _p.velocity.y - float(_p.get("gravity")) * delta


func is_climbing() -> bool:
	return _climbing


# ------------------------------------------------------------------ cover
func is_covering() -> bool:
	return _covering


## Crouch button. Not in cover: a wall ahead + a weapon in hand starts the cover (true). In cover: leaves it (true).
func try_cover() -> bool:
	if _covering:
		_covering = false
		return true
	if _p == null or _climbing or _sliding or _busy() or not has_clip("cover_enter") or not has_clip("cover_idle"):
		return false
	var weapons: Node = _p.get_node_or_null("Weapons")
	if weapons == null or not bool(weapons.get("equipped")):
		return false
	var s: float = float(_p.call("_skin_scale"))
	var dir: Vector3 = _facing()
	var from: Vector3 = _p.global_position + Vector3.UP * 1.0 * s
	var hit: Dictionary = _ray(from, from + dir * COVER_REACH * s)
	if hit.is_empty() or absf((hit["normal"] as Vector3).y) > 0.4:
		return false
	var d: float = ((hit["position"] as Vector3) - from).dot(dir)
	_cover_dist = maxf(0.0, d - COVER_STANDOFF * s)
	_cover_dir = dir
	_cover_t = 0.0
	_cover_prev = 0.0
	_cover_phase = 0
	_cover_len = float(_p.call("_play_clip", ["cover_enter"]))
	if _cover_len <= 0.0:
		return false
	_covering = true
	_p.call("_set_time_scale", &"cover_enter", 1.0)
	_face(dir)
	return true


func _step_cover(delta: float, move_input: Vector2, jump_pressed: bool) -> bool:
	if bool(_p.get("_knocked")) or bool(_p.get("_dead")) or bool(_p.get("car_busy")) or bool(_p.get("swimming")) or not _p.is_on_floor():
		_covering = false
		return false
	_cover_t += delta
	var step_len: float = 0.0
	if _cover_phase == 0:
		var now: float = _motion_progress("cover_enter", _cover_t) * _cover_dist
		step_len = maxf(0.0, now - _cover_prev)
		_cover_prev = now
		if _cover_t >= _cover_len:
			_cover_phase = 1
			_cover_t = 0.0
			_p.call("_play_clip", ["cover_idle"])
	else:
		if jump_pressed or (move_input.length() > 0.6 and _cover_t > COVER_LEAVE_DELAY):
			_covering = false
			return false
	var speed: float = step_len / maxf(delta, 0.0001)
	_p.velocity = Vector3(_cover_dir.x * speed, -1.0, _cover_dir.z * speed)
	_p.move_and_slide()
	return true


# ------------------------------------------------------------------ hand IK (player/movement/HandIKModifier.gd)
func _ik_ensure() -> bool:
	if _hand_ik != null and is_instance_valid(_hand_ik):
		return true
	var sk: Skeleton3D = _p.get("_target_skeleton") as Skeleton3D
	if sk == null:
		return false
	_hand_ik = HandIKModifier.new()
	_hand_ik.name = "HandIK"
	sk.add_child(_hand_ik)
	for i in sk.get_child_count():   # before PoseCache (it stores the final pose for the visible body), like FootIK
		if sk.get_child(i) is PoseCache:
			sk.move_child(_hand_ik, sk.get_child(i).get_index())
			break
	return true


## Both hands rest ON a surface: weight 0..1, wrist height, and the span along `dir` (from `origin`) they may use.
func _ik_surface(weight: float, y: float, origin: Vector3, dir: Vector3, min_u: float, max_u: float) -> void:
	if not _ik_ensure():
		return
	_hand_ik.set("surf", [weight > 0.0, weight > 0.0])
	_hand_ik.set("weight", [weight, weight])
	_hand_ik.set("surf_y", y)
	_hand_ik.set("surf_dir", dir)
	_hand_ik.set("surf_origin", origin)
	_hand_ik.set("surf_min", min_u)
	_hand_ik.set("surf_max", max_u)
	_hand_ik.set("char_right", dir.cross(Vector3.UP))


func _ik_off() -> void:
	if _hand_ik != null and is_instance_valid(_hand_ik):
		_hand_ik.set("weight", [0.0, 0.0])
		_hand_ik.set("surf", [false, false])


# ------------------------------------------------------------------ climb
func _clip_at(table: PackedFloat32Array, t: float) -> float:
	var k: float = clampf(t / CLIMB_STEP, 0.0, float(table.size() - 1))
	var i: int = mini(int(k), table.size() - 2)
	return lerpf(table[i], table[i + 1], k - float(i))


## Looks for a wall (<= CLIMB_MAX_H high, kneelable top) ahead. Returns {} or the data the climb needs.
func _find_climb() -> Dictionary:
	var s: float = float(_p.call("_skin_scale"))
	var feet: Vector3 = _p.global_position
	var facing: Vector3 = _facing()
	# the wall's height is measured from the GROUND, not from the feet: the 2nd press often comes while the first jump is still rising,
	# and a 0.7-1.0 m wall then looked too low (< CLIMB_MIN_H) so the climb never started and the player just jumped
	var gnd: Dictionary = _ray(feet + Vector3.UP * 0.1, feet + Vector3.DOWN * 1.6)
	var ground_y: float = (gnd["position"] as Vector3).y if not gnd.is_empty() else feet.y
	var best: Dictionary = {}
	var best_d: float = 1e9
	for ang in [0.0, 18.0, -18.0, 36.0, -36.0]:
		var d: Vector3 = facing.rotated(Vector3.UP, deg_to_rad(ang))
		for hgt in [0.3, 0.8, 1.3, 1.8, 2.3, 2.8]:
			var from: Vector3 = Vector3(feet.x, ground_y + hgt * s, feet.z)
			var hit: Dictionary = _ray(from, from + d * CLIMB_REACH * s)
			if hit.is_empty() or absf((hit["normal"] as Vector3).y) > 0.35:
				continue
			var dist: float = from.distance_to(hit["position"]) + absf(ang) * 0.004
			if dist < best_d:
				best_d = dist
				best = hit
	if best.is_empty():
		return {}
	var n := Vector3((best["normal"] as Vector3).x, 0.0, (best["normal"] as Vector3).z)
	if n.length() < 0.1:
		return {}
	var dir: Vector3 = (-n).normalized()
	var face: Vector3 = best["position"]
	var probe: Vector3 = face + dir * 0.1
	var top: Dictionary = _ray(Vector3(probe.x, ground_y + CLIMB_MAX_H + 0.5, probe.z), Vector3(probe.x, ground_y + 0.2 * s, probe.z))
	if top.is_empty() or (top["normal"] as Vector3).y < 0.7:
		return {}
	var top_y: float = (top["position"] as Vector3).y
	var h: float = top_y - ground_y
	if h < CLIMB_MIN_H * s or h > CLIMB_MAX_H + 0.05:
		return {}
	# how deep is the top (flat ground within 0.12 of top_y, along dir)
	var depth: float = 0.0
	var off: float = 0.1
	while off <= 1.3:
		var pt: Vector3 = face + dir * off
		var g: Dictionary = _ray(Vector3(pt.x, top_y + 0.5, pt.z), Vector3(pt.x, top_y - 0.15, pt.z))
		if g.is_empty() or absf((g["position"] as Vector3).y - top_y) > 0.12:
			break
		depth = off
		off += 0.1
	if depth < CLIMB_MIN_DEPTH * s:
		return {}
	var stand_off: float = clampf(0.45 * s, 0.25, depth - 0.1)
	var edge := Vector3(face.x, top_y, face.z)
	var stand: Vector3 = edge + dir * stand_off
	if _p.test_move(Transform3D(_p.global_transform.basis, stand + Vector3.UP * 0.06), Vector3.ZERO):
		return {}   # no room to stand up there
	return {"dir": dir, "edge": edge, "stand": stand, "top_y": top_y, "h": h, "depth": depth}


## Jump pressed twice (Player.gd: `double`) in front of a wall up to 2 m: climb it. True = the climb started (Player.gd does not jump).
func try_climb(double: bool, auto: bool = false) -> bool:
	if _p == null or not (double or auto) or _climbing or _covering or _sliding or _climb_cool > 0.0 or not has_clip("hang_to_crouch"):
		return false
	if bool(_p.get("_rolling")) or bool(_p.get("swimming")) or bool(_p.get("_knocked")) or bool(_p.get("_dead")) or bool(_p.get("car_busy")):
		return false
	if not _p.is_on_floor() and _airborne_t > CLIMB_AIR_MAX:
		return false
	var flat := Vector3(_p.velocity.x, 0.0, _p.velocity.z)
	if flat.length() > 3.5 and not auto:
		return false
	var info: Dictionary = _find_climb()
	if info.is_empty():
		return false
	var s: float = float(_p.call("_skin_scale"))
	_climb_s = s
	_climb_dir = info["dir"]
	_climb_edge = info["edge"]
	_climb_stand = info["stand"]
	_climb_depth = float(info["depth"])
	_climb_start = _p.global_position
	var top_y: float = float(info["top_y"])
	# the clip is a 1.76 m ledge: for a lower one it starts later (the feet of the clip must not be under the ground)
	var origin_y: float = top_y - CLIMB_TOP * s   # world height of the clip's floor when the hang is not raised
	_climb_clip_t0 = 0.0
	var t: float = 0.0
	while t < 0.6:
		if origin_y + CLIMB_HANG_RAISE * s + (_clip_at(CLIMB_FEET_Y, t) - CLIMB_SOLE) * s >= _climb_start.y - 0.02:
			break
		t += 0.02
	_climb_clip_t0 = t
	var hang_feet: float = origin_y + CLIMB_HANG_RAISE * s + (_clip_at(CLIMB_FEET_Y, t) - CLIMB_SOLE) * s
	var gap: float = hang_feet - _climb_start.y
	_climb_lead = clampf(CLIMB_LEAD + 0.22 * maxf(gap - 0.8, 0.0), CLIMB_LEAD, 0.75) if gap > 0.12 else 0.12
	var clip_len: float = float(_p.call("_play_clip", ["hang_to_crouch"]))
	if clip_len <= 0.0:
		return false
	_set_clip_start(&"hang_to_crouch", _climb_clip_t0)
	_p.call("_set_time_scale", &"hang_to_crouch", CLIMB_SPEED)
	_climb_total = _climb_lead + (clip_len - _climb_clip_t0) / CLIMB_SPEED
	_climb_t = 0.0
	_climbing = true
	_saved_mask = int(_p.collision_mask)
	_p.collision_mask = 0
	_p.velocity = Vector3.ZERO
	_face(_climb_dir)
	return true


## The state's clip starts `offset` seconds in (a low ledge skips the part of the clip below the ground).
func _set_clip_start(state: StringName, offset: float) -> void:
	var tree: AnimationTree = _p.get("_anim_tree") as AnimationTree
	if tree == null or tree.tree_root == null:
		return
	var machine: AnimationNodeStateMachine = tree.tree_root as AnimationNodeStateMachine
	if machine == null or not machine.has_node(state):
		return
	var wrap: AnimationNodeBlendTree = machine.get_node(state) as AnimationNodeBlendTree
	if wrap == null:
		return
	var anim_node: AnimationNodeAnimation = wrap.get_node(&"bs") as AnimationNodeAnimation
	if anim_node != null:
		anim_node.start_offset = offset


func _step_climb(delta: float) -> bool:
	if bool(_p.get("_knocked")) or bool(_p.get("_dead")) or bool(_p.get("car_busy")) or bool(_p.get("swimming")):
		_end_climb()
		return false
	var s: float = _climb_s
	_climb_t += delta
	var edge: Vector3 = _climb_edge
	var top_y: float = edge.y
	var origin_y: float = top_y - CLIMB_TOP * s
	var f: float = clampf(_climb_t / _climb_total, 0.0, 1.0)
	var hang_pos: Vector3
	var vis_origin_y: float   # where the clip's floor is drawn
	var cap: Vector3
	var tc: float = _climb_clip_t0   # clip time now
	var hw: float = 1.0
	if _climb_t < _climb_lead:
		# jump-up: from where the body stands to the hang
		var k: float = smoothstep(0.0, 1.0, _climb_t / maxf(_climb_lead, 0.01))
		var hz: float = _clip_at(CLIMB_HIPS_Z, _climb_clip_t0)
		var hang_xz: Vector3 = edge + _climb_dir * (hz - CLIMB_EDGE_Z - 0.02) * s
		var hang_y: float = origin_y + CLIMB_HANG_RAISE * s
		cap = Vector3(lerpf(_climb_start.x, hang_xz.x, k), lerpf(_climb_start.y, hang_y, k), lerpf(_climb_start.z, hang_xz.z, k))
		vis_origin_y = cap.y
		# the visible body: standing pose blends to the hang, so its feet follow the capsule until the hang is reached
		vis_origin_y = lerpf(_climb_start.y, hang_y, k)
		hw = k
	else:
		tc = _climb_clip_t0 + (_climb_t - _climb_lead) * CLIMB_SPEED
		var hz2: float = _clip_at(CLIMB_HIPS_Z, tc)
		var raise: float = CLIMB_HANG_RAISE * s * (1.0 - smoothstep(0.0, 0.6, tc))
		hang_pos = edge + _climb_dir * (hz2 - CLIMB_EDGE_Z - 0.02) * s
		vis_origin_y = origin_y + raise
		cap = Vector3(hang_pos.x, vis_origin_y, hang_pos.z)
		hw = 1.0 - smoothstep(0.92, 1.1, tc)
	# the capsule glides to the standing spot over the last part (and the drawn body follows it down to the ground)
	var fin: float = smoothstep(0.82, 1.0, f)
	var cap_y: float = lerpf(_climb_start.y, top_y, smoothstep(0.0, 1.0, f))
	var cap_pos := Vector3(cap.x, cap_y, cap.z).lerp(_climb_stand, fin)
	cap_pos.y = lerpf(cap_y, top_y, fin)
	_p.global_position = cap_pos
	_p.velocity = Vector3.ZERO
	# The clip's own hips already climb the wall (clip floor = top - 1.76 m): the drawn body must keep that floor until the clip is over,
	# otherwise the kneeling pose is lifted ~1.7 m above the capsule at the very end. The settle (below) lowers the offset while the pose blends to idle.
	var vis_y: float = vis_origin_y
	_climb_end_dy = vis_y - top_y
	_p.set("_roll_visual_dy", vis_y - cap_pos.y)
	# hands: over the edge while hanging, then flat on the top while pushing up
	var on_top: float = smoothstep(0.1, 0.55, tc)
	var wrist_y: float = top_y + lerpf(-0.10, HAND_ON_SURFACE, on_top) * s
	_ik_surface(hw, wrist_y, edge, _climb_dir, -0.03 * s, maxf(0.12, _climb_depth - 0.1))
	if _climb_t >= _climb_total:
		_p.global_position = _climb_stand
		_end_climb()
		_climb_settle = CLIMB_SETTLE   # the drawn body rises smoothly from the kneel pose to the standing one (see step)
		_p.set("_roll_visual_dy", _climb_end_dy)
		_p.velocity = Vector3.ZERO
		return false
	return true


func _end_climb() -> void:
	if not _climbing:
		return
	_climbing = false
	_climb_cool = CLIMB_COOLDOWN
	_p.collision_mask = _saved_mask
	if _climb_settle <= 0.0:
		_p.set("_roll_visual_dy", 0.0)
	_ik_off()
