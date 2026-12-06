extends RefCounted
class_name NpcCatalog
## Section 1 of the city-life update: the data of the citizen NPCs (no behaviour yet, that comes in the next sections).
## Models: assets/npc/npc_01..04.glb  (Mixamo characters Remy, Ch31, Ch07, Ch41, reduced: ~3k vertices, 1024 px atlas, 4 surfaces: skin / hair / top / bottom)
##   - ONE mesh + ONE 1024x512 JPEG atlas per citizen (body + head/hair merged) = 1 draw call each, 1.2k-1.9k vertices
##   - rigged on a 22-bone Mixamo-named skeleton (Hips, Spine..Head, Arms, Legs, Feet; no fingers), A-pose rest, identity bone rotations
##   - 1 unit = 1 metre, the character faces +Z, height 1.64 - 1.79 m
## Animations (all Mixamo clips on the player's skeleton; the NPC copies the pose with the same method as player/SwatRetarget.gd):
##   walk  = res://assets/animations/npc_walk.fbx   (Walking.fbx, all citizens)
##   jog   = res://assets/animations/npc_jog.fbx    (Jogging.fbx, WOMEN only)
##   idle  = the player's "idle" clip           (all citizens)
##   run   = the player's "slow_run" clip       (MEN only; change RUN_CLIP_MEN to "fast_run" for the player's sprint)

const DIR := "res://assets/npc/"
const WALK_FBX := "res://assets/animations/npc_walk.fbx"
const JOG_FBX := "res://assets/animations/npc_jog.fbx"

const IDLE_CLIP := "idle"          # clip of AnimationCatalog (the player's idle)
const RUN_CLIP_MEN := "slow_run"   # clip of AnimationCatalog (the player's run)

## id -> gender ("m" / "f"). Women: 02, 05, 07, 09, 13, 14.
const CITIZENS: Dictionary = {
	1: "m",   # Remy
	2: "m",   # Ch31 (sweater)
	3: "f",   # Ch07 (suit, heels)
	4: "f",   # Ch41 (coat)
}

const BONES: Array[String] = ["Hips", "Spine", "Spine1", "Spine2", "Neck", "Head",
	"LeftShoulder", "LeftArm", "LeftForeArm", "LeftHand", "RightShoulder", "RightArm", "RightForeArm", "RightHand",
	"LeftUpLeg", "LeftLeg", "LeftFoot", "LeftToeBase", "RightUpLeg", "RightLeg", "RightFoot", "RightToeBase"]


static func path_of(id: int) -> String:
	return DIR + "npc_%02d.glb" % id


static func is_female(id: int) -> bool:
	return String(CITIZENS.get(id, "m")) == "f"


## Name of the "fast" clip of this citizen: women jog (Jogging.fbx), men run like the player.
static func fast_clip(id: int) -> String:
	return "jog" if is_female(id) else RUN_CLIP_MEN


static func ids() -> Array:
	var a: Array = CITIZENS.keys()
	a.sort()
	return a
