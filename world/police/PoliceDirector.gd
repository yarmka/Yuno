class_name PoliceDirector
extends Node
## Police section 5 (replaces the temporary section 3 director): spawns the police and runs the chase. Child of WantedSystem.
##   * stars 0 -> n: COPS_FOR[n] cops appear SPAWN_DIST m away (out of view) and chase; from 2 stars police cars (1 per 2 stars, max 3) arrive on
##     the street lanes (road data only), out of view;
##   * every cop has a PoliceFootAI (street routes, straight when the line is clear, ring slots = encirclement);
##   * every car has a role (PoliceCar): chase / ram (the nearest one, from 2 stars) / intercept (the others, a block AHEAD of the player's car);
##   * the player's car + speed are read here once per frame and given to the cars (goal, goal_vel, goal_car);
##   * only the nearest police car plays its siren; a car that is left far behind (off screen) is put back on a street near the player;
##   * a cop at DEMAND_DIST m calls PoliceFine.demand() (1-3 stars); a cop that sees the player calls WantedSystem.note_seen();
##   * stars back to 0: cars drive away, cops walk away and disappear after LEAVE_S s.
## Squad AI (this file + PoliceRadio): every second the cops on foot get a ROLE by where they stand (_assign_squad): front (comes in from where the
## player is facing), flank_l / flank_r (the two sides), rear (cuts the back), fire (covering fire from far, takes cover) and tyre (shoots his tyres
## when he drives). The cars: ram / flank (drives alongside the player's car) / intercept (blocks ahead) / chase. From 3 stars a police car carries a
## WINDOW GUNNER (PoliceCar.gunner: half his body out of the window, patrol = pistol, SWAT (4 stars+) = M4) who shoots across at the player.
## Orders and answers are shown as radio bubbles over their heads (PoliceRadio).
## Section 6 (4 stars, no fine): while the player DRIVES the cops on foot first shoot the tyres of his car (TyreFx / Car.tyre_shot) for up to TYRE_PHASE_S s or
## until TYRES_ENOUGH tyres are flat; then (and always when he is on foot) they shoot him with lethal force. 3 stars = more police only, no shooting.

const SWAT_FOR := {3: 2, 4: 8, 5: 14, 6: 20}   # section 7: how many of the cops are SWAT (4 stars and up); the rest are patrol
const COPS_FOR := {1: 3, 2: 6, 3: 10, 4: 14, 5: 20, 6: 26}   # section 6: 3 stars = more police (4), 4 stars = 6
const SPAWN_DIST: float = 30.0
const DEMAND_DIST: float = 7.0
const LEAVE_S: float = 8.0
const THINK: float = 0.25
const ROLE_S: float = 1.0
const RAM_FROM_DIST: float = 70.0
const CAR_FAR: float = 170.0
const RPG_COPS: int = 3                 # section 8 (6 stars): this many SWAT carry an RPG
const RPG_MIN: float = 18.0             # m: an RPG soldier fires only from this far (rocket blast) ...
const RPG_MAX: float = 75.0             # ... up to this far, every RPG_EVERY seconds
const RPG_EVERY: float = 5.5
const TIGER_ID := "police_tiger"
const TIGER_GUN_RANGE: float = 70.0
const TIGER_HIT: float = 0.30
const TIGER_DMG: float = 9.0
const MAX_COPS: int = 28                # section 9: hard cap of active cops (patrol + SWAT) ...
const MAX_CARS: int = 11                 # ... and of police cars (the Tiger included)
const MAX_SIRENS: int = 2               # sirens that can be heard at once (the nearest ones) ...
const SIREN_HEARD: float = PoliceCar.SIREN_RANGE        # ... and only inside this distance
const FAR_THINK: float = 90.0           # a cop farther than this thinks only once per second
const POOL_MAX: int = 6                 # parked cops kept for reuse (per type)
const CORPSE_MAX: int = 4               # police corpses (ragdolls) kept at once
const REFILL_S: float = 5.0            # dead cops / missing cars are replaced after this
const COP_FAR_ANIM: float = 80.0        # m from the camera: frozen pose
const STATION_RANGE: float = 260.0      # the station provides spawn spots while the player is this near
const LOD_FAR: float = 130.0            # police cars: no wheel animation beyond this ...
const LOD_HIDE: float = 230.0           # ... hidden beyond this
const PERF_S: float = 1.0
const CULL_S: float = 0.2              # off-screen test of the cops (their skeleton modifiers rest while nobody can see them)
const CULL_NEAR: float = 5.0          # closer than this a cop is always treated as seen
const FIRE_FROM_STARS: int = 4          # section 6: no shooting before 4 stars (1-3 = fine only)
const TYRE_RANGE: float = 55.0          # m: a cop shoots tyres / the player from this far at most
const TYRE_PHASE_S: float = 4.0        # s of tyre shooting at most; after that (or when the car is stopped by flats) the force becomes lethal
const TYRES_ENOUGH: int = 2             # flat tyres that count as "the car is stopped"

var _w: WantedSystem
var _cops: Array[PoliceCop] = []
var _cars: Array[PoliceCar] = []
var _ais: Dictionary = {}               # cop instance id -> PoliceFootAI
var _role_t: float = 0.0
var _car_t: float = 0.0
var _pcar: RigidBody3D = null           # the car the player drives (null = on foot)
var _goal := Vector3.ZERO
var _goal_vel := Vector3.ZERO
var _in_car: bool = false
var _pcar_node: Node = null              # the Car node (script with tyre_shot) of the player's car
var _heli: PoliceHeli = null              # section 8: the police helicopter (6 stars)
var _rpg_t: Dictionary = {}              # cop instance id -> seconds until its next rocket
var _pool: Array[PoliceCop] = []         # parked patrol cops (section 9)
var _far: Dictionary = {}                # cop instance id -> seconds since its last think (far cops)
var _last_d: Dictionary = {}             # cop instance id -> distance at its last think
var _perf_t: float = 0.0
var _cull_t: float = 0.0
var _perf: Node = null                   # PerformanceManager (frame-time scale), looked up lazily
var _used_spots: int = 0
var _tyre_t: float = 0.0                 # s spent shooting tyres in this pursuit
var _pool_swat: Array[PoliceCop] = []
var _stamp: Dictionary = {}              # cop instance id -> ms of its last think
var _next: int = 0                       # round-robin: the thinking is spread over the frames
var _debt: float = 0.0
var _refill_t: float = 0.0
var _filling_cars: bool = false
var _intel := PoliceIntel.new()
var _eyes_t: float = 0.0
var _eyes_i: int = 0
var _ram_cd: float = 0.0
const COP_RAGDOLL_SPEED: float = 0.56   # m/s (= 2 km/h): a car touching an officer at this speed or more throws him down (ragdoll)
const CAR_GAP: float = 9.0               # m: a new police car never spawns closer than this to another police car
const RUN_OVER_SPEED: float = 3.0        # m/s: the player's car hurts / shoves the police from this speed
const SWAT_WARM: int = 3                  # SWAT bodies built on the loading screen
const CAR_SIGHT: float = 60.0            # m: a police car with a clear line sees the player
const COP_LOST: float = 150.0            # m: a cop this far and off screen is recycled (a fresh one joins nearer)
const SHADOW_DIST: float = 28.0          # m from the camera: cops cast no shadow beyond this
const GUNNER_FROM_STARS: int = 3        # a police car carries a window gunner from this many stars (aims only until FIRE_FROM_STARS)
const MAX_GUNNERS: int = 5
const GUNNER_RANGE: float = 48.0        # m: the gunner sees / shoots the player from this far
const GUNNER_ARC_DOT: float = -0.42     # he cannot shoot through the car: the target must be on his side (cos of 115 deg)
const SQUAD_RADIO_COOLDOWN_MS: int = 6000   # one cop gets a spoken order at most this often
const SPOT_CALL_S: float = 6.0          # "Suspect spotted!" at most this often
const FRONT_RING := 6.0
const FLANK_RING := 9.0
const REAR_RING := 11.0
const FIRE_RING := 15.0
const TYRE_RING := 12.0
var _front_ang: float = 0.0              # smoothed angle (x/z plane) of the direction the player faces / drives
var _radio_cd: Dictionary = {}           # cop instance id -> ms until it may get another spoken order
var _was_known: bool = true
var _spot_cd: float = 0.0
var _tyres_called: bool = false
var _backup: int = 0                     # extra cars called by radio during a long pursuit (2+ stars)
var _backup_t: float = 0.0
const BACKUP_EVERY: float = 9.0         # s of pursuit (2+ stars, the player not caught) until the next car is called in
const BACKUP_MAX: int = 5


