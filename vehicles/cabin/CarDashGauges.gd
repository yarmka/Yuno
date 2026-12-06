extends Node
## SECTION 3 (dashboard needles): drives the needles of the new instrument cluster (vehicles/CarDashboard.gd) from the car itself.
##   speed needle = the SAME number the HUD shows (real m/s x 3.6 x SPEED_SHOW), 0..260 on the dial
##   rev needle   = the real engine rpm of EngineSfx (idle, rev up, the drop while shifting, redline), 0..8 (x1000 rpm) on the dial
##   temp needle  = warms up while the engine runs (faster / hotter when it is revved hard), cools slowly when it is off
##   fuel needle  = stays at its modelled level (the game has no fuel system yet)
## SECTION 4 (lighting): the cluster is self-illuminating: with the car's lights ON every dial, number, needle and lamp glows at full strength;
##   lights off = a soft daytime glow while the engine runs (readable, not blazing), almost dark when the car is parked; a burnt car goes dark.
##   Every car gets its OWN copy of the emissive materials (the glb materials are shared by all cars), so one car's lights never light another's cluster.
## Every needle of the glb is a node (Circle.009 / .010 / .011 / .012) whose ORIGIN is the pivot of its dial, so a needle is turned by rotating that
## node about the dial axis (glb +Z) and nothing else. Angles below were measured from the glb: "rest" = where the needle points as modelled,
## "zero" = the angle of the 0 mark, "sweep" = degrees from the 0 mark to the full mark (negative = clockwise, as seen by the driver).
## Remote cars (other players) use their synced speed + engine; a car nobody is near is not updated at all.

const SPEED_SHOW := 1.0         # the same factor as Car.SPEED_SHOW (the HUD shows the real speed)
const NEAR := 30.0              # m: a car not driven here is only animated when the camera is this close

const GAUGES := {
	"speed": {"node": "Circle.009", "rest": -147.8, "zero": -146.5, "sweep": -244.4, "k": 11.0},
	"rpm": {"node": "Circle.010", "rest": -171.1, "zero": -146.5, "sweep": -243.6, "k": 13.0},
	"temp": {"node": "Circle.012", "rest": -163.8, "zero": -134.7, "sweep": -100.1, "k": 4.0},
	"fuel": {"node": "Circle.011", "rest": 19.2, "zero": -45.4, "sweep": 87.9, "k": 4.0},
}
const SPEED_MAX := 260.0        # km/h on the dial
const RPM_MAX := 8000.0
const FUEL_LEVEL := 0.735       # the fuel needle as modelled (fraction between E and F)
const LIGHT_ON := 1.0           # cluster glow with the car lights on (x the modelled emission)
const LIGHT_DAY := 0.34         # ... lights off, engine running
const LIGHT_PARKED := 0.10      # ... lights off, engine off
const LIGHT_K := 6.0            # how fast the glow follows (1/s)

var _car: Node3D
var _g := {}                    # gauge id -> {"n": Node3D, "rest": Transform3D, "v": float (current 0..1)}
var _heat := 0.30               # 0..1 temperature (0.5 = normal)
var _mats: Array = []           # {"m": BaseMaterial3D (this car's own copy), "e": modelled emission energy}
var _glow := -1.0               # current glow factor (smoothed)
var _t := 0.0


func setup(car: Node3D, dash_model: Node) -> void:
	_car = car
	for id in GAUGES.keys():
		var nm := String(GAUGES[id]["node"])
		var n := dash_model.find_child(nm, true, false) as Node3D
		if n == null:
			n = dash_model.find_child(nm.replace(".", "_"), true, false) as Node3D   # Godot turns "." in node names into "_"
		if n == null:
			print_verbose("CarDashGauges: needle node not found: ", nm)
			continue
		_g[id] = {"n": n, "rest": n.transform, "v": -1.0}
	_heat = randf_range(0.28, 0.4)
	_collect_emissive(dash_model)
	if _g.is_empty() and _mats.is_empty():
		set_process(false)


