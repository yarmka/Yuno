extends Node3D
## Placement preview of the build system (section 3). start(cat, mat) shows a see-through piece where you look
## (green = allowed, red = blocked), rotate_piece() turns it by 90 degrees, set_yaw_deg() turns it to ANY angle (angle bar of the build HUD), confirm() puts the real piece there.
## Allowed = near enough to the player, flat enough ground under it, nothing solid inside it.
## Snapping (magnet button, can be switched off): near a free socket of a built piece the preview jumps to it, otherwise it stays
## exactly where you aim (1 m grid, or 0.25 m with snapping off).

const Pieces = preload("res://ui/BuildPieces.gd")
const Wallet = preload("res://ui/Wallet.gd")

signal validity_changed(ok: bool)
signal placed(category: String, material: String, node: Node3D)
## Confirm pressed but the wallet cannot pay the price.
signal no_money(price: int)

const MIN_DIST := 1.5      # not inside the player
const MAX_DIST := 10.0     # reach
const MAX_SLOPE := 0.7     # max height difference of the ground under the piece (m)
const GRID := 1.0         # grid with snapping switched on
const FREE_GRID := 0.25   # grid with snapping switched off (free placement)
const SNAP_RANGE := 2.5   # only sockets this close to the aim point attract the piece
const EDGE := ["wall", "door_wall", "window", "fence"]
const CELL := ["floor", "roof"]

var category: String = ""
var material: String = ""
var yaw_deg: float = 0.0   # any angle 0..360 (the angle bar); the rotate button jumps to the next 90 degrees
var valid: bool = false
var active: bool = false
var snap_enabled: bool = true   # the magnet button of the build HUD
var snapped_now: bool = false

var _ghost: Node3D
var _ok_prev: bool = false
var _player: Node3D
var _free_shape := BoxShape3D.new()   # reused by every _is_free() call (it used to allocate a new shape per call, every frame)
var _snap_key: String = ""            # the snap search is only repeated when the aim cell or the number of pieces changed
var _snap_res: Dictionary = {}


func start(cat: String, mat: String) -> void:
	stop()
	category = cat
	material = mat
	active = true
	_ghost = Pieces.make(cat, mat, true)
	_ghost.visible = false
	add_child(_ghost)
	set_physics_process(true)


func stop() -> void:
	active = false
	valid = false
	_snap_key = ""
	_snap_res = {}
	if _ghost != null and is_instance_valid(_ghost):
		_ghost.queue_free()
	_ghost = null


func rotate_piece() -> void:
	yaw_deg = fposmod(snappedf(yaw_deg, 90.0) + 90.0, 360.0)


func set_yaw_deg(v: float) -> void:
	yaw_deg = clampf(v, 0.0, 360.0)
	if yaw_deg >= 360.0:
		yaw_deg = 0.0


## True when the angle is not a multiple of 90: a free angle never snaps (a socket of a neighbour has its own fixed direction).
func is_custom_angle() -> bool:
	var r := fposmod(yaw_deg, 90.0)
	return r > 0.5 and r < 89.5


func _ready() -> void:
	set_physics_process(false)


func _physics_process(_delta: float) -> void:
	if not active or _ghost == null:
		return
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node3D
	var cam := get_viewport().get_camera_3d()
	if _player == null or cam == null:
		_ghost.visible = false
		return
	var space := get_world_3d().direct_space_state
	var excl: Array[RID] = []
	if _player is CollisionObject3D:
		excl.append((_player as CollisionObject3D).get_rid())
	# 1. where the player looks (ray from the camera), else a point 6 m ahead
	var from := cam.global_position
	var dir := -cam.global_basis.z
	var rq := PhysicsRayQueryParameters3D.create(from, from + dir * 14.0, 1)
	rq.exclude = excl
	var hit := space.intersect_ray(rq)
	var target: Vector3 = hit["position"] if not hit.is_empty() else from + dir * 6.0
	var g := GRID if snap_enabled else FREE_GRID
	target.x = snappedf(target.x, g)
	target.z = snappedf(target.z, g)
	var b := Pieces.bounds(category, material)
	var ok := true
	var xf := Transform3D()
	# 2. snap to a neighbouring piece (only when switched on AND one is close; otherwise the piece stays exactly where you aim)
	var sn := {}
	if snap_enabled and not is_custom_angle():
		var key := "%s|%s|%s|%d" % [category, material, target, get_tree().get_node_count_in_group("built_piece")]
		if key != _snap_key:
			_snap_key = key
			_snap_res = _find_snap(target, b, space, excl)
		sn = _snap_res
	snapped_now = not sn.is_empty()
	if snapped_now:
		xf = sn["xf"]
	else:
		# 3. free placement: the ground under that point must be flat enough
		var rb := Basis(Vector3.UP, deg_to_rad(yaw_deg))
		var half := Vector2(b.size.x, b.size.z) * 0.5
		var ys: Array[float] = []
		var all_hit := true
		for off in [Vector2.ZERO, Vector2(half.x, half.y), Vector2(-half.x, half.y), Vector2(half.x, -half.y), Vector2(-half.x, -half.y)]:
			var o := rb * Vector3((off as Vector2).x, 0.0, (off as Vector2).y)
			var gq := PhysicsRayQueryParameters3D.create(Vector3(target.x + o.x, target.y + 6.0, target.z + o.z), Vector3(target.x + o.x, target.y - 40.0, target.z + o.z), 1)
			gq.exclude = excl
			var gh := space.intersect_ray(gq)
			if gh.is_empty():
				all_hit = false
				break
			ys.append(float(gh["position"].y))
		ok = all_hit
		var y := target.y
		if all_hit:
			var lo: float = ys.min()
			var hi: float = ys.max()
			y = hi - 0.05
			ok = (hi - lo) <= MAX_SLOPE
		xf = Transform3D(rb, Vector3(target.x, y, target.z))
	_ghost.global_transform = xf
	_ghost.visible = true
	# 4. reach
	var pp := _player.global_position
	var d := Vector2(xf.origin.x - pp.x, xf.origin.z - pp.z).length()
	if d < MIN_DIST or d > MAX_DIST:
		ok = false
	# 5. nothing solid inside
	if ok:
		ok = _is_free(xf, b, space, excl)
	valid = ok
	if ok != _ok_prev:
		_ok_prev = ok
		Pieces.set_ghost_ok(_ghost, ok)
		validity_changed.emit(ok)