func _ready() -> void:
	_w = get_parent() as WantedSystem
	_w.stars_changed.connect(_on_stars)


## Loading-screen warm-up (PoliceWarm): builds one patrol cop ahead of time and parks it in the pool, so the first pursuit does not
## have to instantiate the heavy Player body, the outfit, the "POLICE" text and the exit-car clip in the middle of the game.
func prewarm_cop() -> PoliceCop:
	var swat: bool = _pool.size() >= POOL_MAX
	if swat and _pool_swat.size() >= SWAT_WARM:
		return null
	var c: PoliceCop = PoliceCop.spawn(get_tree().current_scene, Vector3(0.0, -400.0, 0.0), 0.0, swat)
	c._ensure_exit_clip()
	c.park()
	(_pool_swat if swat else _pool).append(c)
	return c


func _player() -> Node3D:
	var p: Variant = _w.get("_player")
	return p as Node3D if p != null and is_instance_valid(p) else null


# ───────────── stars ─────────────

func _on_stars(stars: int, _old: int) -> void:
	var pl0 := _player()
	if pl0 != null and stars > 0:
		_intel.see(pl0.global_position, Vector3.ZERO)   # a new crime: they know where he is
	push_warning("BREADCRUMB police: stars -> %d" % stars)   # flushed at once by ErrorLog: survives a native crash
	_tyre_t = 0.0
	_backup = 0
	_backup_t = 0.0
	_six_sync(stars)
	if stars <= 0:
		for pc in _cars:
			if is_instance_valid(pc):
				pc.leave()
		_cars.clear()
		for c in _cops:
			if is_instance_valid(c) and c.alive:
				_drop_ai(c)
				c.set_far(false)
				c.clear_look()
				if c.exiting:
					c._end_exit(false)
					c.global_position = c.ground_point(c.global_position)
				c.go_to(c.global_position + Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized() * 40.0, &"walk")
				get_tree().create_timer(LEAVE_S).timeout.connect(_retire.bind(c))
		_cops.clear()
		_ais.clear()
		return
	_fill(int(COPS_FOR.get(stars, 1)), int(SWAT_FOR.get(stars, 0)))
	_cars_fill(stars)
	_gunner_top_up()
	if stars >= 6:
		_arm_rpg()


## Section 8: the helicopter exists only at 6 stars; the Tiger and the RPG soldiers are created by _cars_fill / _fill.
func _six_sync(stars: int) -> void:
	if stars >= 6:
		var pl := _player()
		if pl != null and (_heli == null or not is_instance_valid(_heli)) and PoliceGuard.ok("heli"):
			PoliceGuard.begin("heli")
			PoliceGuard.end_after("heli", 6.0)
			_heli = PoliceHeli.spawn(get_tree().current_scene, pl.global_position)
			if _heli != null:
				_heli.player = pl
	elif _heli != null:
		if is_instance_valid(_heli):
			_heli.leave()
		_heli = null


func _arm_rpg() -> void:
	var n: int = 0
	for c in _cops:
		if not is_instance_valid(c) or not c.alive or not c.swat:
			continue
		if not c.rpg:
			if n >= RPG_COPS:
				break
			c.rpg = true
			var wc: Node = c.body.get_node_or_null("Weapons") if c.body != null else null
			if wc != null:
				wc.call("puppet_weapon", "rpg")
			_rpg_t[c.get_instance_id()] = randf_range(1.0, RPG_EVERY)
		if c.rpg:
			n += 1


## 0.35..1: PerformanceManager.traffic_scale() (smoothed frame time); 1 when the manager is not there.
func _perf_scale() -> float:
	if _perf == null or not is_instance_valid(_perf):
		_perf = get_tree().root.find_child("PerformanceManager", true, false)
	if _perf != null and _perf.has_method("traffic_scale"):
		return float(_perf.call("traffic_scale"))
	return 1.0


func _station() -> PoliceStation:
	var st := get_tree().get_first_node_in_group("police_station") as PoliceStation
	var pl := _player()
	if st == null or pl == null or st.global_position.distance_to(pl.global_position) > STATION_RANGE:
		return null
	return st


## A cop is taken from its pool or built.
func _new_cop(pos: Vector3, swat: bool) -> PoliceCop:
	var pool: Array[PoliceCop] = _pool_swat if swat else _pool
	while not pool.is_empty():
		var pc: PoliceCop = pool.pop_back()
		if is_instance_valid(pc) and pc.alive:
			pc.unpark(pos, 0.0)
			return pc
	if not PoliceGuard.take_build_slot():
		return null
	return PoliceCop.spawn(get_tree().current_scene, pos, 0.0, swat)


## A cop for a police car; null when the cap of active cops is reached.
func _car_cop(pos: Vector3, yaw: float, swat: bool) -> PoliceCop:
	if _w == null or _w.stars <= 0 or _alive_cops() >= MAX_COPS or not PoliceGuard.finite(pos):
		return null
	push_warning("BREADCRUMB police: car cop out")
	var c := _new_cop(pos, swat)   # a ready (parked) body first: nothing heavy is built next to the player
	if c != null:
		c.face(yaw)
	return c


## Leaving cop: parked for reuse or freed. A dead one stays as a corpse and removes itself.
func _retire(c: Variant) -> void:
	if not is_instance_valid(c) or not c.alive or c.parked:
		return
	var pool: Array[PoliceCop] = _pool_swat if c.swat else _pool
	if pool.size() < POOL_MAX:
		c.park()
		pool.append(c)
	else:
		c.queue_free()


## Dead / freed cops leave the lists; only CORPSE_MAX corpses stay in the world.
func _cleanup() -> void:
	for i in range(_cops.size() - 1, -1, -1):
		var c: Variant = _cops[i]
		if not is_instance_valid(c) or not c.alive:
			_cops.remove_at(i)
	for d in [_ais, _far, _last_d, _stamp, _rpg_t]:
		for id in d.keys():
			if not is_instance_id_valid(id):
				d.erase(id)
	var corpses: Array = get_tree().get_nodes_in_group("police_corpse")
	for i in maxi(corpses.size() - CORPSE_MAX, 0):
		corpses[i].remove_corpse()


