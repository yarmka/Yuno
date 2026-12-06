extends RefCounted
class_name TrafficLanes
## Section 1 (car traffic): the road graph of the cars, independent of the pedestrian routes (world/npc/NpcPathData.gd).
## Same space as world/CityLayout.gd: CityRoot local metres, (x, z) as Vector2. Use to_world() for world space.
## Baked by tools/bake/ from the street raster (city glb road mesh = assets/map/asphalt/road_mask.png + the east streets of CityLayout.ROADS).
## Re-baked 2026-12-05: every lane line was checked to lie on asphalt. Do not edit by hand.
## NODES: x, z, half width of the horizontal street here, half width of the vertical street here (0 = no such street), repeated.
## EDGES: a, b, street width, repeated. Every edge carries two one-way lanes (right-hand traffic, a->b and b->a).
## Section 2 (AI) builds on: lane_points(), connector(), next_nodes(), is_junction(), edge_count()/edge_ends().

const NODES: Array = [-229.6,-172.3,5.8,5.8,-200.8,-172.3,5.8,5.5,-172.1,-172.3,5.8,5.8,-114.3,-172.3,5.8,5.5,-85.6,-172.3,5.8,5.8,-42.3,-172.3,5.8,5.5,0.7,-172.3,5.8,5.5,71.2,-172.3,5.8,5.5,136.7,-172.3,5.8,0,-229.6,-143.6,5.5,5.8,-200.8,-143.6,5.5,5.5,-172.1,-143.6,5.5,5.8,-143.3,-143.6,5.5,5.5,-114.3,-143.6,5.5,5.5,-85.6,-143.6,5.5,5.8,-42.3,-143.6,5.5,5.5,0.7,-143.6,5.5,5.5,71.2,-143.6,5.5,5.5,136.7,-143.6,5.5,0,-229.6,-114.8,5.8,5.8,-172.1,-114.8,5.8,5.8,-143.3,-114.8,5.8,5.5,-114.3,-114.8,5.8,5.5,-85.6,-114.8,5.8,5.8,-56.8,-114.8,5.8,5.5,-42.3,-114.8,5.8,5.5,-28.1,-114.8,5.8,5.8,0.7,-114.8,5.8,5.5,71.2,-114.8,5.8,5.5,136.7,-114.8,5.8,0,-301.6,-100.3,5.8,5.8,-229.6,-100.3,5.8,5.8,-186.3,-86.1,5.5,5.5,-172.1,-86.1,5.5,5.8,0.7,-86.1,5.5,5.5,71.2,-86.1,5.5,5.5,-301.6,-57.3,5.8,5.8,-229.6,-57.3,5.8,5.8,-186.3,-57.3,5.8,5.5,-172.1,-57.3,5.8,5.8,-114.3,-57.3,5.8,5.5,-85.6,-57.3,5.8,5.8,-56.8,-57.3,5.8,5.5,-28.1,-57.3,5.8,5.8,0.7,-57.3,5.8,5.5,71.2,-57.3,5.8,5.5,136.7,-57.3,5.8,0,-200.8,-28.3,5.8,5.5,-172.1,-28.3,5.8,5.8,-114.3,-28.3,5.8,5.5,-56.8,-28.3,5.8,5.5,-28.1,-28.3,5.8,5.8,0.7,-28.6,5.5,5.5,71.2,-28.6,5.5,5.5,136.7,-28.6,5.5,0,-229.6,0.4,5.5,5.8,-200.8,0.4,5.5,5.5,-172.1,0.4,5.5,5.8,-114.3,0.4,5.5,5.5,-79.8,0.4,5.5,0,0.7,0.4,5.5,5.5,71.2,0.4,5.5,5.5,136.7,0.4,5.5,0,-301.6,-37.1,0,5.8,-56.8,5.9,0,5.5,-28.1,-94.6,0,5.8]
const EDGES: Array = [0,1,11.5,1,2,11.5,2,3,11.5,3,4,11.5,4,5,11.5,5,6,11.5,6,7,11.5,7,8,11.5,9,10,11,11,12,11,12,13,11,14,15,11,16,17,11,17,18,11,19,20,11.5,20,21,11.5,21,22,11.5,22,23,11.5,23,24,11.5,24,25,11.5,25,26,11.5,27,28,11.5,28,29,11.5,30,31,11.5,32,33,11,34,35,11,36,37,11.5,37,38,11.5,38,39,11.5,39,40,11.5,40,41,11.5,41,42,11.5,42,43,11.5,43,44,11.5,44,45,11.5,45,46,11.5,47,48,11.5,48,49,11.5,50,51,11.5,52,53,11,53,54,11,55,56,11,56,57,11,57,58,11,58,59,11,60,61,11,61,62,11,30,36,11.5,36,63,11.5,0,9,11.5,9,19,11.5,19,31,11.5,31,37,11.5,37,55,11.5,1,10,11,47,56,11,32,38,11,2,11,11.5,11,20,11.5,20,33,11.5,39,48,11.5,48,57,11.5,12,21,11,3,13,11,13,22,11,22,40,11,40,49,11,49,58,11,4,14,11.5,14,23,11.5,23,41,11.5,24,42,11,42,50,11,50,64,11,5,15,11,15,25,11,26,65,11.5,43,51,11.5,6,16,11,16,27,11,27,34,11,34,44,11,44,52,11,52,60,11,7,17,11,17,28,11,28,35,11,35,45,11,45,53,11,53,61,11]

const LANE_OFFSET_K: float = 0.25     # lane centre = street width * 0.25 right of the street centre line
const STOP_SETBACK: float = 0.5       # stop line distance from the crossing street's kerb

static var show_on_minimap: bool = true   # the minimap draws the car lanes (ui/Minimap.gd)
static var _adj: Array = []
static var _width: Dictionary = {}
static var _built: bool = false


