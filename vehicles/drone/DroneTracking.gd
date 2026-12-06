extends "res://vehicles/drone/DroneFlight.gd"


## The designator laser: what is under the crosshair (centre of the picture). Updated ~12 times a second while piloted.
func _aim_probe(delta: float, space: PhysicsDirectSpaceState3D) -> void:
	if strike_active or _lost or cam == null:
		return
	_aim_t -= delta
	if _aim_t > 0.0:
		return
	_aim_t = AIM_PERIOD
	var o := cam.global_position
	var d := -cam.global_transform.basis.z
	var q := PhysicsRayQueryParameters3D.create(o, o + d * AIM_RANGE, HIT_MASK)
	q.exclude = _exclude
	q.collide_with_areas = true
	var h := space.intersect_ray(q)
	aim_hit = not h.is_empty()
	if aim_hit:
		aim_point = h["position"]
		aim_normal = h["normal"]
		aim_dist = o.distance_to(aim_point)
		_aim_collider = h["collider"]
		aim_class = _classify(_aim_collider)
	else:
		aim_dist = 0.0
		_aim_collider = null
		aim_class = ""


## Lock the point under the crosshair and start the attack run. false = nothing to lock (sky) / not possible now.
func designate_target() -> bool:
	if state != State.PILOT or _lost or _dead or strike_active:
		return false
	if track_active and _track_valid():
		# the tracked heat source: the attack run follows it wherever it goes
		_flip_t = -1.0
		strike_pos = track_pos
		var away := global_position - track_pos
		strike_normal = away.normalized() if away.length() > 0.1 else Vector3.UP
		strike_target_name = track_name
		_strike_collider = _track_node
		_strike_local = _track_off
		strike_dist = global_position.distance_to(track_pos)
		strike_eta = 0.0
		strike_t = 0.0
		_strike_sent = false
		strike_active = true
		_track_clear()
		set_controls(0.0, 0.0, 0.0, 0.0)
		return true
	if not aim_hit:
		return false
	_flip_t = -1.0
	strike_pos = aim_point
	strike_normal = aim_normal if aim_normal.length() > 0.1 else Vector3.UP
	strike_target_name = aim_class
	_strike_collider = null
	var root := _track_root(_aim_collider)
	if root != null:
		_strike_collider = root   # follow the whole person / car / aircraft (its hit-zone alone may not move with it)
		_strike_local = root.to_local(aim_point)
	strike_dist = aim_dist
	strike_eta = 0.0
	strike_t = 0.0
	_strike_sent = false
	strike_active = true
	set_controls(0.0, 0.0, 0.0, 0.0)
	return true


## ---------------------------------------------------------------- thermal auto-track
## Called every physics frame while piloting. Follows the locked target every frame; scans (acquire / keep) ~12 times a second.
func _track_step(delta: float, space: PhysicsDirectSpaceState3D) -> void:
	if strike_active or _lost or cam == null or state != State.PILOT:
		if track_active:
			_track_clear()
		return
	if track_active:
		if not _track_valid():
			_track_clear()   # freed / hidden / dead / teleported: it vanished
		else:
			var p := _track_node.to_global(_track_off)
			if p.distance_to(_track_last) > TRACK_JUMP_M + 120.0 * delta:
				_track_clear()   # a sudden jump = it disappeared and appeared somewhere else
			else:
				_track_last = p
				track_pos = p
				track_age += delta
	_track_scan -= delta
	if _track_scan > 0.0:
		return
	_track_scan = TRACK_SCAN_PERIOD
	if track_active:
		_track_keep(space)
	else:
		_track_acquire(space)


func _track_clear() -> void:
	track_active = false
	track_name = ""
	track_class = ""
	track_age = 0.0
	_track_node = null
	_track_out_t = 0.0
	_track_hid_t = 0.0


func _track_valid() -> bool:
	var n := _track_node
	if n == null or not is_instance_valid(n) or not n.is_inside_tree() or not n.is_visible_in_tree():
		return false
	if n.is_in_group("npc_corpse") or (n.has_method("is_dead") and bool(n.call("is_dead"))):
		return false   # killed: no heat signature to follow any more
	return true


## Centre of the thing in its own space (people stand with their feet on the origin, cars / aircraft near the ground).
func _track_centre_off(n: Node) -> Vector3:
	if n.is_in_group("helicopters") or n.is_in_group("heli_puppets"):
		return Vector3(0.0, 1.4, 0.0)
	if n.is_in_group("cars") or n.is_in_group("traffic_cars"):
		return Vector3(0.0, 0.75, 0.0)
	return Vector3(0.0, 1.0, 0.0)