## gives this dash its own copy of every emissive material (surface overrides), remembering the modelled energy of each
func _collect_emissive(root: Node) -> void:
	var copies := {}   # glb material -> this car's copy
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m3 := mi as MeshInstance3D
		if m3.mesh == null:
			continue
		for si in m3.mesh.get_surface_count():
			var src := m3.get_active_material(si) as BaseMaterial3D
			if src == null or not src.emission_enabled:
				continue
			var cp: BaseMaterial3D = copies.get(src)
			if cp == null:
				cp = src.duplicate() as BaseMaterial3D
				copies[src] = cp
				_mats.append({"m": cp, "e": cp.emission_energy_multiplier})
			m3.set_surface_override_material(si, cp)


func _near() -> bool:
	var cam: Camera3D = null
	if get_viewport() != null:
		cam = get_viewport().get_camera_3d()
	return cam != null and cam.global_position.distance_squared_to(_car.global_position) < NEAR * NEAR


func _process(delta: float) -> void:
	if _car == null or not is_instance_valid(_car) or not _car.is_visible_in_tree():
		return
	var drive := bool(_car.get("_drive"))
	var remote := bool(_car.get("_remote"))
	if not drive and not remote and not _near():
		return
	_t += delta
	var spd: float = absf(float(_car.get("_rem_spd"))) if remote else float(_car.call("_speed"))
	var kmh := spd * 3.6 * SPEED_SHOW
	var eng: Object = _car.get("_eng") as Object
	var rpm := 0.0
	var running := false
	if eng != null:
		rpm = float(eng.get("rpm"))
		running = bool(eng.get("running")) and rpm > 100.0
	if running:
		rpm += sin(_t * 47.0) * 22.0 * (1.0 - clampf(rpm / 4000.0, 0.0, 1.0))   # the needle trembles a little at idle
	# temperature: runs up to normal in about a minute, hotter when revved hard; cools slowly with the engine off
	if running:
		var target := 0.5 + 0.22 * clampf((rpm - 3500.0) / 4000.0, 0.0, 1.0)
		_heat += (target - _heat) * delta / (55.0 if _heat < target else 140.0)
	else:
		_heat += (0.18 - _heat) * delta / 420.0
	_move("speed", clampf(kmh / SPEED_MAX, 0.0, 1.0), delta)
	_move("rpm", clampf(rpm / RPM_MAX, 0.0, 1.0), delta)
	_move("temp", clampf(_heat, 0.0, 1.0), delta)
	_move("fuel", FUEL_LEVEL, delta)
	# lighting: lights on = full, engine running = day level, parked = nearly dark, burnt = dark
	var target := LIGHT_PARKED
	if bool(_car.get("_burnt")):
		target = 0.0
	elif bool(_car.get("_lights_on")):
		target = LIGHT_ON
	elif running or drive:
		target = LIGHT_DAY
	_light(target, delta)


func _light(target: float, delta: float) -> void:
	if _mats.is_empty():
		return
	var cur := target if _glow < 0.0 else lerpf(_glow, target, 1.0 - exp(-delta * LIGHT_K))
	if _glow >= 0.0 and absf(cur - _glow) < 0.004:
		return
	_glow = cur
	for e in _mats:
		(e["m"] as BaseMaterial3D).emission_energy_multiplier = float(e["e"]) * cur


## moves the needle of gauge `id` towards `frac` (0..1 of its scale) with a quick, slightly soft pointer response
func _move(id: String, frac: float, delta: float) -> void:
	if not _g.has(id):
		return
	var st: Dictionary = _g[id]
	var cfg: Dictionary = GAUGES[id]
	var cur: float = float(st["v"])
	cur = frac if cur < 0.0 else lerpf(cur, frac, 1.0 - exp(-delta * float(cfg["k"])))
	if absf(cur - float(st["v"])) < 0.00002:
		return
	st["v"] = cur
	var turn := deg_to_rad(float(cfg["zero"]) + float(cfg["sweep"]) * cur - float(cfg["rest"]))
	var rest: Transform3D = st["rest"]
	(st["n"] as Node3D).transform = Transform3D(Basis(Vector3(0.0, 0.0, 1.0), turn) * rest.basis, rest.origin)