func _alive_cops() -> int:
	var n := 0
	for c in _cops:
		if is_instance_valid(c) and c.alive:
			n += 1
	return n + _gunner_count()   # the window gunners are cops too (cap MAX_COPS)


func _gunner_count() -> int:
	var n := 0
	for pc in _cars:
		if is_instance_valid(pc) and pc.has_gunner():
			n += 1
	return n


func _add_cop(c: PoliceCop) -> void:
	if c == null:   # the spawn gate refused: the next loop / refill tries again
		return
	_cops.append(c)
	_ais[c.get_instance_id()] = PoliceFootAI.attach(c)


func _drop_ai(c: PoliceCop) -> void:
	var id: int = c.get_instance_id()
	if _ais.has(id):
		var ai: Variant = _ais[id]
		if ai != null and is_instance_valid(ai):
			ai.queue_free()
		_ais.erase(id)


func _swat_count() -> int:
	var n := 0
	for c in _cops:
		if is_instance_valid(c) and c.alive and c.swat:
			n += 1
	return n


func _fill(want: int, swat_want: int = 0) -> void:
	var pl := _player()
	if pl == null:
		return
	var scene: Node = get_tree().current_scene
	want = mini(maxi(int(round(float(want) * _perf_scale())), mini(want, 2)), MAX_COPS)   # section 9: cap + frame-time scale (never under 2)
	swat_want = mini(swat_want, want)
	# one cop per frame (building a cop = a whole Player body; several in ONE frame froze weak phones long enough for Android to kill the game)
	var waited: int = 0   # a refused spawn waits; after about 10 s the next refill takes over
	while _swat_count() < swat_want and waited < 600:
		waited += 1
		await get_tree().process_frame
		pl = _player()
		if pl == null or _w == null or _w.stars <= 0 or _swat_count() >= swat_want:
			return
		_add_cop(_new_cop(_spawn_point(pl), true))
	waited = 0
	while _alive_cops() < want and waited < 600:
		waited += 1
		await get_tree().process_frame
		pl = _player()
		if pl == null or _w == null or _w.stars <= 0 or _alive_cops() >= want:
			return
		_add_cop(_new_cop(_spawn_point(pl), false))


## A point SPAWN_DIST m away, preferably behind the camera (out of view); 8 tries, then just any direction.
func _spawn_point(pl: Node3D) -> Vector3:
	var st := _station()   # section 9: the first cops of a pursuit come out of the station (its exits), when the player is near and not looking at it
	if st != null:
		var cam0: Camera3D = get_viewport().get_camera_3d()
		var exits: Array[Vector3] = st.cop_spots()
		if not exits.is_empty():
			var e: Vector3 = exits[_used_spots % exits.size()]
			_used_spots += 1
			if cam0 == null or pl.global_position.distance_to(e) > 60.0 or not cam0.is_position_in_frustum(e + Vector3.UP):
				return e
	var cam: Camera3D = get_viewport().get_camera_3d()
	var best: Vector3 = pl.global_position + Vector3(SPAWN_DIST, 0, 0)
	for i in 8:
		var a: float = randf() * TAU
		var p: Vector3 = pl.global_position + Vector3(cos(a), 0, sin(a)) * (SPAWN_DIST + randf_range(0.0, 12.0))
		best = p
		if cam == null or not cam.is_position_in_frustum(p + Vector3.UP * 1.0):
			break
	return best


# ───────────── cars ─────────────

func _cars_fill(stars: int) -> void:
	if stars < 1 or _filling_cars:
		return
	var want: int = mini(stars + 3, 10) if stars >= 3 else stars + 1   # 1 star: 1 car ... 3 stars: 4 cars ... 6 stars: 7
	want += mini(_backup, BACKUP_MAX) if stars >= 2 else 0   # radio backup in a long pursuit
	want = mini(maxi(int(round(float(want) * _perf_scale())), 1), MAX_CARS - (1 if stars >= 6 else 0))   # section 9: cap + frame-time scale
	_cars = _cars.filter(func(c): return is_instance_valid(c) and (c.car == null or not is_instance_valid(c.car) or not c.car.dead))   # an exploded car no longer counts: a new one comes
	var pl := _player()
	_filling_cars = true
	var tries: int = 0
	while pl != null and tries < 12:
		var need_tiger: bool = _w.stars >= 6 and _tiger() == null
		if not need_tiger and _cars.size() >= want:
			break
		await get_tree().process_frame   # one car per frame
		pl = _player()
		if pl == null or _w == null or _w.stars <= 0:
			break
		var st := get_tree().get_first_node_in_group("police_station") as PoliceStation
		var from_station: bool = st != null and not st.car_spots().is_empty()
		var sp: Dictionary = _station_car_spot(pl) if from_station else _lane_spot(pl, 60.0, 130.0, true)
		if sp.is_empty():   # the yard is busy: wait until the car before has left
			tries += 1
			await get_tree().create_timer(1.0).timeout
			pl = _player()
			if _w == null or _w.stars <= 0:
				break
			continue
		need_tiger = _w.stars >= 6 and _tiger() == null
		var cid: String = TIGER_ID if need_tiger else PoliceCar.IDS[randi() % PoliceCar.IDS.size()]
		var pc := PoliceCar.spawn(get_tree().current_scene, cid, sp["pos"], sp["heading"], _w, 2 if need_tiger else 1, need_tiger)
		if pc == null:
			break
		if from_station:
			pc.exit_path = st.exit_path()
			pc.car.place(sp["pos"], sp["heading"], 0.0)
		pc.cop_factory = _car_cop
		pc.cop_out.connect(_on_cop_out)
		_cars.append(pc)
		_gunner_top_up()
	_filling_cars = false


## Section 9: a free parking mark of the station (no car on it, not on screen when close) for a new police car.
func _station_car_spot(pl: Node3D) -> Dictionary:
	var st := get_tree().get_first_node_in_group("police_station") as PoliceStation   # ANY distance: the cars always leave the station yard
	if st == null:
		return {}
	var spots: Array = st.car_spots()
	spots.shuffle()
	for sp in spots:
		var p: Vector3 = sp["pos"]
		var busy: bool = not _spot_free(p, 5.0)
		if busy:
			continue
		return sp
	return {}


## True when no police car (any, also ones the director forgot or that are wrecks) is closer than `gap` to `p`: no stacked cars.
## Uses PoliceVehicle.pos, NOT global_position: right after place() the node still reports (0,0,0) until the next physics step, so a car that was
## placed this very frame looked "not there" and the next car was put on the same spot (the root of the stacked police cars).
func _spot_free(p: Vector3, gap: float) -> bool:
	for n in get_tree().get_nodes_in_group("police_cars"):
		var v := n as PoliceVehicle
		if v != null and is_instance_valid(v) and v.pos.distance_to(p) < gap:
			return false
	return true


func _tiger() -> PoliceCar:
	for pc in _cars:
		if is_instance_valid(pc) and pc.car != null and pc.car.car_id == TIGER_ID:
			return pc
	return null


