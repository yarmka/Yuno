extends RefCounted
## بيانات سيارة: camry

const SIZE_MULT := preload("res://vehicles/cars/CarUnits.gd").SIZE_MULT
const REAR_DZ := preload("res://vehicles/cars/CarUnits.gd").REAR_DZ

# no tailpipe mesh: stub pipes under the rear bumper
const PROFILE := {
	"model": "res://vehicles/toyota_camry/toyota_camry.glb", "wheelbase": 2.775 * SIZE_MULT, "length": 4.805 * SIZE_MULT,
	"half_track": 0.764 * SIZE_MULT, "yaw_fix": 0.0,   # Camry glb: axles along X, nodes tire_* / Rim_* with the origin on the hub (x +-0.729, y 0.327, z 1.285 / -1.362 -> wheelbase 2.647 glb m, fitted to 2.775 by _fit_model)
	"handle": Vector3(0.90, 0.92, -0.064) * SIZE_MULT, "hips": Vector3(0.39, 0.56, -0.02) * SIZE_MULT, "wheel": Vector3(0.39, 0.887, 0.533) * SIZE_MULT,   # measured from the glb (door handle recess, seat cushion, SteeringWheel node). CONFIRM with show_markers
	"tyre_r": 0.351 * SIZE_MULT, "wheel_r": 0.351 * SIZE_MULT, "lamp_hy": 0.73, "lamp_ty": 0.87, "awd": false,   # family sedan, rear drive in this game (no FWD in Car.gd)
	"engine_sound": true,
	"plate_rear": Vector3(0.0, 0.80, -2.325), "plate_scale": 0.72,   # the glb has no LicensePlate_* node: rear plate in the recess of the boot (glb metres)
	"foot_y": 0.42 * SIZE_MULT, "eye": Vector3(0.41, 1.13, -0.09),
	# gearbox + engine: 8-speed auto, 2.5 NA 4-cylinder. gear_top = speed (m/s) at the rev limit in each gear, torque = [idle, rises-until, flat-until, drop-at-redline] (share of peak torque / of the rev range)
	"mass": 1550.0, "stiff": 0.85, "arb": 0.8, "lsd": 0.05, "brake_bias": 0.64, "aero_front": 0.45, "roll_f": 0.68, "roll_r": 0.76, "launch": 6200.0, "power": 149300.0, "max_speed": 59.0, "top_kmh": 210.0, "gear_top": [12.1, 21.0, 32.6, 43.6, 52.2, 63.7, 78.6, 95.0], "torque": [0.62, 0.35, 0.62, 0.28], "drag": 0.38, "downforce": 0.5, "crr": 0.013, "drive": "fwd", "grip_f": 1.2, "grip_r": 1.15, "soft_grip": 0.6, "soft_roll": 5.0, "brake": 3800.0,   # Camry 2.5 (203 hp), ~1550 kg, 0-100 ~8.1 s, 210 km/h. max_speed = speed limiter in m/s (top_kmh x 1.012), top_kmh = real top speed
	 "com_y": 0.34 * SIZE_MULT,
	"exh_x": 0.47 * SIZE_MULT, "exh_y": 0.34 * SIZE_MULT, "exh_z": 0.06 * SIZE_MULT, "exh_r": 0.045}

# Camry: the glb already has real nodes for the doors (4), hood, trunk lid, bumpers and mirrors
const DAMAGE := {
	"Driver_Door": {"find": "Driver_Door", "kind": "door", "hole": true, "mass": 36.0, "anchors": [{"n": Vector3(0.5, 0.5, 0.5), "limit": 520.0}]},
	"Passenger_Door": {"find": "Passenger_Door", "kind": "door", "hole": true, "mass": 36.0, "anchors": [{"n": Vector3(0.5, 0.5, 0.5), "limit": 520.0}]},
	"Rear_Door_L": {"find": "Rear_Door_L", "kind": "door", "hole": true, "mass": 32.0, "anchors": [{"n": Vector3(0.5, 0.5, 0.5), "limit": 520.0}]},
	"Rear_Door_R": {"find": "Rear_Door_R", "kind": "door", "hole": true, "mass": 32.0, "anchors": [{"n": Vector3(0.5, 0.5, 0.5), "limit": 520.0}]},
	"Part_BumperF": {"kind": "bar", "shape": true, "dir_z": 1.0, "mass": 22.0, "anchors": [
		{"n": Vector3(1.0, 0.5, 0.5), "limit": 300.0}, {"n": Vector3(0.0, 0.5, 0.5), "limit": 300.0}]},
	"Part_BumperR": {"kind": "bar", "shape": true, "dir_z": -1.0, "mass": 20.0, "anchors": [
		{"n": Vector3(1.0, 0.5, 0.5), "limit": 330.0}, {"n": Vector3(0.0, 0.5, 0.5), "limit": 330.0}]},
	"Part_Hood": {"kind": "hood", "shape": true, "mass": 28.0, "anchors": [
		{"n": Vector3(0.5, 0.5, 1.0), "limit": 260.0}, {"n": Vector3(0.5, 0.5, 0.0), "limit": 480.0, "after": 0}]},
	"Part_Trunk": {"kind": "hood", "flip": true, "mass": 22.0, "anchors": [
		{"n": Vector3(0.5, 0.5, 0.0), "limit": 240.0}, {"n": Vector3(0.5, 0.5, 1.0), "limit": 440.0, "after": 0}]},
	"Part_MirrorL": {"kind": "single", "sign": 1.0, "mass": 2.0, "anchors": [{"n": Vector3(1.0, 0.3, 0.5), "limit": 140.0}]},
	"Part_MirrorR": {"kind": "single", "sign": -1.0, "mass": 2.0, "anchors": [{"n": Vector3(0.0, 0.3, 0.5), "limit": 140.0}]},
}

## لون الهيكل يصبغ الخامتين بالضرب فوق التمويه (المطاط الأسود يبقى أسود تقريباً). الجنوط والإضاءة والكاليبر ما لها خامة منفصلة، فلا يوجد لها دور هنا (منتقي لون الجنوط / الضوء ما يغيّر شي، والكاليبر مخفي).
## M-ATV: الـglb فيه 5 خامات: "Paint" = الهيكل، "Rim" = الجنوط، "Tyre" = المطاط، "Gun" = المدفع، "Glass" = الزجاج. بدون كاليبر.
## الكامري: "Camry_Def" = أطلس واحد لكل الهيكل (دهان + أضواء + مرايا) يُصبغ بالضرب، "TCM_Wheel_D" = الجنوط. بدون كاليبر ولا خامة أضواء منفصلة.
const LOOK_MATS := {"body": ["Camry_Def"], "rim": ["TCM_Wheel_D"]}

const DEFAULT_COLORS := {"body": Color(0.92, 0.92, 0.92), "rim": Color(0.70, 0.70, 0.72), "caliper": Color(0.60, 0.60, 0.62), "light": Color(1.0, 0.95, 0.85), "neon": Color(0.20, 0.95, 1.0)}

const SEATS := [["driver", 1, 0.0], ["front", -1, 0.0], ["rear", 1, REAR_DZ], ["rear", -1, REAR_DZ]]