static func _ensure() -> void:
	if _built:
		return
	_built = true
	_adj.clear()
	for i in node_count():
		_adj.append([])
	for k in range(0, EDGES.size(), 3):
		var a: int = int(EDGES[k])
		var b: int = int(EDGES[k + 1])
		var w: float = float(EDGES[k + 2])
		(_adj[a] as Array).append(b)
		(_adj[b] as Array).append(a)
		_width[a * 1000 + b] = w
		_width[b * 1000 + a] = w


@warning_ignore("integer_division")
static func node_count() -> int:
	return NODES.size() / 4


@warning_ignore("integer_division")
static func edge_count() -> int:
	return EDGES.size() / 3


static var _wb: Rect2 = Rect2()   # in CityRoot space (the world offset is added on every call: NpcManager sets it at runtime)
static var _wb_ok: bool = false


## World rectangle that holds every road node, grown by `margin` metres. A traffic car outside of it has left the map.
static func world_bounds(margin: float = 30.0) -> Rect2:
	if not _wb_ok:
		var n: int = node_count()
		if n == 0:
			return Rect2(-1.0e6, -1.0e6, 2.0e6, 2.0e6)
		var lo: Vector2 = node_pos(0)
		var hi: Vector2 = lo
		for i in range(1, n):
			var w: Vector2 = node_pos(i)
			lo = lo.min(w)
			hi = hi.max(w)
		_wb = Rect2(lo, hi - lo)
		_wb_ok = true
	return Rect2(to_world(_wb.position), _wb.size).grow(margin)


## Local position of node i (CityRoot space).
static func node_pos(i: int) -> Vector2:
	return Vector2(float(NODES[i * 4]), float(NODES[i * 4 + 1]))


## Half extent of the crossing box at node i: x = half width of the vertical street (along x), y = of the horizontal street (along z).
static func node_half_widths(i: int) -> Vector2:
	return Vector2(float(NODES[i * 4 + 3]), float(NODES[i * 4 + 2]))


static func edge_ends(k: int) -> Vector2i:
	return Vector2i(int(EDGES[k * 3]), int(EDGES[k * 3 + 1]))


static func edge_width(a: int, b: int) -> float:
	_ensure()
	return float(_width.get(a * 1000 + b, 11.0))


static func neighbours(i: int) -> Array:
	_ensure()
	return _adj[i]


## A crossing where cars must give way / wait (3 or more streets meet).
static func is_junction(i: int) -> bool:
	_ensure()
	return (_adj[i] as Array).size() >= 3


static func is_dead_end(i: int) -> bool:
	_ensure()
	return (_adj[i] as Array).size() == 1


## Nodes a car that came from `from_node` and stands at `at` may drive to (it only turns back at a dead end).
static func next_nodes(from_node: int, at: int) -> Array:
	_ensure()
	var out: Array = []
	for n in (_adj[at] as Array):
		if int(n) != from_node:
			out.append(int(n))
	if out.is_empty():
		out.append(from_node)
	return out


static func to_world(p: Vector2) -> Vector2:
	return NpcPathData.to_world(p)


## Distance from node i, along direction d, where the cars stop (kerb of the crossing street + setback).
static func _cut(i: int, d: Vector2) -> float:
	_ensure()
	if (_adj[i] as Array).size() == 1:
		return 0.0
	var hw: float = float(NODES[i * 4 + 3]) if absf(d.x) > absf(d.y) else float(NODES[i * 4 + 2])
	return hw + STOP_SETBACK if hw > 0.0 else 0.0


## Right-hand lane of the edge a->b: [start, end] in CityRoot space. `end` is the stop line before node b.
static func lane_points(a: int, b: int) -> PackedVector2Array:
	var pa: Vector2 = node_pos(a)
	var pb: Vector2 = node_pos(b)
	var d: Vector2 = (pb - pa).normalized()
	var n := Vector2(-d.y, d.x)          # right of the driving direction (x right, z towards the viewer)
	var off: float = edge_width(a, b) * LANE_OFFSET_K
	var cut_a: float = _cut(a, d)
	var cut_b: float = _cut(b, d)
	var room: float = maxf(pa.distance_to(pb) - 1.0, 0.0)   # very short streets: shrink both cuts so the lane never runs backwards
	if cut_a + cut_b > room and cut_a + cut_b > 0.0:
		var k: float = room / (cut_a + cut_b)
		cut_a *= k
		cut_b *= k
	var s: Vector2 = pa + d * cut_a + n * off
	var e: Vector2 = pb - d * cut_b + n * off
	return PackedVector2Array([s, e])


## Path through the crossing at b for a car that drives a->b->c (c == a is a U-turn at a dead end): from the stop line
## of lane a->b to the start of lane b->c, as a cubic curve with `steps` segments.
static func connector(a: int, b: int, c: int, steps: int = 8) -> PackedVector2Array:
	var pb: Vector2 = node_pos(b)
	var d_in: Vector2 = (pb - node_pos(a)).normalized()
	var d_out: Vector2 = (node_pos(c) - pb).normalized()
	var p0: Vector2 = lane_points(a, b)[1]
	var p3: Vector2 = lane_points(b, c)[0]
	var k: float = maxf(p0.distance_to(p3) * (0.7 if c == a else 0.5), 0.5)
	var p1: Vector2 = p0 + d_in * k
	var p2: Vector2 = p3 - d_out * k
	var out := PackedVector2Array()
	for s in range(steps + 1):
		var t: float = float(s) / float(steps)
		var u: float = 1.0 - t
		out.append(p0 * (u * u * u) + p1 * (3.0 * u * u * t) + p2 * (3.0 * u * t * t) + p3 * (t * t * t))
	return out