func _on_cop_out(c: PoliceCop) -> void:
	if _w != null and _w.stars > 0:
		_add_cop(c)
	elif c != null and is_instance_valid(c) and c.alive:   # the pursuit is over: he walks off like the others
		c.clear_look()
		c.go_to(c.global_position + Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized() * 40.0, &"walk")
		get_tree().create_timer(LEAVE_S).timeout.connect(_retire.bind(c))


## Window gunners: every police car (not the Tiger: it has its roof gun) that has none yet and is still driving gets one while the cap allows.
func _gunner_top_up() -> void:
	if _w == null or _w.stars < GUNNER_FROM_STARS or _perf_scale() < 0.6:
		return
	for pc in _cars:
		if _gunner_count() >= MAX_GUNNERS:
			return
		if not is_instance_valid(pc) or pc.car == null or pc.had_gunner or not pc.is_driving() or pc.car.car_id == TIGER_ID:
			continue
		var g: PoliceCop = _car_cop(pc.car.global_position, pc.car.heading, _w.stars >= FIRE_FROM_STARS)   # rank: SWAT (M4) from 4 stars, else patrol (pistol)
		if g == null:
			return
		pc.mount_gunner(g, _goal)
		PoliceRadio.order(pc.car, g, "gunner")


## A gunner whose car is taken away is handed back to the pool.
func _take_gunner(pc: PoliceCar) -> void:
	var g: PoliceCop = pc.gunner
	pc.dismount_gunner(false)
	if g != null and is_instance_valid(g):
		_retire(g)


## A street lane spot between dmin..dmax from the player, facing along the lane; off screen when `hidden`.
func _lane_spot(pl: Node3D, dmin: float, dmax: float, hidden: bool) -> Dictionary:
	var ne: int = TrafficLanes.edge_count()
	if ne <= 0:
		return {}
	var pxz := Vector2(pl.global_position.x, pl.global_position.z)
	var cam: Camera3D = get_viewport().get_camera_3d()
	for i in 80:
		var ends: Vector2i = TrafficLanes.edge_ends(randi() % ne)
		var a: int = ends.x
		var b: int = ends.y
		if randf() < 0.5:
			a = ends.y
			b = ends.x
		var lane: PackedVector2Array = TrafficLanes.lane_points(a, b)
		var w0: Vector2 = TrafficLanes.to_world(lane[0])
		var w1: Vector2 = TrafficLanes.to_world(lane[1])
		if w0.distance_to(w1) < 8.0:
			continue
		var p: Vector2 = w0.lerp(w1, randf_range(0.2, 0.8))
		var d: float = p.distance_to(pxz)
		if d < dmin or d > dmax:
			continue
		var p3 := Vector3(p.x, pl.global_position.y, p.y)
		if not _spot_free(p3, CAR_GAP):
			continue
		if hidden and cam != null and d < 100.0 and cam.is_position_in_frustum(p3 + Vector3.UP):
			continue
		var dir: Vector2 = (w1 - w0).normalized()
		return {"pos": p3, "heading": atan2(-dir.x, -dir.y)}
	return {}


# ───────────── frame ─────────────

## The player's car (a "cars" node whose chassis is live = seated) while he drives; his velocity either way.
func _read_player(pl: Node3D) -> void:
	_in_car = bool(pl.get("car_busy"))
	_pcar = null
	_pcar_node = null
	if _in_car:
		var best: float = 9.0
		for c in get_tree().get_nodes_in_group("cars"):
			var ch: Variant = c.get("chassis")
			if ch == null or not is_instance_valid(ch) or ch.freeze:
				continue
			var d: float = ch.global_position.distance_to(pl.global_position)
			if d < best:
				best = d
				_pcar = ch
				_pcar_node = c
	if _pcar != null:
		_goal = _pcar.global_position
		_goal_vel = _pcar.linear_velocity
	else:
		_in_car = false
		_goal = pl.global_position
		var v: Variant = pl.get("velocity")
		_goal_vel = v as Vector3 if v is Vector3 else Vector3.ZERO


var _cull_woken: bool = true   # false while some cop may have his modifiers switched off by _cull_tick


func _wake_cops() -> void:
	if _cull_woken:
		return
	_cull_woken = true
	for c in _cops:
		if is_instance_valid(c):
			c.set_offscreen(false)


func _physics_process(delta: float) -> void:
	var _tm: int = GameMonitor.t0()
	_physics_process_timed(delta)
	GameMonitor.t1("PoliceDirector._physics_process", _tm)


func _physics_process_timed(delta: float) -> void:
	var pl := _player()
	if pl == null or _w.stars <= 0:
		_wake_cops()   # no pursuit: nobody is culled any more (the off-screen test below only runs during one)
		return
	if not PoliceGuard.finite(pl.global_position):
		return
	_read_player(pl)
	if not _goal_vel.is_finite():
		_goal_vel = Vector3.ZERO
	var skip: Array[RID] = []
	if pl is CollisionObject3D:
		skip.append((pl as CollisionObject3D).get_rid())
	if _pcar != null and is_instance_valid(_pcar):
		skip.append(_pcar.get_rid())
	PoliceGun.skip = skip
	_intel.tick(delta)
	_player_rams(delta)
	_car_eyes(delta)
	var known: bool = _intel.known()
	var k: int = 0
	for pc in _cars:
		if is_instance_valid(pc):
			pc.goal = _intel.target(_goal, k)
			pc.goal_vel = _goal_vel if known else Vector3.ZERO
			pc.goal_car = _pcar if known else null
			k += 1
	if _heli != null and is_instance_valid(_heli):
		if _heli._pos.is_finite() and not _heli.dead:
			_intel_heli()
		_heli.real = _goal   # the helicopter keeps its OWN memory (PoliceHeli): it does not know where he is just because the radio does
		_heli.real_vel = _goal_vel
	_tiger_gun(pl, delta)
	_gunners_tick(pl, delta)
	_radio_tick(delta)
	if _w.stars >= 2 and _w.stars <= 6:   # a long pursuit: the cops call more cars by radio
		_backup_t += delta
		if _backup_t >= BACKUP_EVERY and _backup < BACKUP_MAX:
			_backup_t = 0.0
			_backup += 1
			_cars_fill(_w.stars)
	_role_t -= delta
	if _role_t <= 0.0:
		_role_t = ROLE_S
		_assign_roles()
		_sirens()
	_perf_t -= delta
	if _perf_t <= 0.0:
		_perf_t = PERF_S
		_perf_tick()
	_cull_t -= delta
	if _cull_t <= 0.0:
		_cull_t = CULL_S
		_cull_tick()
	_refill_t += delta
	if _refill_t >= REFILL_S:
		_refill_t = 0.0
		_fill(int(COPS_FOR.get(_w.stars, 1)), int(SWAT_FOR.get(_w.stars, 0)))
		_cars_fill(_w.stars)
		_gunner_top_up()
		if _w.stars >= 6:
			_arm_rpg()
	_car_t -= delta
	if _car_t <= 0.0:
		_car_t = 1.5
		_relocate_far(pl)


var _ram_touch: Dictionary = {}   # police cars the player's car touched in the last frame (a hit is fresh the first frame)


