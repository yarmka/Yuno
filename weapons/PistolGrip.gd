extends RefCounted
## Beretta 92: model fit + carried/aimed pose (same idea as RpgGrip.gd / SniperGrip.gd).
## The GLB is already in metres, muzzle = +Z, up = +Y. It carries its own arm bones (L_arm/L_wrist/R_arm/R_wrist + fingers) that act as hand targets,
## so the hands are solved exactly like the M4's (gun_skel mode), only the bone names differ (WeaponArmIK._ids handles both naming schemes).
## Tune here: SCALE (overall size; the model's shoulder->wrist is 0.58 m, Y Bot's arm 0.55 m), MUZZLE (flash / bullet origin),
## LOW_READY_POS (carried, relaxed) and AIM_POS (aiming) = offset of the model's shoulder line from the player's shoulder line, in aim space (-Z = forward).

const SCALE := 1.15    # model size (was 0.95: looked small). AIM_POS.z is derived from it: 0.5575 * SCALE - 0.45 keeps the wrists 0.45 m in front of the shoulders
const MUZZLE := Vector3(0.0, 0.112, 0.372)   # front face of the slide, model space (m)
const LOW_READY_POS := Vector3(0.05, -0.15, 0.04)
const AIM_POS := Vector3(0.10, 0.02, 0.19)
const REST_ROLL_DEG := 0.0
const REST_YAW_DEG := 0.0


static func apply(ik: WeaponArmIK) -> void:
	ik.grip_mode = false
	ik.grip_clear = {}
	ik.muzzle_local = MUZZLE
