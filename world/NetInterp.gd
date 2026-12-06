class_name NetInterp
extends RefCounted
## Timestamped snapshot buffer (Gaffer-on-Games style "snapshot interpolation").
## Every remote thing (player, car, helicopter) gets one of these. The sender stamps each packet with ITS OWN clock (Time.get_ticks_msec);
## push() learns the clock offset between the two devices (the fastest packet seen = the real offset, a slow drift follows),
## sample() then draws the thing slightly IN THE PAST (delay ~0.1 s, grows with measured jitter, shrinks slowly) so there are almost
## always two packets to blend between -> no teleporting, no rubber-band, a lost packet is invisible.
## Beyond the newest packet it dead-reckons with the sent velocity for at most MAX_EXTRAP seconds.

const MIN_DELAY := 0.08
const MAX_DELAY := 0.40
const MAX_EXTRAP := 0.25
const TELEPORT_DIST := 15.0
const CAP := 40

var delay: float = 0.10
var min_delay: float = MIN_DELAY   # a slower stream (15 Hz batches: NPCs, traffic, crates) sets a larger floor (~1.6 packet intervals)
var last_push: float = -100.0      # local time (s) of the newest packet
var _ts: PackedFloat64Array = PackedFloat64Array()
var _xf: Array[Transform3D] = []
var _vel: Array[Vector3] = []
var _off: float = 0.0
var _have_off: bool = false
var _jit: float = 0.0
var _last_ts: float = -1.0
const ERR_DECAY := 10.0            # 1/s: how fast a correction after late packets fades out
const ERR_MAX := 5.0               # a bigger gap is shown at once
var _err := Vector3.ZERO
var _err_t: float = 0.0


static func clock() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


func has_data() -> bool:
	return not _xf.is_empty()


func age() -> float:
	return clock() - last_push


func clear() -> void:
	_ts.clear()
	_xf.clear()
	_vel.clear()
	_last_ts = -1.0
	_err = Vector3.ZERO


## Drops all history and starts again from this exact pose (respawn, get-up, teleport).
func reset_to(xf: Transform3D) -> void:
	clear()
	_ts.append(0.0)
	_xf.append(xf)
	_vel.append(Vector3.ZERO)
	_have_off = false
	last_push = clock()


## ts = the SENDER's clock() when the packet was made.
func push(ts: float, xf: Transform3D, vel: Vector3 = Vector3.ZERO) -> void:
	if not (is_finite(ts) and xf.origin.is_finite()):
		return
	var n := clock()
	if _xf.size() == 1 and not _have_off:
		clear()   # the single sample of reset_to() belongs to another time base
	if ts <= _last_ts:
		return    # old or duplicate packet
	var smooth := _have_off and not _xf.is_empty()
	var before := sample().origin if smooth else Vector3.ZERO
	var off := n - ts
	if not _have_off:
		_off = off
		_have_off = true
		_jit = 0.0
	else:
		if off < _off:
			_off = off
		else:
			_off += (off - _off) * 0.02
		var dev := maxf(off - _off, 0.0)
		_jit = maxf(dev, _jit * 0.97)
	var floor_d := clampf(min_delay, MIN_DELAY, MAX_DELAY)
	var target := clampf(floor_d + _jit * 1.5, floor_d, MAX_DELAY)
	if target > delay:
		delay = target                       # jitter: grow at once
	else:
		delay = lerpf(delay, target, 0.01)   # calm: shrink slowly
	if not _xf.is_empty() and _xf[_xf.size() - 1].origin.distance_to(xf.origin) > TELEPORT_DIST:
		clear()   # a jump (respawn / teleport): never slide across the map
		smooth = false
	_last_ts = ts
	last_push = n
	_ts.append(ts)
	_xf.append(xf)
	_vel.append(vel)
	while _ts.size() > CAP:
		_ts.remove_at(0)
		_xf.remove_at(0)
		_vel.remove_at(0)
	if smooth:
		var gap := before - _raw_sample().origin
		_err = gap if gap.length() < ERR_MAX else Vector3.ZERO
		_err_t = n


## Last velocity pushed (zero when nothing arrived yet).
func last_vel() -> Vector3:
	return _vel[_vel.size() - 1] if not _vel.is_empty() else Vector3.ZERO


## The moment (on the sender's clock) that is being drawn now. INF = unknown: apply everything at once.
func render_time() -> float:
	return clock() - delay - _off if _have_off else INF


## The pose to draw right now.
func sample() -> Transform3D:
	var xf := _raw_sample()
	xf.origin += _err * exp(-(clock() - _err_t) * ERR_DECAY)
	return xf


func _raw_sample() -> Transform3D:
	var n := _xf.size()
	if n == 0:
		return Transform3D.IDENTITY
	if n == 1 or not _have_off:
		return _xf[n - 1]
	var rt := clock() - delay - _off   # = render_time()
	if rt <= _ts[0]:
		return _xf[0]
	if rt >= _ts[n - 1]:
		var xf: Transform3D = _xf[n - 1]
		xf.origin += _vel[n - 1] * minf(rt - _ts[n - 1], MAX_EXTRAP)
		return xf
	var i := n - 2
	while i > 0 and _ts[i] > rt:
		i -= 1
	var span := _ts[i + 1] - _ts[i]
	var k := clampf((rt - _ts[i]) / span, 0.0, 1.0) if span > 0.0001 else 1.0
	var a: Transform3D = _xf[i]
	var b: Transform3D = _xf[i + 1]
	var pos: Vector3
	var v0 := _vel[i]
	var v1 := _vel[i + 1]
	if span < 0.35 and (v0 != Vector3.ZERO or v1 != Vector3.ZERO):
		var k2 := k * k
		var k3 := k2 * k
		pos = a.origin * (2.0 * k3 - 3.0 * k2 + 1.0) + v0 * (float(span) * (k3 - 2.0 * k2 + k)) \
			+ b.origin * (-2.0 * k3 + 3.0 * k2) + v1 * (float(span) * (k3 - k2))
		# a hermite curve may overshoot after a hard stop: never leave the box of the two samples (+ a little)
		var lo := Vector3(minf(a.origin.x, b.origin.x), minf(a.origin.y, b.origin.y), minf(a.origin.z, b.origin.z)) - Vector3.ONE * 0.3
		var hi := Vector3(maxf(a.origin.x, b.origin.x), maxf(a.origin.y, b.origin.y), maxf(a.origin.z, b.origin.z)) + Vector3.ONE * 0.3
		pos = pos.clamp(lo, hi)
	else:
		pos = a.origin.lerp(b.origin, k)
	var q := Quaternion(a.basis.orthonormalized()).slerp(Quaternion(b.basis.orthonormalized()), k)
	return Transform3D(Basis(q), pos)
