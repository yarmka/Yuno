class_name CarPerf
extends RefCounted
## Garage estimate of a car's performance: a small longitudinal simulation of the SAME model CarDriving.gd uses (torque curve through the gears, shift dip,
## per-car drag / rolling resistance / downforce, tyre traction limit of the driven axle(s), speed limiter). Only used to show 0-100 km/h and the top speed in the garage.
const GEAR_DEFAULT: Array = [13.0, 22.0, 31.0, 41.0, 50.0, 58.0, 68.0]   # = EngineSfx.GEAR_TOP
const DRIVE_EFF := Drivetrain.EFF
const SHIFT_CUT := Drivetrain.SHIFT_CUT
const G := 9.8


const TQ_DEFAULT: Array = [0.55, 0.28, 0.72, 0.19]


## engine torque as a share of its peak at x = rpm / redline. tq = [idle, rises-until, flat-until, drop-at-redline]
static func torque_rel(x: float, tq: Array) -> float:
	x = clampf(x, 0.0, 1.0)
	var rise: float = float(tq[1])
	if x < rise:
		return float(tq[0]) + (1.0 - float(tq[0])) * (x / rise)
	var fl: float = float(tq[2])
	return 1.0 - float(tq[3]) * clampf((x - fl) / maxf(1.0 - fl, 0.01), 0.0, 1.0)


## highest value of torque x rpm over the rev range: peak POWER as a multiple of (peak torque x redline), used to scale the curve to the car's power
static func torque_norm(tq: Array) -> float:
	var best := 0.01
	for i in range(10, 101):
		var x: float = float(i) / 100.0
		best = maxf(best, torque_rel(x, tq) * x)
	return best


## returns {"t100": seconds (-1.0 = the car never reaches 100 km/h), "top": km/h}
static func estimate(prof: Dictionary) -> Dictionary:
	var m: float = float(prof.get("mass", 1500.0))
	var pw: float = float(prof.get("power", 185000.0)) * DRIVE_EFF
	var launch: float = float(prof.get("launch", 9500.0))
	var kd: float = float(prof.get("drag", 0.3))
	var dn: float = float(prof.get("downforce", 0.6))
	var crr: float = float(prof.get("crr", 0.013))
	var vmax: float = float(prof.get("max_speed", 52.0))
	var gears: Array = prof.get("gear_top", GEAR_DEFAULT)
	var tq: Array = prof.get("torque", TQ_DEFAULT)
	var tqn: float = torque_norm(tq)
	var drive: String = String(prof.get("drive", "rwd"))
	var awd: bool = bool(prof.get("awd_always", false))
	var share: float = float(prof.get("awd_front", 0.4))
	var gf: float = float(prof.get("grip_f", 1.5))
	var gr: float = float(prof.get("grip_r", 1.35))
	var wb: float = float(prof.get("wheelbase", 2.9))
	var h := 0.38
	var dt := 0.01
	var v := 0.0
	var t := 0.0
	var gi := 0
	var shift := 0.0
	var t100 := -1.0
	while t < 150.0:
		var gtop: float = float(gears[gi])
		if gi < gears.size() - 1 and v > float(gears[gi]) * 0.93:
			gi += 1
			shift = 0.30
			gtop = float(gears[gi])
		elif gi > 0 and v < float(gears[gi - 1]) * 0.62:
			gi -= 1
			shift = 0.20
			gtop = float(gears[gi])
		if shift > 0.0:
			shift -= dt
		var f := 0.0
		if v < gtop * 1.04:
			f = minf(launch, pw * torque_rel(v / gtop, tq) / (tqn * gtop)) * clampf((vmax - v) / (0.03 * vmax), 0.0, 1.0)
			if shift > 0.0:
				f *= SHIFT_CUT
		var a_est: float = f / m
		var dnf: float = dn * v * v * 0.5
		var nr: float = m * G * (0.5 + a_est * h / (G * wb)) + dnf
		var nf: float = m * G * (0.5 - a_est * h / (G * wb)) + dnf
		var cap: float
		if awd:
			cap = 0.92 * minf(gr * nr / maxf(1.0 - share, 0.05), gf * nf / maxf(share, 0.05))
		elif drive == "fwd":
			cap = 0.92 * gf * nf
		else:
			cap = 0.92 * gr * nr
		f = minf(f, cap)
		var a: float = (f - kd * v * v - crr * m * G * minf(v / 1.5, 1.0)) / m
		v += a * dt
		t += dt
		if t100 < 0.0 and v >= 100.0 / 3.6:
			t100 = t
		if absf(a) < 0.0005 and t > 5.0 and shift <= 0.0:
			break
	return {"t100": t100, "top": v * 3.6}
