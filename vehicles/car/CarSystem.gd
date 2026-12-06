extends Node
const FpsMode = preload("res://world/maps/FpsMode.gd")
const MineState = preload("res://world/maps/MineState.gd")
## The cars (BMW M4 + Toyota GR Supra + Dodge Challenger SRT + Nissan 4x4 + Audi RS6 Avant, see Car.gd PROFILES) are NOT in the world at the start: each waits hidden far outside the map (STASH_POS) until the player calls it from the phone.
## request_car(callback): used by the phone's cars app ("طلب"). Moves the car to a free spot AROUND the player
## (flat ground, nothing inside the car's footprint, nothing between the player and the car). callback gets {"ok": bool, "msg": String}.

const STASH_POS := Vector3(-6000.0, -300.0, 6000.0)   # where the car waits (hidden, far outside the 120 m map)
const DISTS: Array[float] = [4.2, 5.2, 6.5, 8.0, 10.0, 13.0, 16.0, 20.0, 26.0]   # distance from the player (m), nearest first
const STEPS := 16                                                    # directions tried per distance (22.5 deg apart)
const CLEAR_HALF := Vector3(1.3, 0.75, 3.0)                          # free space the car needs (half sizes: sideways, height, lengthways)
const CLEAR_LIFT := 0.45                                             # the box starts this high above the ground (kerbs / small bumps are allowed)
const MAX_STEP_Y := 0.6                                              # the spot may differ this much in height from the player's feet
const MAX_FLAT_DY := 0.3                                             # the ground under the 4 corners of the car may differ this much

const CAR_IDS: Array[String] = ["bmw", "supra", "challenger", "nissan", "audi", "m5", "landcruiser", "camry", "matv"]
const CAR_NODE_NAMES := {"bmw": "BMW_M4", "supra": "Toyota_GR_Supra", "challenger": "Dodge_Challenger_SRT", "nissan": "Nissan_4x4", "audi": "Audi_RS6_Avant", "m5": "Sport_Sedan_M5", "landcruiser": "Toyota_Land_Cruiser_LC300", "camry": "Toyota_Camry", "matv": "MATV_Armored"}
var _cars: Dictionary = {}   # car id -> CarVehicle
var _car: CarVehicle         # the car of the request that is being answered right now
var _relaxed := false   # second search pass: allows a little slope / unevenness and does not need a clear line to the player
var _pending: Array = []   # {"cb": Callable, "id": String}


func _ready() -> void:
	add_to_group("car_system")
	var n := 0
	for id in CAR_IDS:
		var c := CarVehicle.new()
		c.car_id = id   # must be set before add_child (Car.gd reads it in _ready)
		c.name = String(CAR_NODE_NAMES[id])
		c.visible = false
		c.position = STASH_POS + Vector3(40.0 * float(n), 0.0, 0.0)   # every car waits on its own spot
		add_child(c)
		_cars[id] = c
		# a car that waits hidden in the stash must cost nothing: the perf log showed 9 cars = 7000 nodes with Car / CarDamage / VehicleImpact /
		# TyreFx / CarMirrorScreens / CarDashGauges all running every frame (process=9 physics=9 each) while only one car (or none) is in the world.
		# process_mode DISABLED also takes the chassis body out of the physics space; it wakes up by itself the moment the car becomes visible.
		c.visibility_changed.connect(_sync_car_sleep.bind(c))
		_sync_car_sleep(c)
		n += 1


## Visible car = awake (inherits the pause / process state of the tree), hidden car = asleep (no scripts, no physics body).
func _sync_car_sleep(c: Node) -> void:
	if c == null or not is_instance_valid(c):
		return
	var want: Node.ProcessMode = Node.PROCESS_MODE_INHERIT if (c as Node3D).visible else Node.PROCESS_MODE_DISABLED
	if c.process_mode != want:
		c.process_mode = want


var _guard_t: float = 0.0
var _void_t: float = 1.0


## Section 3 (world separation): every car goes back to its hidden waiting spot (STASH_POS) with no speed and no remote state.
## Called when a world is left or a new one starts (MainMenu), so a car of the old world never shows up in the next one.
## A car that somebody sits in is skipped (it is never moved from under the driver).
func stash_all() -> void:
	_pending.clear()
	var n := 0
	for id in CAR_IDS:
		var c: CarVehicle = _cars.get(id)
		if c != null and is_instance_valid(c):
			if c.state != CarVehicle.S.IDLE or c.gunner_local:
				c.force_release()   # the driver is put out first: the car never goes to the next map with him inside
			if c.state == CarVehicle.S.IDLE:
				_stash_car(c, n)
		n += 1


## Section 7: the cars standing in the world (parked or driven) as [{id, p:[x,y,z], y:yaw}] for BuildSave (the cars waiting in the stash are not listed).
func world_cars() -> Array:
	var out: Array = []
	for id in CAR_IDS:
		var c: CarVehicle = _cars.get(id)
		if c == null or not is_instance_valid(c) or not c.visible:
			continue
		var xf: Transform3D = c.chassis.global_transform if c.chassis != null else c.global_transform
		if xf.origin.y < -100.0 or not xf.origin.is_finite():
			continue
		out.append({"id": id, "p": [snappedf(xf.origin.x, 0.01), snappedf(xf.origin.y, 0.01), snappedf(xf.origin.z, 0.01)], "y": snappedf(xf.basis.get_euler().y, 0.001)})
	return out