## The player's car hits the police: officers are run over, police cars take a real crash impulse (CrashPhysics).
func _player_rams(delta: float) -> void:
	_ram_cd = maxf(0.0, _ram_cd - delta)
	var prev_touch: Dictionary = _ram_touch
	_ram_touch = {}
	if _pcar == null or not is_instance_valid(_pcar):
		return
	var v: Vector3 = _pcar.linear_velocity
	var spd: float = v.length()
	if not v.is_finite():
		return
	# FIX: this used to return when the player's car was slower than RUN_OVER_SPEED, so a police car that drove INTO a slow / parked player car
	# was never resolved (nothing pushed it out = it sat inside the car). Only the running-over of officers needs the speed; car-to-car always runs.
	var inv: Transform3D = _pcar.global_transform.affine_inverse()
	for c in _cops.duplicate():
		if spd < COP_RAGDOLL_SPEED:
			break
		if not is_instance_valid(c) or not c.alive or c.exiting:
			continue
		var rel: Vector3 = c.global_position - _pcar.global_position
		if rel.length_squared() > 25.0 or rel.dot(v) <= 0.0:
			continue
		var l: Vector3 = inv * c.global_position
		if absf(l.x) < 1.5 and absf(l.z) < 3.1 and absf(l.y) < 2.2:
			c.run_over(spd, v.normalized())
	# police cars: real crash physics (CrashPhysics): contact point, both masses, spin, friction; the car is not just "shoved"
	for pc in _cars:
		if not is_instance_valid(pc) or pc.car == null or not is_instance_valid(pc.car):
			continue
		var pv: PoliceVehicle = pc.car
		var to: Vector3 = pv.pos - _pcar.global_position
		to.y = 0.0
		if to.length() > 7.0 or to.length() < 0.1:
			continue
		var id: int = pv.get_instance_id()
		# the overlap is removed inside CrashPhysics.rb_vs_body (mass-aware, soft): moving the police car out by the full depth here made
		# it a teleport and took the impulse away (the player's car felt nothing)
		var hit: Dictionary = CrashPhysics.rb_vs_body(_pcar, pv, not prev_touch.has(id))
		if hit.is_empty():
			if prev_touch.has(id):
				_ram_touch[id] = true
			continue
		_ram_touch[id] = true
		if float(hit["closing"]) >= 2.0 and not prev_touch.has(id):
			pv.crash_damage(float(hit["closing"]))   # the player's car hurts the police car it hits (2.5 HP per m/s, like his own car)
			pv.crash_dent(hit["p"], hit["n"], float(hit["closing"]))   # ... and crumples its body where it was hit
		if not prev_touch.has(id) and float(hit["closing"]) >= 1.5:
			pv.crash_sound(clampf(float(hit["closing"]) / 14.0, 0.3, 1.0))
			if float(hit["closing"]) >= RUN_OVER_SPEED and _ram_cd <= 0.0:
				_ram_cd = 0.8
				_w.report("ram_cop")


## One police car per 0.3 s looks for the player (one ray): what it sees, everybody knows.
func _car_eyes(delta: float) -> void:
	_eyes_t -= delta
	if _eyes_t > 0.0 or _cars.is_empty():
		return
	_eyes_t = 0.3
	_eyes_i = (_eyes_i + 1) % _cars.size()
	var pc: Variant = _cars[_eyes_i]
	if not is_instance_valid(pc) or pc.car == null or not is_instance_valid(pc.car):
		return
	var from: Vector3 = pc.car.global_position + Vector3.UP * 1.6
	if from.distance_to(_goal) < CAR_SIGHT and PoliceGun.clear(pc.car, from, _goal + Vector3.UP * 1.5):
		_seen()


## The helicopter sees him from above whenever it is close.
func _intel_heli() -> void:
	_heli.sees = false
	var d: float = Vector2(_heli._pos.x - _goal.x, _heli._pos.z - _goal.z).length()
	if d < PoliceHeli.SIGHT and PoliceGun.clear(_heli, _heli._pos, _goal + Vector3.UP * 1.2):   # a roof / tunnel / tree line in between: it cannot see him
		_heli.sees = true
		_seen()


func _seen() -> void:
	_intel.see(_goal, _goal_vel)
	_w.note_seen()


## Car roles: the player drives -> the nearest car rams (from 2 stars, once within RAM_FROM_DIST), the second one drives ALONGSIDE (flank, from 3 stars: its
## window gunner shoots across), the others block ahead (a second one farther ahead). The player is on foot or stopped -> every car chases (parks near him and
## the cops get out). The cops on foot get squad roles (_assign_squad). Orders are spoken over the radio (PoliceRadio).
func _assign_roles() -> void:
	_cars = _cars.filter(func(c): return is_instance_valid(c) and (c.car == null or not is_instance_valid(c.car) or not c.car.dead))
	var g := Vector2(_goal.x, _goal.z)
	var v := Vector2(_goal_vel.x, _goal_vel.z)
	var moving: bool = _in_car and v.length() > 5.0
	var sorted: Array = _cars.duplicate()
	sorted.sort_custom(func(a, b): return a.xz().distance_to(g) < b.xz().distance_to(g))
	var before: Dictionary = {}
	for pc in sorted:
		before[pc.get_instance_id()] = pc.role
	var k_int: int = 0
	for i in sorted.size():
		var pc: PoliceCar = sorted[i]
		if not pc.is_driving() and pc.role != &"intercept":
			continue
		var d: float = pc.xz().distance_to(g)
		if not moving:
			pc.role = &"chase"
			continue
		var rear: bool = (pc.xz() - g).dot(v) < 0.0   # the car is behind the player's car
		if i == 0 and _w.stars >= GUNNER_FROM_STARS and rear and d < RAM_FROM_DIST and v.length() > 8.0:
			pc.role = &"pit"   # spins him by kicking his tail (a plain ram only from the front / sides)
		elif i == 0 and _w.stars >= 2 and d < RAM_FROM_DIST:
			pc.role = &"ram"
		elif i == 0:
			pc.role = &"chase"
		elif i == 1 and _w.stars >= GUNNER_FROM_STARS and d < RAM_FROM_DIST + 30.0:
			pc.role = &"flank"   # alongside his car: the gunner has a clear side shot
		elif i == 2 and _w.stars >= GUNNER_FROM_STARS and v.length() < 18.0 and d < RAM_FROM_DIST + 30.0:
			pc.role = &"squeeze"   # box-in: one behind (pit / chase), one beside (flank), one in front slowing down
		elif i >= 3 and i % 2 == 1:
			pc.role = &"chase"   # the extra cars close in from their own side (side_angle spreads them all round him)
		else:
			# a blocker only helps while it is AHEAD of the player's direction; if he has already passed it, it chases
			var behind: bool = (pc.xz() - g).dot(v) < 0.0 and d > 10.0
			if pc.role == &"intercept" and behind and pc.blocked_done:
				pc.role = &"chase"
			elif pc.role != &"chase" or not behind:
				pc.role = &"intercept"
				pc.ahead_k = 1.0 + 0.7 * float(k_int)
				k_int += 1
	# the new orders to the cars are said over the radio (one per second at most)
	for i in sorted.size():
		var pc: PoliceCar = sorted[i]
		var was: StringName = before.get(pc.get_instance_id(), pc.role)
		if was != pc.role and pc.car != null and is_instance_valid(pc.car):
			var other: PoliceCar = sorted[(i + 1) % sorted.size()] if sorted.size() > 1 else null
			PoliceRadio.order(pc.car, other.car if other != null and is_instance_valid(other.car) else null, "car_" + String(pc.role))
			break
	_assign_squad(_intel.target(_goal, 0))
	for i in sorted.size():   # cars close in from different sides too
		(sorted[i] as PoliceCar).side_angle = TAU * float(i) / float(sorted.size())


