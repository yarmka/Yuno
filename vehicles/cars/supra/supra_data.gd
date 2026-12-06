extends RefCounted
## بيانات سيارة: supra

const SIZE_MULT := preload("res://vehicles/cars/CarUnits.gd").SIZE_MULT

# Supra tailpipes measured from the glb mesh (Grille2 rear part): x +-0.526, y 0.325, mouth 0.10 in front of the rear end (x1.12 SIZE_MULT).  Same engine sound as the BMW (EngineSfx.gd)
const PROFILE := {
	"model": "res://vehicles/toyota_gr_supra/toyota_gr_supra_small.glb", "wheelbase": 2.470 * SIZE_MULT, "length": 4.379 * SIZE_MULT,
	"half_track": 0.785 * SIZE_MULT, "yaw_fix": 0.0,   # the Supra glb has its wheel axles exactly along X
	"handle": Vector3(0.93, 0.78, -0.50) * SIZE_MULT, "hips": Vector3(0.375, 0.47, -0.47) * SIZE_MULT, "wheel": Vector3(0.375, 0.80, 0.04) * SIZE_MULT,
	"tyre_r": 0.37, "lamp_hy": 0.62, "lamp_ty": 0.75, "awd": false,   # the Supra is rear-wheel drive only
	"engine_sound": true,
	# gearbox + engine: 8-speed auto (ZF 8HP), B58 turbo. gear_top = speed (m/s) at the rev limit in each gear, torque = [idle, rises-until, flat-until, drop-at-redline] (share of peak torque / of the rev range)
	"mass": 1540.0, "stiff": 1.15, "arb": 1.25, "lsd": 0.35, "brake_bias": 0.62, "aero_front": 0.4, "roll_f": 0.62, "roll_r": 0.71, "launch": 13700.0, "power": 281000.0, "max_speed": 70.3, "top_kmh": 250.0, "gear_top": [12.8, 20.0, 31.0, 39.0, 51.0, 67.0, 82.0, 105.0], "torque": [0.6, 0.25, 0.75, 0.22], "drag": 0.40, "downforce": 0.7, "crr": 0.013, "drive": "rwd", "grip_f": 1.5, "grip_r": 1.45, "soft_grip": 0.55, "soft_roll": 5.0, "brake": 4400.0, "spring_len": 0.22, "belly_y": 0.13,   # spring_len 0.22 (default 0.30) = only ~0.12 m of bump travel beyond the ride height, belly_y 0.13 = the real underside of the Supra body (lowest solid part 0.12-0.15 m above the tyres' base): at full bump the body used to sink up to 0.2 m into the ground. GR Supra 3.0: 382 hp, ~1540 kg, 0-100 ~4.1 s, 250 km/h (limiter), RWD
	"exh_x": 0.589, "exh_y": 0.364, "exh_z": 0.11, "exh_r": 0.05}

# Supra: doors, hood and trunk are real nodes of the glb (hood stays / pistons go with the lid)
const DAMAGE := {
	"Driver_Door": {"find": "Driver_Door", "kind": "door", "hole": true, "mass": 38.0, "anchors": [{"n": Vector3(0.5, 0.5, 0.5), "limit": 520.0}]},
	"DoorRF": {"find": "DoorRF", "kind": "door", "hole": true, "mass": 38.0, "anchors": [{"n": Vector3(0.5, 0.5, 0.5), "limit": 520.0}]},
	"Hood": {"find": "Hood", "kind": "hood", "shape": true, "mass": 30.0,
		"extra": ["Hood_ArmLower_Paint", "Hood_ArmUpper_Paint", "Hood_PistonLowerL_Engine", "Hood_PistonLowerR_Engine"], "anchors": [
		{"n": Vector3(0.5, 0.5, 1.0), "limit": 260.0}, {"n": Vector3(0.5, 0.5, 0.0), "limit": 480.0, "after": 0}]},
	"Trunk": {"find": "Trunk", "kind": "hood", "flip": true, "mass": 24.0,
		"extra": ["Trunk_PistonLowerL_Interior", "Trunk_PistonLowerR_Interior", "Trunk_Shelf_Interior"], "anchors": [
		{"n": Vector3(0.5, 0.5, 0.0), "limit": 240.0}, {"n": Vector3(0.5, 0.5, 1.0), "limit": 440.0, "after": 0}]},
}

const LOOK_MATS := {"body": ["Paint"], "rim": ["Wheel1A"], "caliper": ["CaliperColor"], "light": ["Lights"]}

const DEFAULT_COLORS := {"body": Color(0.60, 0.60, 0.60), "rim": Color(0.50, 0.50, 0.52), "caliper": Color(0.80, 0.0, 0.0), "light": Color(1.0, 1.0, 1.0), "neon": Color(0.20, 0.95, 1.0)}

# two-seater
const SEATS := [["driver", 1, 0.0], ["front", -1, 0.0]]
