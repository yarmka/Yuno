extends RefCounted
## Benelli M4 Super 90 shotgun: hand grips + model fit (same system as SniperGrip.gd).
## The GLB (assets/weapons/benelli_m4.glb) is wrapped so that its local space is: metres, muzzle = +Z, up = +Y, butt pad at z = 0.
## The numbers of the hands are a first estimate taken from the sniper table and the measured size of the model (NOT tuned on a running game):
## if a hand floats or sinks, change HANDS.R.pos (pistol grip, behind the trigger) / HANDS.L.pos (pump forend) here.
## Tune here: SCALE (overall size), ANCHOR (shoulder rest), HANDS, LOW_READY_POS / AIM_POS.

## GLB units -> metres. The raw model is 9.86 units long (z from -4.944 muzzle to +4.918 butt); a Benelli M4 is ~1.04 m long.
const K := 0.1055
const GLB_BUTT_Z := 4.918       # butt end of the raw model (imported: muzzle = -Z)
const GLB_AXIS_Y := 0.50        # height of the barrel axis in the raw model
const SCALE := 0.95

const ANCHOR := Vector3(0.0, 0.0, 0.05)
const MUZZLE := Vector3(0.0, 0.0, 1.04)
const LOW_READY_POS := Vector3(0.10, -0.12, -0.06)
const AIM_POS := Vector3(0.19, 0.0, -0.10)
const REST_ROLL_DEG := 0.0
const REST_YAW_DEG := 0.0

const HANDS := {
	"R": {   # pistol grip, just behind the trigger
		"pos": Vector3(-0.0133, -0.105, 0.30),
		"pole": Vector3(-0.0833, -0.205, 0.12),
		"frame": Basis(Vector3(0.2023, 0.9791, 0.0211), Vector3(-0.0814, -0.0046, 0.9967), Vector3(0.9759, -0.2033, 0.0788)),
		"curl": [[0.0668, 0.1991, 1.4421], [0.9306, 1.2061, 1.0174], [0.9749, 1.0834, 1.0685], [0.8745, 1.1524, 1.1191]],
	},
	"L": {   # the pump forend under the barrel
		"pos": Vector3(0.0311, -0.045, 0.60),
		"pole": Vector3(0.1551, -0.175, 0.44),
		"frame": Basis(Vector3(0.7487, 0.3700, 0.5500), Vector3(-0.5596, -0.0918, 0.8236), Vector3(0.3553, -0.9245, 0.1383)),
		"curl": [[-0.3344, -1.3327, -0.844], [-1.1685, -0.8222, -0.5013], [-1.1255, -0.809, -0.7028], [-1.3787, -0.5423, -0.5987]],
	},
}


## Wraps the raw GLB so its local space matches the table above (180 deg around Y like the sniper, then scale, then butt / axis offset).
static func wrap(model: Node3D) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = "ShotgunPivot"
	pivot.transform = Transform3D(Basis(Vector3(-K, 0.0, 0.0), Vector3(0.0, K, 0.0), Vector3(0.0, 0.0, -K)),
			Vector3(0.0, -GLB_AXIS_Y * K, GLB_BUTT_Z * K))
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