## The direction (angle in the x/z plane) the player faces: his velocity, else where the camera looks.
func _front_angle() -> float:
	var f := Vector2(_goal_vel.x, _goal_vel.z)
	if f.length() < 1.5:
		var cam: Camera3D = get_viewport().get_camera_3d()
		f = Vector2.ZERO
		if cam != null:
			var fw: Vector3 = -cam.global_transform.basis.z
			f = Vector2(fw.x, fw.z)
	if f.length() < 0.01:
		return _front_ang
	return atan2(f.y, f.x)


## Who gets which job (priority order). The player in a car: one cop goes for the tyres.
func _squad_order(n: int) -> Array[StringName]:
	var base: Array[StringName] = []
	if _in_car:
		base = [&"front", &"tyre", &"fire", &"flank_r", &"flank_l", &"rear", &"fire", &"tyre"]
	else:
		base = [&"front", &"flank_l", &"flank_r", &"fire", &"rear", &"fire", &"flank_l", &"flank_r"]
	var out: Array[StringName] = []
	for i in n:
		out.append(base[i] if i < base.size() else &"ring")
	return out


## Angle of a role's spot relative to the way the player faces (+ = his right, - = his left).
func _role_angle(r: StringName, fire_sign: float) -> float:
	match r:
		&"front":
			return 0.0
		&"flank_r":
			return 1.7
		&"flank_l":
			return -1.7
		&"rear":
			return PI
		&"tyre":
			return -2.6
		_:
			return 0.55 * fire_sign   # fire: covering fire from the front diagonals


func _role_ring(r: StringName, swat: bool) -> float:
	if _w.stars < FIRE_FROM_STARS:
		return 5.0   # arrest mode: a tight circle
	match r:
		&"front":
			return FRONT_RING + (1.0 if swat else 0.0)
		&"flank_l", &"flank_r":
			return FLANK_RING
		&"rear":
			return REAR_RING
		&"tyre":
			return TYRE_RING
		_:
			return FIRE_RING


## The nearest living cop on foot (or else the nearest police car) that is not `excl`: whoever "speaks on the radio".
func _lead_unit(excl: Node) -> Node3D:
	var best: Node3D = null
	var bd: float = INF
	for c in _cops:
		if is_instance_valid(c) and c.alive and not c.exiting and c != excl:
			var d: float = c.global_position.distance_to(_goal)
			if d < bd:
				bd = d
				best = c
	if best != null:
		return best
	for pc in _cars:
		if is_instance_valid(pc) and pc.car != null and is_instance_valid(pc.car) and pc.car != excl:
			var d2: float = pc.car.global_position.distance_to(_goal)
			if d2 < bd:
				bd = d2
				best = pc.car
	return best


## Squad (cops on foot): every cop gets ONE role and its own spot around the player, chosen so that the nearest cop takes the nearest spot (they do not
## cross each other) and a cop keeps his job unless another is clearly closer. A new job is shouted over the radio and answered.
func _assign_squad(at: Vector3) -> void:
	var alive: Array[PoliceCop] = []
	for c in _cops:
		if is_instance_valid(c) and c.alive and not c.exiting:
			alive.append(c)
	var n: int = alive.size()
	if n == 0:
		return
	_front_ang = lerp_angle(_front_ang, _front_angle(), 0.6)
	var left: Array[PoliceCop] = alive.duplicate()
	var fire_sign: float = 1.0
	var now: int = Time.get_ticks_msec()
	var talks: int = 2   # radio exchanges per second at most
	var base_n: int = 8
	var ring_n: int = maxi(n - base_n, 0)
	var ring_k: int = 0
	for r in _squad_order(n):
		var ang: float = _front_ang + _role_angle(r, fire_sign)
		if r == &"ring":
			ang = _front_ang + 0.4 + TAU * float(ring_k) / float(maxi(ring_n, 1))   # all the extra cops spread evenly round him: nobody stacks on one spot
			ring_k += 1
		if r == &"fire":
			fire_sign = -fire_sign
		var best_i: int = 0
		var best_c: float = INF
		for i in left.size():
			var ring0: float = _role_ring(r, left[i].swat)
			var spot := Vector2(at.x, at.z) + Vector2(cos(ang), sin(ang)) * ring0
			var p: Vector3 = left[i].global_position
			var cost: float = Vector2(p.x, p.z).distance_to(spot)
			if left[i].squad_role == r:
				cost *= 0.6   # keeps his job
			if cost < best_c:
				best_c = cost
				best_i = i
		var c: PoliceCop = left[best_i]
		left.remove_at(best_i)
		var cid: int = c.get_instance_id()
		var ring: float = _role_ring(r, c.swat)
		var ai: Variant = _ais.get(cid)
		if ai != null and is_instance_valid(ai):
			ai.role = &"flank" if n >= 2 else &"chase"
			ai.slot = ang
			ai.ring = ring
			ai.squad = r
		if c.squad_role != r:
			c.squad_role = r
			if talks > 0 and _w.stars >= 2 and now >= int(_radio_cd.get(cid, 0)):
				var boss: Node3D = _lead_unit(c)
				if boss != null:
					talks -= 1
					_radio_cd[cid] = now + SQUAD_RADIO_COOLDOWN_MS
					PoliceRadio.order(boss, c, String(r))


## Calls over the radio that are not orders: spotted / lost him / the tyres are gone.
func _radio_tick(delta: float) -> void:
	_spot_cd = maxf(0.0, _spot_cd - delta)
	var known: bool = _intel.known()
	if known != _was_known:
		_was_known = known
		if not known or _spot_cd <= 0.0:
			if known:
				_spot_cd = SPOT_CALL_S
			PoliceRadio.say(_lead_unit(null), "spotted" if known else "lost")
	var flat: bool = _in_car and _tyres_flat() >= TYRES_ENOUGH
	if flat and not _tyres_called:
		PoliceRadio.say(_lead_unit(null), "tyres_down")
	_tyres_called = flat


## Window gunners: lean out on the side of the player, aim, and (4 stars+) shoot with the same tyres-first rule as the cops on foot. A gunner in a fast
## car aims worse (acc_mul), one driving alongside the player shoots well.
func _gunners_tick(pl: Node3D, delta: float) -> void:
	for pc in _cars:
		if not is_instance_valid(pc) or not pc.has_gunner() or pc.car == null or not is_instance_valid(pc.car):
			continue
		var g: PoliceCop = pc.gunner
		var xf: Transform3D = pc.car.global_transform
		var to: Vector3 = _goal - pc.car.global_position
		var side_d: float = to.dot(xf.basis.x)
		if absf(side_d) > 2.5:   # the window the player is on (a little hysteresis)
			g.mount_side = 1.0 if side_d > 0.0 else -1.0
		var t: float = float(pc.get_meta("g_t", 0.0)) - delta
		var sees: bool = bool(pc.get_meta("g_sees", false))
		if t <= 0.0:
			t = 0.3
			sees = _intel.known() and to.length() < GUNNER_RANGE and g.sees_point(_goal + Vector3.UP * 1.2)
			pc.set_meta("g_sees", sees)
			if sees:
				_seen()
		pc.set_meta("g_t", t)
		var out_dir: Vector3 = xf.basis.x * g.mount_side
		var arc_ok: bool = to.length() < 0.5 or out_dir.dot(to.normalized()) > GUNNER_ARC_DOT
		if not sees or not arc_ok:
			g.clear_look()
			continue
		g.look_at_point(_goal + Vector3.UP * 1.0, true)
		if _w.stars >= FIRE_FROM_STARS:
			var fwd: Vector3 = pc.car.forward()
			var rel: float = (_goal_vel - fwd * pc.car.speed).length()   # how fast the two cars move apart
			g.acc_mul = clampf(1.15 - rel / 38.0, 0.25, 1.0)
			_shoot(g, pl, to.length(), delta)


