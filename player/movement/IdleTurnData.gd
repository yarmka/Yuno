extends RefCounted
class_name IdleTurnData
## Data of the in-place turn clips (section 8: IdleTurn.gd). No dependencies, so AnimationCatalog, the animation tree and the module can all use it.
##
## Two Mixamo clips: Left_Turn.fbx (~122 deg, 0.93 s) and Right_Turn.fbx (~96 deg, 1.0 s). AnimationCatalog strips the hips yaw out of them
## (the body root is turned by code instead, exactly along the clip's own yaw curve = no foot slide) and cuts SHORT variants of each:
##     idle_turn_left_s1 / _s2 / _s3  =  30 % / 55 % / 80 % of the turn,   idle_turn_left  =  the whole clip   (same for _right)
## IdleTurn.gd then picks the variant that matches the heading error, so a small stick change gives a short turn and a big one a full turn.

const T = preload("res://player/movement/MovementTuning.gd")

## clip name -> loops?   (files: res://assets/animations/<FILES[name]>.fbx)
## "armed_*" = the same turns with a weapon in hands. Only the LEFT one has a file (Armed_Left_Turn.fbx); the right one is that clip MIRRORED
## when the library is built (see MIRRORS, AnimationCatalog._mirror_animation).
const CLIPS: Dictionary = {"idle_turn_left": false, "idle_turn_right": false, "idle_turn_armed_left": false, "idle_turn_armed_right": false}
const FILES: Dictionary = {"idle_turn_left": "Left_Turn", "idle_turn_right": "Right_Turn", "idle_turn_armed_left": "Armed_Left_Turn"}
## clip name -> the clip it is a mirror image of (its file is the source's file)
const MIRRORS: Dictionary = {"idle_turn_armed_right": "idle_turn_armed_left"}
## "side" keys: also the keys of AnimationCatalog.turn_yaw / turn_variants. "armed_" + left / right = with a weapon.
const SIDES: Array[String] = ["left", "right", "armed_left", "armed_right"]
## Where the short variants end: share of the clip's total yaw.
const FRACTIONS: Array[float] = [0.30, 0.55, 0.80]
const TAIL: float = 0.04   # seconds kept after the cut point

const STATE_ALIASES: Array[String] = [
	"idle_turn_left", "idle_turn_left_s1", "idle_turn_left_s2", "idle_turn_left_s3",
	"idle_turn_right", "idle_turn_right_s1", "idle_turn_right_s2", "idle_turn_right_s3",
	"idle_turn_armed_left", "idle_turn_armed_left_s1", "idle_turn_armed_left_s2", "idle_turn_armed_left_s3",
	"idle_turn_armed_right", "idle_turn_armed_right_s1", "idle_turn_armed_right_s2", "idle_turn_armed_right_s3",
]


static func base_clip(side: String) -> String:
	return "idle_turn_" + side


## k = 1..FRACTIONS.size() = short variant, anything else = the whole clip.
static func variant_clip(side: String, k: int) -> String:
	return base_clip(side) if k < 1 or k > FRACTIONS.size() else "%s_s%d" % [base_clip(side), k]


static func is_state(state: StringName) -> bool:
	return String(state).begins_with("idle_turn_")


## Crossfade time of a transition that involves a turn state, or -1.0 when the transition has nothing to do with turns.
static func xfade(from_state: StringName, to_state: StringName) -> float:
	if is_state(to_state):
		return T.IDLE_TURN_XFADE_IN
	if is_state(from_state):
		return T.IDLE_TURN_XFADE_OUT
	return -1.0
