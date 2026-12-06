class_name WheelProbe
extends RefCounted
## Ground contact of ONE wheel: several short rays along the tyre circle (an envelope of the wheel instead of one thin ray) -> the highest contact wins,
## so the tyre rides over a kerb or a rock edge with its front instead of dropping into the gap.


## Returns {} (in the air) or {"hit": ray result, "spring_len": free length of the spring needed to reach that ground (m)}.
static func probe(space: PhysicsDirectSpaceState3D, origin: Vector3, up: Vector3, fwd: Vector3, wheel_r: float, travel: float, offsets: Array, mask: int, exclude: Array[RID]) -> Dictionary:
	var best: Dictionary = {}
	var best_sl: float = INF
	for roff in offsets:
		var dd: float = float(roff) * wheel_r
		var o2: Vector3 = origin + fwd * dd
		var q := PhysicsRayQueryParameters3D.create(o2, o2 - up * (travel + wheel_r), mask)
		q.exclude = exclude
		var h: Dictionary = space.intersect_ray(q)
		if h.is_empty():
			continue
		var sl: float = o2.distance_to(h["position"] as Vector3) - sqrt(maxf(wheel_r * wheel_r - dd * dd, 0.0))   # a point dd ahead of the hub: the circle touches it this much higher
		if sl < best_sl and sl <= travel + 0.001:
			best_sl = sl
			best = h
	if best.is_empty():
		return {}
	return {"hit": best, "spring_len": maxf(best_sl, 0.0)}
