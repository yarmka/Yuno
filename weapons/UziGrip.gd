extends RefCounted
## Uzi submachine gun (kuszoid, CC-BY): hand grips + model fit (same system as SniperGrip.gd / ShotgunGrip.gd).
## The GLB (assets/weapons/uzi.glb) is already in metres (0.454 m long). It is wrapped so its local space is: muzzle = +Z, up = +Y, butt at z = 0, barrel axis at y = 0.
## Measured on the mesh: muzzle tip at raw x = -0.219, rear end at +0.235, pistol grip + magazine at raw x = 0.03 .. 0.07 (down to y = -0.20).
## Held with two hands close to the body: right hand on the pistol grip, left hand under the front of the receiver.
## The hand numbers are a first estimate (NOT tuned on a running game). If a hand floats or sinks: HANDS.R.pos / HANDS.L.pos. Size: SCALE. Distance from the body: AIM_POS.z.

const SCALE := 1.0
const GLB_BUTT_X := 0.235       # rear end of the raw model (raw -X = muzzle)
const GLB_AXIS_Y := -0.004      # raw height of the barrel axis

const ANCHOR := Vector3(0.0, -0.09, 0.185)    # the point of the model that sits at AIM_POS: the right hand on the pistol grip
const MUZZLE := Vector3(0.0, 0.0, 0.47)
const LOW_READY_POS := Vector3(0.12, -0.24, -0.26)
const AIM_POS := Vector3(0.17, -0.06, -0.34)  # anchor point relative to the shoulders (-Z = forward): 0.34 m in front keeps both arms comfortably bent
const REST_ROLL_DEG := 0.0
const REST_YAW_DEG := 0.0

const HANDS := {
	"R": {   # pistol grip
		"pos": Vector3(0.0, -0.09, 0.185),
		"pole": Vector3(-0.08, -0.20, 0.08),
		"frame": Basis(Vector3(0.2023, 0.9791, 0.0211), Vector3(-0.0814, -0.0046, 0.9967), Vector3(0.9759, -0.2033, 0.0788)),
		"curl": [[0.0668, 0.1991, 1.4421], [0.9306, 1.2061, 1.0174], [0.9749, 1.0834, 1.0685], [0.8745, 1.1524, 1.1191]],
	},
	"L": {   # under the front of the receiver / barrel shroud
		"pos": Vector3(0.012, -0.045, 0.33),
		"pole": Vector3(0.15, -0.17, 0.20),
		"frame": Basis(Vector3(0.7487, 0.3700, 0.5500), Vector3(-0.5596, -0.0918, 0.8236), Vector3(0.3553, -0.9245, 0.1383)),
		"curl": [[-0.3344, -1.3327, -0.844], [-1.1685, -0.8222, -0.5013], [-1.1255, -0.809, -0.7028], [-1.3787, -0.5423, -0.5987]],
	},
}


## Wraps the raw GLB: raw -X (muzzle) -> +Z, raw +Z -> +X, up stays +Y; the rear end goes to z = 0 and the barrel axis to y = 0.
static func wrap(model: Node3D) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = "UziPivot"
	pivot.transform = Transform3D(Basis(Vector3(0.0, 0.0, -1.0), Vector3(0.0, 1.0, 0.0), Vector3(1.0, 0.0, 0.0)),
			Vector3(0.0, -GLB_AXIS_Y, GLB_BUTT_X))
	pivot.add_child(model)
	return pivot


static func apply(ik: WeaponArmIK) -> void:
	ik.grip_mode = true
	ik.grip_scale = SCALE
	ik.grip_anchor = ANCHOR
	ik.grip_muzzle = MUZZLE
	ik.grip_hands = HANDS
	ik.grip_back = Vector3.ZERO
	ik.grip_clear = {"Head": 0.12, "Neck": 0.08}