## Section 8: the Tiger's roof machine gun: bursts at the player when it has a clear line (a SWAT soldier is not needed to fire it).
func _tiger_gun(pl: Node3D, delta: float) -> void:
	var tc := _tiger()
	if tc == null or _w.stars < 6 or not _intel.known():
		return
	var t: float = float(tc.get_meta("gun_t", 0.0)) - delta
	var burst: float = float(tc.get_meta("gun_b", 0.0)) - delta
	if burst < -1.5:
		burst = 1.2
	tc.set_meta("gun_b", burst)
	if burst <= 0.0 or t > 0.0:
		tc.set_meta("gun_t", t)
		return
	var from: Vector3 = tc.car.global_transform * Vector3(0.0, 3.0, -0.3)
	var at: Vector3 = _goal + Vector3.UP * 1.0
	if from.distance_to(at) > TIGER_GUN_RANGE or not PoliceGun.clear(tc.car, from, at):
		tc.set_meta("gun_t", 0.2)
		return
	tc.set_meta("gun_t", 1.0 / 9.0)
	PoliceGun.mg(get_tree().current_scene, pl, from, at, TIGER_HIT, TIGER_DMG)


## Section 9: at most MAX_SIRENS sirens are audible: the nearest cars inside SIREN_HEARD m (the lights of the others keep flashing).
func _sirens() -> void:
	var g := Vector2(_goal.x, _goal.z)
	var list: Array = []
	for pc in _cars:
		if is_instance_valid(pc):
			list.append([pc.xz().distance_to(g), pc])
	list.sort_custom(func(a, b): return a[0] < b[0])
	for i in list.size():
		list[i][1].siren_on = i < MAX_SIRENS and float(list[i][0]) < SIREN_HEARD


## Units that broke (fell out of the world / bad numbers) or were left far behind are taken back; the refill brings new ones.
func _recycle() -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	for i in range(_cops.size() - 1, -1, -1):
		var c: PoliceCop = _cops[i]
		if not is_instance_valid(c) or not c.alive or c.exiting:
			continue
		var p: Vector3 = c.global_position
		var broken: bool = not PoliceGuard.finite(p) or p.y < _goal.y - 80.0
		if broken or (p.distance_to(_goal) > COP_LOST and (cam == null or not cam.is_position_in_frustum(p))):
			_drop_ai(c)
			_cops.remove_at(i)
			if broken:
				c.queue_free()
			else:
				_retire(c)
	for i in range(_cars.size() - 1, -1, -1):
		var pc: Variant = _cars[i]
		if not is_instance_valid(pc):
			_cars.remove_at(i)
		elif pc.car != null and is_instance_valid(pc.car) and pc.car.dead:
			_cars.remove_at(i)   # a burnt wreck: PoliceCar removes it after 30 s
		elif pc.car == null or not is_instance_valid(pc.car) or not PoliceGuard.finite(pc.car.pos) or pc.car.pos.y < _goal.y - 80.0:
			_take_gunner(pc)
			if pc.car != null and is_instance_valid(pc.car):
				pc.car.queue_free()
			pc.queue_free()
			_cars.remove_at(i)


## Section 9, once a second: far police cars lose their wheel animation / are hidden (PoliceVehicle.set_lod); a lagging game lowers the cap
## of cars (the surplus ones that are far and off screen leave).
func _perf_tick() -> void:
	var _tm: int = GameMonitor.t0()
	_perf_tick_timed()
	GameMonitor.t1("PoliceDirector._perf_tick", _tm)


func _perf_tick_timed() -> void:
	_cleanup()
	var eye_cam: Camera3D = get_viewport().get_camera_3d()
	if eye_cam != null:
		for c in _cops:
			if is_instance_valid(c) and c.alive and not c.exiting:
				var far_d: float = c.global_position.distance_to(eye_cam.global_position)
				c.set_far(far_d > COP_FAR_ANIM * _perf_scale() + 20.0)
				c.set_shadow(far_d < SHADOW_DIST * _perf_scale())
	_recycle()
	var g := Vector2(_goal.x, _goal.z)
	var cam: Camera3D = get_viewport().get_camera_3d()
	for pc in _cars:
		if not is_instance_valid(pc) or pc.car == null:
			continue
		var d: float = pc.xz().distance_to(g)
		pc.car.set_lod(2 if d > LOD_HIDE else (1 if d > LOD_FAR else 0))
		if pc.has_gunner():   # the gunner follows the car's level of detail
			pc.gunner.visible = pc.car.lod < 2
			pc.gunner.set_far(pc.car.lod > 0)
	if _perf_scale() < 0.5 and _cars.size() > 1:
		for pc in _cars:
			if is_instance_valid(pc) and pc.is_driving() and pc.xz().distance_to(g) > LOD_FAR and pc != _tiger() \
					and (cam == null or not cam.is_position_in_frustum(pc.car.global_position)):
				pc.leave()
				_cars.erase(pc)
				break


## Every CULL_S seconds: a cop outside the camera's view (the test points are the feet, the chest and the head, and 0.8 m to each side of the chest)
## gets his skeleton modifiers switched off until he is in view again. Cops in a car or leaving one are never touched (PoliceCop.set_offscreen).
func _cull_tick() -> void:
	var _tm: int = GameMonitor.t0()
	_cull_tick_timed()
	GameMonitor.t1("PoliceDirector._cull_tick", _tm)


func _cull_tick_timed() -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	_cull_woken = false
	var cp: Vector3 = cam.global_position
	var side: Vector3 = cam.global_basis.x * 0.8
	for c in _cops:
		if not is_instance_valid(c) or not c.alive or c.parked:
			continue
		if c.exiting or c.mount_car != null:
			c.set_offscreen(false)
			continue
		var feet: Vector3 = c.global_position
		var on: bool = feet.distance_to(cp) < CULL_NEAR
		if not on:
			var chest: Vector3 = feet + Vector3.UP * 0.9
			on = cam.is_position_in_frustum(chest) or cam.is_position_in_frustum(feet + Vector3.UP * 0.1) or cam.is_position_in_frustum(feet + Vector3.UP * 1.8) \
					or cam.is_position_in_frustum(chest + side) or cam.is_position_in_frustum(chest - side)
		c.set_offscreen(not on)


