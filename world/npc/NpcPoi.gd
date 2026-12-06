extends RefCounted
class_name NpcPoi
## Section 3: the places where citizens like to stop, per sidewalk route (distance s along NpcPathData.smooth_route).
##  * "restaurant": the point of the route closest to a restaurant of world/CityLayout.RESTAURANTS (only when it is within
##    RESTAURANT_MAX_DIST metres; the citizen turns to face the restaurant while waiting).
##  * "corner": a street corner of the route (heading changes by >= 70 degrees within 8 m): waiting to cross / looking around.
## Built lazily once per route from the real route and layout data; nothing is invented.

const Layout = preload("res://world/CityLayout.gd")
const RESTAURANT_MAX_DIST: float = 26.0
const CORNER_MIN_TURN_DEG: float = 70.0
const CORNER_WINDOW: float = 4.0      # metres before / after the point used to measure the turn
const MIN_STOP_GAP: float = 6.0       # two stops of one route are never closer than this (metres along the route)

static var _stops: Dictionary = {}


## Array of {"s": float, "kind": StringName, "face": Vector2 (CityRoot space, Vector2.ZERO = none)}.
static func stops_for(route_index: int) -> Array:
	if _stops.has(route_index):
		return _stops[route_index]
	var list: Array = _build(route_index)
	_stops[route_index] = list
	return list


static func has_kind(route_index: int, kind: StringName) -> bool:
	for st in stops_for(route_index):
		var d: Dictionary = st
		if StringName(d["kind"]) == kind:
			return true
	return false


static func _build(i: int) -> Array:
	var route: Dictionary = NpcPathData.smooth_route(i)
	var length: float = float(route["length"])
	var closed: bool = bool(route["closed"])
	var list: Array = []
	var r: Array = Layout.RESTAURANTS
	for k in range(0, r.size() - 2, 3):
		var c := Vector2(float(r[k]), float(r[k + 1]))
		var hit: Dictionary = _nearest(route, c)
		if float(hit["dist"]) <= RESTAURANT_MAX_DIST:
			list.append({"s": float(hit["s"]), "kind": &"restaurant", "face": c})
	# street corners: the direction of the route 4 m before and 4 m after a point differs by >= CORNER_MIN_TURN_DEG
	# (the baked routes cut their corners with 0.5 m diagonal steps, so single vertices cannot be used)
	var hits: Array[float] = []
	var s: float = 0.0 if closed else CORNER_WINDOW
	var end_s: float = length if closed else length - CORNER_WINDOW
	while s <= end_s:
		var d0: Vector2 = NpcPathData.sample(route, s - CORNER_WINDOW)[1]
		var d1: Vector2 = NpcPathData.sample(route, s + CORNER_WINDOW)[1]
		if rad_to_deg(absf(d0.angle_to(d1))) >= CORNER_MIN_TURN_DEG:
			hits.append(s)
		s += 1.0
	var cluster: Array[float] = []
	for k in hits.size() + 1:
		if k < hits.size() and (cluster.is_empty() or hits[k] - cluster[cluster.size() - 1] <= 3.0):
			cluster.append(hits[k])
			continue
		if not cluster.is_empty():
			var mid: float = fposmod((cluster[0] + cluster[cluster.size() - 1]) * 0.5, length)
			if not _too_close(list, mid, length, closed):
				list.append({"s": mid, "kind": &"corner", "face": Vector2.ZERO})
		cluster.clear()
		if k < hits.size():
			cluster.append(hits[k])
	return list


static func _too_close(list: Array, s: float, length: float, closed: bool) -> bool:
	for st in list:
		var d: Dictionary = st
		var gap: float = absf(float(d["s"]) - s)
		if closed:
			gap = minf(gap, length - gap)
		if gap < MIN_STOP_GAP:
			return true
	return false


## Closest point of a smooth route to p: {"s": distance along the route, "dist": distance from p to the route}.
static func _nearest(route: Dictionary, p: Vector2) -> Dictionary:
	var pts: PackedVector2Array = route["pts"]
	var cum: PackedFloat32Array = route["cum"]
	var n: int = pts.size()
	var segs: int = n if bool(route["closed"]) else n - 1
	var best_d: float = INF
	var best_s: float = 0.0
	for k in segs:
		var a: Vector2 = pts[k]
		var b: Vector2 = pts[(k + 1) % n]
		var ab: Vector2 = b - a
		var l2: float = ab.length_squared()
		var t: float = 0.0
		if l2 > 0.000001:
			t = clampf((p - a).dot(ab) / l2, 0.0, 1.0)
		var d: float = p.distance_to(a + ab * t)
		if d < best_d:
			best_d = d
			best_s = float(cum[k]) + sqrt(l2) * t
	return {"s": best_s, "dist": best_d}