## Section 7: puts the saved cars back where they were left (same look as always, upright, no speed). Cars somebody sits in are skipped.
func restore_cars(list: Array) -> void:
	if FpsMode.active or MineState.is_inside():
		return
	for r in list:
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = r
		var c: CarVehicle = _cars.get(String(d.get("id", "")))
		var p = d.get("p", null)
		if c == null or not is_instance_valid(c) or typeof(p) != TYPE_ARRAY or (p as Array).size() < 3:
			continue
		if c.state != CarVehicle.S.IDLE or c.is_driven_remotely():
			continue
		var pos := Vector3(float(p[0]), float(p[1]) + 0.25, float(p[2]))
		if not pos.is_finite() or pos.y < -100.0:
			continue
		_car = c
		_place(Transform3D(Basis(Vector3.UP, float(d.get("y", 0.0))), pos))


func _stash_car(c: CarVehicle, n: int) -> void:
	var xf := Transform3D(Basis.IDENTITY, STASH_POS + Vector3(40.0 * float(n), 0.0, 0.0))
	c.global_transform = xf
	if c.chassis != null:
		c.chassis.global_transform = xf
		c.chassis.linear_velocity = Vector3.ZERO
		c.chassis.angular_velocity = Vector3.ZERO
	c.mark_placed()          # drops remote / blast / righting leftovers
	c._authority = false     # nobody re-broadcasts the old pose of a car that is not in the world
	c.visible = false         # last: puts the car to sleep only after it was moved and stopped


func _physics_process(delta: float) -> void:
	if FpsMode.active:   # the FPS team map has no vehicles: a car that leaked in (old world, a late network packet) goes away at once
		_guard_t -= delta
		if _guard_t <= 0.0:
			_guard_t = 0.4
			for id in CAR_IDS:
				var gc: CarVehicle = _cars.get(id)
				if gc != null and is_instance_valid(gc) and gc.visible and gc.state == CarVehicle.S.IDLE:
					_stash_car(gc, CAR_IDS.find(id))
	_void_t -= delta
	if _void_t <= 0.0:   # a parked car that fell out of the world (void / glitch) or got NaN physics numbers goes back to the stash instead of falling forever
		_void_t = 1.0
		for vid in CAR_IDS:
			var vc: CarVehicle = _cars.get(vid)
			if vc == null or not is_instance_valid(vc) or not vc.visible or vc.chassis == null or vc.state != CarVehicle.S.IDLE or vc.is_driven_remotely():
				continue
			var vp: Vector3 = vc.chassis.global_position
			if not vp.is_finite() or vp.y < -80.0 or vp.length() > 3000.0:
				_stash_car(vc, CAR_IDS.find(vid))
	if _cars.is_empty() or _pending.is_empty():
		return
	var reqs := _pending.duplicate()
	_pending.clear()
	for rq in reqs:
		_car = _cars.get(String(rq["id"]), _cars[CAR_IDS[0]])
		var res := _do_request()
		var cb: Callable = rq["cb"]
		if cb.is_valid():
			cb.call(res)


## The physics queries must run inside the physics step, so the request is answered on the next physics frame.
func request_car(callback: Callable, id: String = "") -> void:
	if FpsMode.active:   # the FPS team map: no vehicles
		if callback.is_valid():
			callback.call({"ok": false, "msg": "غير متاح في هذا الماب"})
		return
	if MineState.is_inside():   # inside a mining cave: no cars (and no phone)
		if callback.is_valid():
			callback.call({"ok": false, "msg": "لا يمكن طلب سيارة داخل المنجم"})
		return
	if id == "":
		id = String(get_meta("req_car", CAR_IDS[0]))   # the phone sets this meta right before calling
	_pending.append({"cb": callback, "id": id})


func _do_request() -> Dictionary:
	var p := get_tree().get_first_node_in_group("player") as CharacterPlayer
	if p == null or p.is_dead():
		return {"ok": false, "msg": "غير متاح الآن"}
	if _car.has_gunner() or _car.is_driven_remotely() or (_car.state != CarVehicle.S.IDLE):   # (a parked copy that only glides to its final pose is NOT "in use": before it blocked the request for up to 0.7 s after every heartbeat)
		return {"ok": false, "msg": "السيارة مستخدمة من لاعب آخر"}   # another player is driving this car right now: it cannot be pulled away from him
	for c in _cars.values():   # the player is inside ANY of the cars
		if (c as CarVehicle).state != CarVehicle.S.IDLE:
			return {"ok": false, "msg": "أنت داخل السيارة"}
	if p.car_busy:
		return {"ok": false, "msg": "أنت داخل السيارة"}
	_car.repair_wreck()   # a burnt / badly damaged car comes back as a new one
	var space := get_viewport().world_3d.direct_space_state
	var ex: Array[RID] = [_car.collision_rid]
	if p is CollisionObject3D:
		ex.append((p as CollisionObject3D).get_rid())
	var base := p.global_position
	var fwd := -p.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var base_ang := atan2(fwd.x, fwd.z)
	for pass_i in 2:
		_relaxed = pass_i == 1
		var res := _search(space, ex, base, base_ang)
		if bool(res.get("ok", false)):
			return res
	_relaxed = false
	return {"ok": false, "msg": "لا يوجد مكان خالٍ حولك، انتقل إلى مكان أوسع"}


