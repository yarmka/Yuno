extends RefCounted
## Base class of every new movement module (FootIK, LocomotionPhysics, MoveTransitions, BalanceSystem).
## A module owns ONE system, keeps its own state, and talks to the player only through the hooks below.
## Override only what you need; every hook is optional and does nothing by default.
##
## How a module is written:
##     extends "res://player/movement/MovementModule.gd"
##     func _on_setup() -> void: ...
##     func physics_step(delta: float) -> void: ...
## and is registered in MovementHub._register_modules().

var _p: Node                 # the Player
var module_name: String = ""
var enabled: bool = true


func setup(player: Node, name_: String, is_enabled: bool) -> void:
	_p = player
	module_name = name_
	enabled = is_enabled
	_on_setup()


## Called once after the player is ready (build modifiers, cache bones, ...).
func _on_setup() -> void:
	pass


## Every physics tick, after the old MovementSystem had its turn and before the normal ground movement runs.
## Only called while enabled and the player is alive and not driving / swimming.
func physics_step(_delta: float) -> void:
	pass


## On the ground only: the ground velocity of this tick is computed, move_and_slide() has not run yet. Change `_p.velocity` here.
## `world_dir` = the direction the stick asks for in world space (zero vector without input).
func velocity_step(_delta: float, _on_floor: bool, _world_dir: Vector3) -> void:
	pass


## Inside Player._update_animation (on the ground): return true when the module plays its own clip this frame; Player then skips its
## normal choice of animation.
func animation_step(_delta: float) -> bool:
	return false


## Just before the animation state machine travels from one state to another: adjust the crossfade here.
func before_travel(_from_state: StringName, _to_state: StringName) -> void:
	pass


## A module that computes the torso lean returns true here and fills lean_target(); Player then skips its own lean code.
func provides_lean() -> bool:
	return false


## x = forward lean, y = side lean (radians; positive = forward / to the character's right). `basis` is the character's basis.
func lean_target(_basis: Basis, _no_speed_lean: bool) -> Vector2:
	return Vector2.ZERO


## Multiplier of the body yaw step in Player (1 = unchanged). Heavier turns return a value below 1.
func turn_rate_scale() -> float:
	return 1.0


## Extra torso lean in radians (+ = forward) added to the lean target by LocomotionPhysics.
func lean_extra() -> float:
	return 0.0


## The local player was hit by a bullet: zone = head / chest / abdomen / arm / leg, dir = the way the bullet travels (world), amount = damage.
func on_hit(_zone: String, _dir: Vector3, _amount: float) -> void:
	pass


## Every rendered frame (from Player._process), for visual-only work (poses, IK, blends).
func frame_step(_delta: float) -> void:
	pass


## Respawn / new round / teleport: drop every running effect and return to a clean state.
func reset() -> void:
	pass


## The module was switched off at run time: undo anything it is still applying to the body or the skeleton.
func on_disabled() -> void:
	pass
