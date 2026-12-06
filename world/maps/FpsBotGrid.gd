extends RefCounted
## شبكة مسارات للروبوتات (الماب بدون navmesh): تُبنى مرة عند بدء المباراة على دفعات صغيرة كل فريم (ما تسبب تقطيع)،
## وبعدها FpsBotMove يلاقي مسار A* حول الجدران بدل ما يمشي بخط مستقيم ويعلق.
##   - خلايا 1م على كل الماب، وكل خلية فيها لحد 3 طبقات أرض (أدوار/جسور/تحت سقف).
##   - الخلية صالحة لو الأرض مو شديدة الميلان وكبسولة الروبوت تسع فوقها (نفس كبسولة FpsBotMove).
##   - الجيران (8 اتجاهات) يتوصلون لو فرق الارتفاع <= STEP ولا في جدار رفيع بينهم.
## الاستعمال: FpsBotGrid.current (المباراة تضبطه)، find_path(from, to) -> PackedVector3Array (فاضي لو غير جاهز/ما في مسار).

const CELL: float = 1.0
## حدود ماب الـFPS (قياس فعلي: x -41..41، z -31..31). شبكة مستطيلة بدل مربع كبير = أقل من نصف الخلايا (أخف بكثير).
const X_MIN: float = -42.0
const Z_MIN: float = -32.0
const NX: int = 85
const NZ: int = 65
const MAX_LAYERS: int = 3
const MASK_WORLD: int = 1
const STEP: float = 0.7            # أقصى فرق ارتفاع بين خليتين متجاورتين (درج/قفزة)
const START_Y: float = 12.0
const END_Y: float = -2.0
const RADIUS: float = 0.36
const LIFT: float = 0.45           # نفس STEP_H بـ FpsBotMove
const SHAPE_H: float = 1.35        # نفس BODY_H - STEP_H بـ FpsBotMove
const MAX_SNAP: float = 4.0        # أبعد مسافة بين موضع الروبوت وأقرب نقطة بالشبكة

static var current: RefCounted = null

var ready: bool = false
var astar: AStar3D = AStar3D.new()

var _layers: Array = []            # لكل خلية: PackedFloat32Array بارتفاعات الأرض
var _phase: int = 0                # 0 أخذ عينات، 1 توصيل
var _cursor: int = 0
var _shape: CapsuleShape3D = null
var _query: PhysicsShapeQueryParameters3D = null
const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, -1)]


func _init() -> void:
	_layers.resize(NX * NZ)
	_shape = CapsuleShape3D.new()
	_shape.radius = RADIUS
	_shape.height = SHAPE_H
	_query = PhysicsShapeQueryParameters3D.new()
	_query.shape = _shape
	_query.collision_mask = MASK_WORLD
	_query.margin = 0.01


## يشتغل ضمن ميزانية وقت (ميكروثانية) كل فريم لين يخلص.
func step(space: PhysicsDirectSpaceState3D, budget_us: int) -> void:
	if ready or space == null:
		return
	var t0: int = Time.get_ticks_usec()
	while Time.get_ticks_usec() - t0 < budget_us:
		if _cursor >= NX * NZ:
			if _phase == 0:
				_phase = 1
				_cursor = 0
				continue
			ready = true
			return
		if _phase == 0:
			_sample(space, _cursor)
		else:
			_connect(space, _cursor)
		_cursor += 1


func _cell_pos(ix: int, iz: int) -> Vector2:
	return Vector2(X_MIN + float(ix) * CELL, Z_MIN + float(iz) * CELL)


func _sample(space: PhysicsDirectSpaceState3D, cell: int) -> void:
	var ix: int = cell % NX
	var iz: int = cell / NX
	var xz: Vector2 = _cell_pos(ix, iz)
	var ys := PackedFloat32Array()
	var y: float = START_Y
	for attempt in MAX_LAYERS * 2:
		var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(xz.x, y, xz.y), Vector3(xz.x, END_Y, xz.y), MASK_WORLD))
		if hit.is_empty():
			break
		var hp: Vector3 = hit["position"]
		y = hp.y - 0.3
		if (hit["normal"] as Vector3).y < 0.6:
			continue
		_query.transform = Transform3D(Basis.IDENTITY, Vector3(xz.x, hp.y + LIFT + SHAPE_H * 0.5, xz.y))
		if not space.intersect_shape(_query, 1).is_empty():
			continue
		ys.append(hp.y)
		astar.add_point(cell * MAX_LAYERS + ys.size() - 1, Vector3(xz.x, hp.y, xz.y))
		if ys.size() >= MAX_LAYERS:
			break
	_layers[cell] = ys


## أقرب طبقة بخلية بارتفاع قريب من y (أو -1).
func _layer_near(cell: int, y: float) -> int:
	var ys = _layers[cell]
	if ys == null:
		return -1
	var best: int = -1
	var best_d: float = STEP + 0.001
	for l in (ys as PackedFloat32Array).size():
		var d: float = absf((ys as PackedFloat32Array)[l] - y)
		if d < best_d:
			best_d = d
			best = l
	return best


func _connect(space: PhysicsDirectSpaceState3D, cell: int) -> void:
	var ys = _layers[cell]
	if ys == null or (ys as PackedFloat32Array).is_empty():
		return
	var ix: int = cell % NX
	var iz: int = cell / NX
	var a_xz: Vector2 = _cell_pos(ix, iz)
	for l in (ys as PackedFloat32Array).size():
		var y: float = (ys as PackedFloat32Array)[l]
		var a_id: int = cell * MAX_LAYERS + l
		for d in DIRS:
			var nx: int = ix + d.x
			var nz: int = iz + d.y
			if nx < 0 or nx >= NX or nz < 0 or nz >= NZ:
				continue
			var ncell: int = nz * NX + nx
			var nl: int = _layer_near(ncell, y)
			if nl < 0:
				continue
			if d.x != 0 and d.y != 0:   # قطري: لازم الخليتين الجانبيتين مفتوحتين (ما يقص الزاوية)
				if _layer_near(iz * NX + nx, y) < 0 or _layer_near(nz * NX + ix, y) < 0:
					continue
			var ny: float = (_layers[ncell] as PackedFloat32Array)[nl]
			var b_xz: Vector2 = _cell_pos(nx, nz)
			var from := Vector3(a_xz.x, y + 0.9, a_xz.y)
			var to := Vector3(b_xz.x, ny + 0.9, b_xz.y)
			if not space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, MASK_WORLD)).is_empty():
				continue   # جدار رفيع بين الخليتين
			astar.connect_points(a_id, ncell * MAX_LAYERS + nl, true)


## مسار من from إلى to (نقاط على الأرض). فاضي لو الشبكة مو جاهزة أو ما في مسار أو الروبوت بعيد عن الشبكة.
func find_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	if not ready or astar.get_point_count() == 0:
		return PackedVector3Array()
	var a: int = astar.get_closest_point(from)
	var b: int = astar.get_closest_point(to)
	if a < 0 or b < 0:
		return PackedVector3Array()
	if astar.get_point_position(a).distance_to(from) > MAX_SNAP:
		return PackedVector3Array()
	return astar.get_point_path(a, b)