## A car left far behind (and off screen) is put back on a street near the player, so the chase never ends just because he was faster.
func _relocate_far(pl: Node3D) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	for pc in _cars:
		if not is_instance_valid(pc) or not pc.is_driving() or not pc.exit_path.is_empty():
			continue
		if Time.get_ticks_msec() - pc.born_ms < 60000:   # it is still driving out of the station towards the player
			continue
		var d: float = pc.xz().distance_to(Vector2(_goal.x, _goal.z))
		if d < CAR_FAR:
			continue
		if cam != null and cam.is_position_in_frustum(pc.car.global_position):
			continue
		var sp: Dictionary = _lane_spot(pl, 70.0, 120.0, true)
		if not sp.is_empty():
			pc.car.place(sp["pos"], sp["heading"], 10.0)


## Every cop thinks about every THINK seconds, but only a few per frame (no spike of raycasts / routes in one frame).
func _process(delta: float) -> void:
	var _tm: int = GameMonitor.t0()
	_process_timed(delta)
	GameMonitor.t1("PoliceDirector._process (تفكير الشرطة + إطلاق)", _tm)


func _process_timed(delta: float) -> void:
	var pl := _player()
	if pl == null or _w.stars <= 0 or _cops.is_empty():
		_debt = 0.0
		return
	_debt = minf(_debt + float(_cops.size()) * delta / THINK, 3.0)
	var fine_ok: bool = _w.stars >= 1 and _w.stars <= 3
	var pf := PoliceFine.of(self)
	var now: int = Time.get_ticks_msec()
	while _debt >= 1.0:
		_debt -= 1.0
		_next = (_next + 1) % _cops.size()
		var raw: Variant = _cops[_next]
		if not is_instance_valid(raw) or not raw.alive or raw.exiting:
			continue
		var c: PoliceCop = raw
		var ai: Variant = _ais.get(c.get_instance_id())
		var cid: int = c.get_instance_id()
		var d: float = c.global_position.distance_to(_goal)
		var dt: float = clampf(float(now - int(_stamp.get(cid, now - int(THINK * 1000.0)))) / 1000.0, 0.0, 1.0)
		_stamp[cid] = now
		var step: float = dt
		if float(_last_d.get(cid, 0.0)) > FAR_THINK:   # section 9: far cops think once per second (their last order keeps running)
			var ft: float = float(_far.get(cid, 0.0)) + dt
			if ft < 1.0:
				_far[cid] = ft
				_last_d[cid] = d
				continue
			_far[cid] = 0.0
			step = ft
		if ai != null and is_instance_valid(ai):
			var known: bool = _intel.known()
			ai.think(step, _intel.target(_goal, _next + 3), _goal_vel if known else Vector3.ZERO, _in_car and known)
		d = c.global_position.distance_to(_goal)
		_last_d[cid] = d
		var sees: bool = false
		if d < 70.0:
			var space := c.get_world_3d().direct_space_state
			var q := PoliceGun.ray(c.eye(), _goal + Vector3.UP * 1.2)
			sees = space.intersect_ray(q).is_empty()
		if sees:
			_seen()
		if d < 20.0 and sees:
			c.look_at_point(_goal, true)
		else:
			c.clear_look()
		var stopped: bool = not _in_car or Vector2(_goal_vel.x, _goal_vel.z).length() < 3.0
		if fine_ok and pf != null and d < DEMAND_DIST and sees and stopped:
			pf.demand(c)
		if sees and _w.stars >= FIRE_FROM_STARS and d < TYRE_RANGE:
			_shoot(c, pl, d, dt)


## Section 6: tyres first (player driving), then lethal force. `d` = distance to the player.
func _shoot(c: PoliceCop, pl: Node3D, d: float, dt: float) -> void:
	if c.rpg:   # section 8: RPG soldiers fire rockets (leading the target), never the tyre / pistol logic
		var id: int = c.get_instance_id()
		var left: float = float(_rpg_t.get(id, RPG_EVERY)) - dt
		_rpg_t[id] = left
		if left > 0.0 or d < RPG_MIN or d > RPG_MAX:
			return
		if not PoliceGun.clear(c, c.chest() + Vector3.UP * 0.2, _goal + Vector3.UP * 1.0):
			return   # a wall / building in between: no rocket through it
		_rpg_t[id] = RPG_EVERY + randf_range(0.0, 2.0)
		c.look_at_point(_goal, true)
		var lead: Vector3 = _goal + _goal_vel * clampf(d / 22.0, 0.0, 1.6) + Vector3.UP * 0.8
		var wc: Node = c.body.get_node_or_null("Weapons") if c.body != null else null
		if wc != null and not c._offscreen:
			wc.call("puppet_fire")
		PoliceGun.rocket(get_tree().current_scene, c.chest() + Vector3.UP * 0.2, lead)
		var w := WantedSystem.of(self)
		if w != null:
			w.note_police_hit()
		return
	if _in_car and _pcar_node != null and is_instance_valid(_pcar_node) and _tyres_flat() < TYRES_ENOUGH and _tyre_t < TYRE_PHASE_S:
		if c.squad_role == &"front" or c.squad_role == &"flank_l" or c.squad_role == &"flank_r" or c.squad_role == &"rear":
			return   # these are closing in: while the tyres are the target only the tyre shooters, the covering fire and the gunners shoot
		_tyre_t += dt / maxf(float(_alive_cops()), 1.0)   # the phase clock runs once per group, not once per cop
		var idx: int = _pick_tyre(c)
		if idx >= 0:
			var spd: float = Vector2(_goal_vel.x, _goal_vel.z).length()
			var chance: float = 0.5 * c.accuracy * c.acc_mul * clampf(1.0 - spd / 45.0, 0.3, 1.0) * clampf(1.3 - d / TYRE_RANGE, 0.4, 1.0)   # tyres are tougher: half the old chance
			if c.fire_tyre(_pcar_node, idx, _tyre_pos(idx), chance):
				c.look_at_point(_tyre_pos(idx), true)
		return
	# lethal force: no fine, he is shot (the player's death by police takes all his money: PoliceFine)
	c.look_at_point(_goal, true)
	c.fire_at(pl)


func _flat_arr() -> Array:
	var a: Variant = _pcar_node.get("_flat_on") if _pcar_node != null else null
	return a as Array if a is Array else []


func _tyres_flat() -> int:
	var n: int = 0
	for f in _flat_arr():
		if bool(f):
			n += 1
	return n


## World position of wheel i of the player's car (the wheel rig "steer" node), or the car position when unknown.
func _tyre_pos(i: int) -> Vector3:
	var whl: Variant = _pcar_node.get("_whl") if _pcar_node != null else null
	if whl is Array and i >= 0 and i < (whl as Array).size() and (whl as Array)[i] is Dictionary:
		var st: Variant = ((whl as Array)[i] as Dictionary).get("steer")
		if st is Node3D and is_instance_valid(st):
			return (st as Node3D).global_position
	return _goal


## The tyre (not yet flat) nearest to this cop; -1 when all are flat.
func _pick_tyre(c: PoliceCop) -> int:
	var fl: Array = _flat_arr()
	var best: int = -1
	var bd: float = INF
	for i in 4:
		if i < fl.size() and bool(fl[i]):
			continue
		var dd: float = c.global_position.distance_to(_tyre_pos(i))
		if dd < bd:
			bd = dd
			best = i
	return best