func _search(space: PhysicsDirectSpaceState3D, ex: Array[RID], base: Vector3, base_ang: float) -> Dictionary:
	for dist in DISTS:
		for i in STEPS:
			# 0, +1, -1, +2, -2 ... steps: the spots in front of the player come first
			var k := (i + 1) >> 1
			var ang := base_ang + (float(k) if i % 2 == 1 else -float(k)) * TAU / float(STEPS)
			var dir := Vector3(sin(ang), 0.0, cos(ang))
			var spot := _check_spot(space, ex, base, base + dir * dist, dir)
			if not spot.is_empty():
				_place(spot["xf"])
				return {"ok": true, "msg": "السيارة وصلت"}
	return {"ok": false}


## Puts the car on the spot: no leftover speed, the physics body jumps with it (no rolling away / no ghost at the old place).
func _place(xf: Transform3D) -> void:
	_car.visible = true       # first: wakes the sleeping car (scripts + physics body) before it is moved
	_car.global_transform = xf
	if _car.chassis != null:
		_car.chassis.global_transform = xf
		_car.chassis.linear_velocity = Vector3.ZERO
		_car.chassis.angular_velocity = Vector3.ZERO
	_car.mark_placed()        # drops any leftover remote / blast / righting state of the car (FIX section 1)
	_car.apply_local_look()   # السيارة اللي طلبتها تجي بنفس شكلها المحفوظ في الكراج
	_car._authority = true    # I placed it: my device re-broadcasts it while it is parked
	var lan := get_tree().get_first_node_in_group("lan_net")
	if lan != null and lan.has_method("send_car_place"):
		lan.call("send_car_place", _car)   # everybody sees it appear right now (reliable), not only when somebody sits in it
	# (a car's place is NOT saved: the world file keeps pieces only)


## Returns {"xf": Transform3D} when a car fits at spot (driver side towards the player), otherwise {}.
func _check_spot(space: PhysicsDirectSpaceState3D, ex: Array[RID], player_pos: Vector3, spot: Vector3, dir: Vector3) -> Dictionary:
	if MineState.blocks_point(spot, 5.0) or MineState.blocks_point(player_pos + (spot - player_pos) * 0.5, 4.0):
		return {}   # never put a car inside / right at a mine entrance
	var to_p := -dir
	var yaw := atan2(-to_p.z, to_p.x)   # car +X (driver side) points to the player
	var basis := Basis(Vector3.UP, yaw)
	var g := _ground(space, ex, Vector3(spot.x, player_pos.y, spot.z))
	if g.is_empty() or absf(float(g["y"]) - player_pos.y) > MAX_STEP_Y or float(g["ny"]) < (0.85 if _relaxed else 0.93):
		return {}
	var gy: float = g["y"]
	# the ground under the four corners must be as flat as under the middle (no steps, no ditches)
	for cx in [-1.0, 1.0]:
		for cz in [-2.4, 2.4]:
			var cp: Vector3 = Vector3(spot.x, 0.0, spot.z) + basis * Vector3(cx, 0.0, cz)
			var cg := _ground(space, ex, Vector3(cp.x, player_pos.y, cp.z))
			if cg.is_empty() or absf(float(cg["y"]) - gy) > (MAX_FLAT_DY * 2.0 if _relaxed else MAX_FLAT_DY):
				return {}
	# nothing inside the space the car needs
	var box := BoxShape3D.new()
	box.size = CLEAR_HALF * 2.0
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = box
	sq.transform = Transform3D(basis, Vector3(spot.x, gy + CLEAR_LIFT + CLEAR_HALF.y, spot.z))
	sq.collision_mask = 1
	sq.exclude = ex
	if not space.intersect_shape(sq, 1).is_empty():
		return {}
	# nothing (wall, fence...) between the player and the car
	var rq := PhysicsRayQueryParameters3D.create(player_pos + Vector3.UP * 1.2, Vector3(spot.x, gy + 1.2, spot.z), 1)
	rq.exclude = ex
	if not _relaxed and not space.intersect_ray(rq).is_empty():
		return {}
	return {"xf": Transform3D(basis, Vector3(spot.x, gy, spot.z))}


## Ground under a point: a ray from 2.5 m above the player's feet downwards (so a roof above is not mistaken for the ground).
func _ground(space: PhysicsDirectSpaceState3D, ex: Array[RID], at: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 2.5, at + Vector3.DOWN * 3.0, 1)
	q.exclude = ex
	var h := space.intersect_ray(q)
	if h.is_empty():
		return {}
	return {"y": (h["position"] as Vector3).y, "ny": (h["normal"] as Vector3).y}
