extends RefCounted
## Hand grip data for the RPG-7 (the model has no arm bones, so the hands go to fixed poses).
## All positions are in the RPG model's local space (metres, BEFORE the rig scale), muzzle = +Z, up = +Y, right side = -X.
## The poses are taken from the M4 model's own hands (same Y Bot finger/palm frames), moved onto the RPG:
##  - R: pistol grip (the grip under the trigger)  - L: the tube just in front of the front grip.
## Tune here: GRIP_R / GRIP_L_TUBE move the hands, SCALE resizes the rocket launcher.

const SCALE := 2.0
## shoulder rest point on the tube axis (the tube turns around it, like the M4 butt)
const ANCHOR := Vector3(0.0, 0.0775, -0.0525)
const MUZZLE := Vector3(0.0, 0.0775, 0.24)
## where the right hand goes on the pistol grip, and where the left hand goes on the tube (Z only)
const GRIP_R := Vector3(0.0, 0.041, 0.0825)
const GRIP_L_TUBE := Vector3(0.0, 0.0775, 0.15)
## RPG on the shoulder next to the neck (x = sideways from the neck, y = height above the shoulder line).
## carried (low ready) and aiming poses, relative to the shoulder mid-point (aim space: x right, y up, -z forward)
const LOW_READY_POS := Vector3(0.23, 0.20, -0.05)
## while aiming the launcher sits lower and further to the right than the carry pose, so the back of the tube is NOT on the screen centre
## (tune: x bigger = more to the right, y smaller = lower)
const AIM_POS := Vector3(0.25, 0.19, -0.06)   # فوق الكتف الأيمن، بعيداً عن الرأس (x أكبر = أبعد عن الوجه)
const REST_ROLL_DEG := 0.0
const REST_YAW_DEG := 0.0

const HANDS := {
	"R": {
		"pos": Vector3(-0.0133, 0.0536, 0.0271),
		"pole": Vector3(-0.0480, 0.0064, -0.0768),
		"frame": Basis(Vector3(0.2023, 0.9791, 0.0211), Vector3(-0.0814, -0.0046, 0.9967), Vector3(0.9759, -0.2033, 0.0788)),
		"curl": [[0.0668, 0.1991, 1.4421], [0.9306, 1.2061, 1.0174], [0.9749, 1.0834, 1.0685], [0.8745, 1.1524, 1.1191]],
	},
	"L": {
		"pos": Vector3(0.0311, 0.0517, 0.0996),
		"pole": Vector3(0.0931, -0.0206, 0.0219),
		"frame": Basis(Vector3(0.7487, 0.3700, 0.5500), Vector3(-0.5596, -0.0918, 0.8236), Vector3(0.3553, -0.9245, 0.1383)),
		"curl": [[-0.3344, -1.3327, -0.844], [-1.1685, -0.8222, -0.5013], [-1.1255, -0.809, -0.7028], [-1.3787, -0.5423, -0.5987]],
	},
}


static func apply(ik: WeaponArmIK) -> void:
	ik.grip_mode = true
	ik.grip_scale = SCALE
	ik.grip_anchor = ANCHOR
	ik.grip_muzzle = MUZZLE
	ik.grip_hands = HANDS
	ik.grip_back = Vector3(0.0, 0.0775, -0.239)   # butt end of the tube
	ik.grip_clear = {"Head": 0.23, "Neck": 0.16, "LeftShoulder": 0.15, "RightShoulder": 0.15}   # bone radius + tube radius (+ margin)
