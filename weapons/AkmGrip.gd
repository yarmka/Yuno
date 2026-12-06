extends RefCounted
## AKM (Sketchfab "AKM Variant" by gangbear777, CC-BY 4.0): hand grips + model fit (same system as ShotgunGrip.gd / UziGrip.gd).
## The GLB (assets/weapons/akm.glb) is NOT in metres: after the import its long axis is raw +X (muzzle at x = +49.81, butt at x = -28.80, 78.6 units),
## up = +Y, width = raw Z. K scales it to a 0.88 m rifle. It is wrapped so its local space is: muzzle = +Z, up = +Y, butt at z = 0, bore axis at y = 0.
## Measured on the mesh (raw units): pistol grip x = -9.0 .. +5.0 (bottom y = -10.4), magazine x = 8.6 .. 17.8 (bottom y = -16.6),
## handguard x = 18 .. 30 (bottom y = -2.33), bore axis y = 1.0.
## The hand numbers are a first estimate from the measured mesh (NOT tuned on a running game). If a hand floats or sinks:
## HANDS.R.pos (pistol grip) / HANDS.L.pos (handguard). Size: K / SCALE. Distance from the body: AIM_POS.z.

## GLB units -> metres (78.6 raw units = 0.88 m, the length of a real AKM)
const K := 0.0112
const GLB_BUTT_X := -28.80      # butt end of the raw model (imported: muzzle = +X)
const GLB_AXIS_Y := 1.0         # raw height of the bore axis
const SCALE := 1.0

const ANCHOR := Vector3(0.0, 0.0, 0.05)
const MUZZLE := Vector3(0.0, 0.0, 0.88)
const LOW_READY_POS := Vector3(0.10, -0.12, -0.06)
const AIM_POS := Vector3(0.19, 0.0, -0.10)
const REST_ROLL_DEG := 0.0
const REST_YAW_DEG := 0.0

const HANDS := {
	"R": {   # pistol grip
		"pos": Vector3(-0.0133, -0.088, 0.262),
		"pole": Vector3(-0.0833, -0.205, 0.12),
		"frame": Basis(Vector3(0.2023, 0.9791, 0.0211), Vector3(-0.0814, -0.0046, 0.9967), Vector3(0.9759, -0.2033, 0.0788)),
		"curl": [[0.0668, 0.1991, 1.4421], [0.9306, 1.2061, 1.0174], [0.9749, 1.0834, 1.0685], [0.8745, 1.1524, 1.1191]],
	},
	"L": {   # under the wooden handguard
		"pos": Vector3(0.026, -0.038, 0.59),
		"pole": Vector3(0.15, -0.17, 0.43),
		"frame": Basis(Vector3(0.7487, 0.3700, 0.5500), Vector3(-0.5596, -0.0918, 0.8236), Vector3(0.3553, -0.9245, 0.1383)),
		"curl": [[-0.3344, -1.3327, -0.844], [-1.1685, -0.8222, -0.5013], [-1.1255, -0.809, -0.7028], [-1.3787, -0.5423, -0.5987]],
	},
}


## Wraps the raw GLB: raw +X (muzzle) -> +Z, raw +Y (up) -> +Y, raw +Z -> -X; the butt goes to z = 0 and the bore axis to y = 0.
static func wrap(model: Node3D) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = "AkmPivot"
	pivot.transform = Transform3D(Basis(Vector3(0.0, 0.0, K), Vector3(0.0, K, 0.0), Vector3(-K, 0.0, 0.0)),
			Vector3(0.0, -GLB_AXIS_Y * K, -GLB_BUTT_X * K))
	pivot.add_child(model)
	return pivot


static func apply(ik: WeaponArmIK) -> void:
	ik.grip_mode = true
	ik.grip_scale = SCALE
	ik.grip_anchor = ANCHOR
	ik.grip_muzzle = MUZZLE
	ik.grip_hands = HANDS
	ik.grip_back = Vector3.ZERO
	ik.grip_clear = {"Head": 0.17, "Neck": 0.11}