## The box is a bit smaller and lifted, so the ground and pieces that only touch do not count.
func _is_free(xf: Transform3D, b: AABB, space: PhysicsDirectSpaceState3D, excl: Array[RID]) -> bool:
	_free_shape.size = Vector3(maxf(b.size.x - 0.12, 0.05), maxf(b.size.y - 0.3, 0.05), maxf(b.size.z - 0.12, 0.05))
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = _free_shape
	sq.transform = xf * Transform3D(Basis.IDENTITY, b.get_center() + Vector3(0, 0.1, 0))
	sq.collision_mask = 1
	sq.exclude = excl
	return space.intersect_shape(sq, 1).is_empty()


## Free sockets of the pieces already built, next to the aim point. Returns {"xf": Transform3D} or {} (nothing close).
##  wall-like (wall / door wall / window / fence): on the edge of a floor, end to end, or in a corner of another wall-like piece
##  floor / roof: next to another floor / roof; a roof also next to a wall (hangs over the room beside it)
func _find_snap(target: Vector3, b: AABB, space: PhysicsDirectSpaceState3D, excl: Array[RID]) -> Dictionary:
	var is_edge := EDGE.has(category)
	var is_cell := CELL.has(category)
	if not is_edge and not is_cell:
		return {}   # barriers, stairs, ramps, towers are always placed freely
	var cands: Array = []   # [Vector3 position, Basis]
	for n in get_tree().get_nodes_in_group("built_piece"):
		var np := n as Node3D
		if np == null or not np.has_meta("cat") or np.is_queued_for_deletion():
			continue
		var P := np.global_position
		if Vector2(P.x - target.x, P.z - target.z).length() > SNAP_RANGE + 6.0:
			continue
		var ncat := String(np.get_meta("cat"))
		var bx := np.global_basis.x.normalized()
		var bz := np.global_basis.z.normalized()
		var same := Basis(bx, Vector3.UP, bz)
		var perp := Basis(bz, Vector3.UP, -bx)   # turned 90 degrees
		if is_edge:
			if ncat == "floor":
				for s in [-1.0, 1.0]:
					cands.append([P + bz * 2.0 * s + Vector3(0, 0.2, 0), same])
					cands.append([P + bx * 2.0 * s + Vector3(0, 0.2, 0), perp])
			elif EDGE.has(ncat):
				for s in [-1.0, 1.0]:
					cands.append([P + bx * Pieces.W * s, same])
					for sz in [-1.0, 1.0]:
						cands.append([P + bx * (2.0 + Pieces.T * 0.5) * s + bz * (2.0 - Pieces.T * 0.5) * sz, perp])
		else:
			if ncat == category:
				for s in [-1.0, 1.0]:
					cands.append([P + bx * Pieces.W * s, same])
					cands.append([P + bz * Pieces.W * s, same])
			elif category == "roof" and (ncat == "wall" or ncat == "door_wall" or ncat == "window"):
				for s in [-1.0, 1.0]:
					cands.append([P + bz * 2.0 * s, same])
	var best: Dictionary = {}
	var best_d := SNAP_RANGE
	for cnd in cands:
		var pos: Vector3 = cnd[0]
		var d := Vector2(pos.x - target.x, pos.z - target.z).length()
		if d >= best_d:
			continue
		var cxf := Transform3D(cnd[1], pos)
		if not _is_free(cxf, b, space, excl):
			continue   # that socket is taken: look at the others
		best_d = d
		best = {"xf": cxf}
	return best


## Put the real piece where the preview is. Returns it, or null when the spot is not allowed.
func confirm() -> Node3D:
	if not active or not valid or _ghost == null:
		return null
	var price := Pieces.price(category, material)
	if not Wallet.spend(price):
		no_money.emit(price)
		return null
	var piece := Pieces.make(category, material, false)
	var parent := get_tree().current_scene
	var holder := parent.get_node_or_null("BuiltPieces")
	if holder == null:
		holder = Node3D.new()
		holder.name = "BuiltPieces"
		parent.add_child(holder)
	holder.add_child(piece)
	piece.global_transform = _ghost.global_transform
	piece.add_to_group("built_piece")
	piece.set_meta("cat", category)
	piece.set_meta("mat", material)
	piece.set_meta("price", price)   # what it cost (the demolish refund of section 6 uses it)
	var lan := get_tree().get_first_node_in_group("lan_net")   # multiplayer: everybody sees the new piece
	if lan != null and lan.has_method("send_build_place"):
		lan.call("send_build_place", piece)
	placed.emit(category, material, piece)
	valid = false   # re-checked next frame (the new piece now blocks this spot)
	return piece
