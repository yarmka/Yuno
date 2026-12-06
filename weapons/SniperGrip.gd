extends RefCounted
## Barrett M82 sniper: hand grips + model fit (same system as RpgGrip.gd).
## The GLB is wrapped by WeaponController (_make_sniper) so that its local space is: metres, muzzle = +Z, up = +Y, butt pad at z = 0.
## Tune here: SCALE (overall size), ANCHOR (shoulder rest), HANDS (R = rear grip, L = under the forend), LOW_READY_POS / AIM_POS.

## GLB units -> metres (the raw model is ~3288 units long; 0.00044 makes it 1.45 m)
const K := 0.00044
const GLB_BUTT_Y := -1217.0     # butt pad end of the raw model
const GLB_AXIS_Z := 68.0        # height of the barrel axis in the raw model
const SCALE := 0.7

const ANCHOR := Vector3(0.0, 0.0, 0.07)
const MUZZLE := Vector3(0.0, 0.0, 1.45)
const LOW_READY_POS := Vector3(0.10, -0.12, -0.06)
const AIM_POS := Vector3(0.19, 0.0, -0.10)
const REST_ROLL_DEG := 0.0
const REST_YAW_DEG := 0.0

const HANDS := {
	"R": {
		"pos": Vector3(-0.0133, -0.125, 0.355),
		"pole": Vector3(-0.0833, -0.215, 0.145),
		"frame": Basis(Vector3(0.2023, 0.9791, 0.0211), Vector3(-0.0814, -0.0046, 0.9967), Vector3(0.9759, -0.2033, 0.0788)),
		"curl": [[0.0668, 0.1991, 1.4421], [0.9306, 1.2061, 1.0174], [0.9749, 1.0834, 1.0685], [0.8745, 1.1524, 1.1191]],
	},
	"L": {
		"pos": Vector3(0.0311, -0.03, 0.60),
		"pole": Vector3(0.1551, -0.175, 0.445),
		"frame": Basis(Vector3(0.7487, 0.3700, 0.5500), Vector3(-0.5596, -0.0918, 0.8236), Vector3(0.3553, -0.9245, 0.1383)),
		"curl": [[-0.3344, -1.3327, -0.844], [-1.1685, -0.8222, -0.5013], [-1.1255, -0.809, -0.7028], [-1.3787, -0.5423, -0.5987]],
	},
}


## Wraps the raw GLB so its local space matches the table above.
static func wrap(model: Node3D) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = "SniperPivot"
	# the GLB root node already rotates the raw Z-up data (imported: up = +Y, muzzle = -Z), so only turn it 180 deg around Y
	pivot.transform = Transform3D(Basis(Vector3(-K, 0.0, 0.0), Vector3(0.0, K, 0.0), Vector3(0.0, 0.0, -K)),
			Vector3(0.0, -GLB_AXIS_Z * K, -GLB_BUTT_Y * K))
	pivot.add_child(model)
	return pivot


static func apply(ik: WeaponArmIK) -> void:
	ik.grip_mode = true
	ik.grip_scale = SCALE
	ik.grip_anchor = ANCHOR
	ik.grip_muzzle = MUZZLE
	ik.grip_hands = HANDS
	ik.grip_back = Vector3.ZERO
	ik.grip_clear = {"Head": 0.17, "Neck": 0.11}   # only head / neck: the butt pad is MEANT to rest on the shoulder