func _track_info(n: Node) -> Array:
	if n.is_in_group("remote_player"):
		var pn := String(n.get_meta("pname", ""))
		return [pn if pn != "" else "PLAYER", "PLAYER"]
	if n.is_in_group("npc"):
		var id := int(n.get("npc_id")) if n.get("npc_id") != null else 0
		return ["NPC - " + String(NPC_NAMES.get(id, "%02d" % id)), "NPC"]
	if n.is_in_group("traffic_cars"):
		var cid := String(n.get("car_id")) if n.get("car_id") != null else ""
		var lab := String((TrafficCarCatalog.CARS.get(cid, {}) as Dictionary).get("label", cid if cid != "" else "CAR"))
		return [lab.to_upper(), "VEHICLE"]
	if n.is_in_group("helicopters") or n.is_in_group("heli_puppets"):
		return ["HELICOPTER", "AIRCRAFT"]
	if n.is_in_group("cars"):
		return ["BMW M4 COMPETITION", "VEHICLE"]
	return [String(n.name).to_upper(), "TARGET"]


func _track_los(space: PhysicsDirectSpaceState3D, n: Node3D, p: Vector3) -> bool:
	var o := cam.global_position
	var q := PhysicsRayQueryParameters3D.create(o, p, HIT_MASK)
	q.exclude = _exclude
	q.collide_with_areas = true
	var h := space.intersect_ray(q)
	if h.is_empty():
		return true
	var c := h["collider"] as Node
	if c == null or c == n or n.is_ancestor_of(c) or _track_root(c) == n:
		return true
	return o.distance_to(h["position"]) > o.distance_to(p) - 1.2


## No target yet: the heat source nearest to the picture centre (inside the capture circle, in sight) takes the designator.
func _track_acquire(space: PhysicsDirectSpaceState3D) -> void:
	var vp := cam.get_viewport().get_visible_rect().size
	var centre := vp * 0.5
	var max_r := vp.y * TRACK_ACQ_FRAC
	var cp := cam.global_position
	var best: Node3D = null
	var best_d := max_r
	var seen: Dictionary = {}
	for g in TRACK_GROUPS:
		for o in get_tree().get_nodes_in_group(g):
			var n := o as Node3D
			if n == null or seen.has(n) or n == self:
				continue
			seen[n] = true
			if not n.is_inside_tree() or not n.is_visible_in_tree() or n.is_in_group("npc_corpse"):
				continue
			if n.has_method("is_dead") and bool(n.call("is_dead")):
				continue
			var wp := n.to_global(_track_centre_off(n))
			if cp.distance_to(wp) > TRACK_RANGE or cam.is_position_behind(wp):
				continue
			var d := cam.unproject_position(wp).distance_to(centre)
			if d >= best_d:
				continue
			if not _track_los(space, n, wp):
				continue
			best = n
			best_d = d
	if best == null:
		return
	var info := _track_info(best)
	_track_node = best
	_track_off = _track_centre_off(best)
	track_name = String(info[0])
	track_class = String(info[1])
	track_pos = best.to_global(_track_off)
	_track_last = track_pos
	track_age = 0.0
	_track_out_t = 0.0
	_track_hid_t = 0.0
	track_active = true


## A target is locked: it only has to stay in the picture and (mostly) in sight; movement and path changes are simply followed.
func _track_keep(space: PhysicsDirectSpaceState3D) -> void:
	var vp := cam.get_viewport().get_visible_rect().size
	var m := vp * TRACK_KEEP_MARGIN
	var inside := not cam.is_position_behind(track_pos)
	if inside:
		var sp := cam.unproject_position(track_pos)
		inside = Rect2(m, vp - m * 2.0).has_point(sp)
	if not inside or cam.global_position.distance_to(track_pos) > TRACK_RANGE * 1.15:
		_track_out_t += TRACK_SCAN_PERIOD
		if _track_out_t > TRACK_OUT_GRACE:
			_track_clear()
		return
	_track_out_t = 0.0
	if _track_los(space, _track_node, track_pos):
		_track_hid_t = 0.0
	else:
		_track_hid_t += TRACK_SCAN_PERIOD
		if _track_hid_t > TRACK_HIDDEN_GRACE:
			_track_clear()


## The moving thing a collider belongs to (person, car, helicopter), or the collider itself; null if it is not a Node3D.
func _track_root(o: Object) -> Node3D:
	var n := o as Node
	while n != null:
		if n is Node3D and (n.is_in_group("player") or n.is_in_group("remote_player") or n.is_in_group("npc") or n.is_in_group("npc_corpse") \
				or n.is_in_group("cars") or n.is_in_group("traffic_cars") or n.is_in_group("helicopters") or n.is_in_group("heli_puppets")):
			return n as Node3D
		n = n.get_parent()
	if o is Node3D and (o as Node).is_inside_tree():
		return o as Node3D
	return null


func _classify(o: Object) -> String:
	var n := o as Node
	while n != null:
		if n.is_in_group("player") or n.is_in_group("remote_player") or n.is_in_group("npc") or n.is_in_group("npc_corpse"):
			return "PERSON"
		if n.is_in_group("helicopters") or n.is_in_group("heli_puppets"):
			return "AIRCRAFT"
		if n.is_in_group("cars") or n.is_in_group("traffic_cars"):
			return "VEHICLE"
		n = n.get_parent()
	return "STRUCTURE"
