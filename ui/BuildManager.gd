extends Node3D
## Demolish / upgrade tool of the build system (section 6). start("demolish" | "upgrade"): the built piece you aim at
## (ray from the camera centre) is tinted red / gold, apply() demolishes it (part of the price comes back) or upgrades its
## material (wood -> iron -> steel, you pay the price difference).

const Pieces = preload("res://ui/BuildPieces.gd")
const Wallet = preload("res://ui/Wallet.gd")

signal target_changed
signal applied(kind: String, category: String, material: String)   # sections 7 / 8 listen to this
signal no_money(price: int)

const REACH := 10.0

var tool: String = ""
var active: bool = false
var target: Node3D
var _overlay: StandardMaterial3D
var _player: Node3D
var _time: float = 0.0


func _ready() -> void:
	set_physics_process(false)


func start(kind: String) -> void:
	stop()
	tool = kind
	active = true
	_overlay = StandardMaterial3D.new()
	_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_overlay.albedo_color = _tint(0.3)
	set_physics_process(true)


func stop() -> void:
	_clear_overlay()
	active = false
	target = null
	set_physics_process(false)


func _tint(a: float) -> Color:
	return Color(1.0, 0.18, 0.12, a) if tool == "demolish" else Color(1.0, 0.82, 0.2, a)


func _physics_process(delta: float) -> void:
	if not active:
		return
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node3D
	var cam := get_viewport().get_camera_3d()
	var found: Node3D = null
	if cam != null:
		var excl: Array[RID] = []
		if _player is CollisionObject3D:
			excl.append((_player as CollisionObject3D).get_rid())
		var from := cam.global_position
		var rq := PhysicsRayQueryParameters3D.create(from, from - cam.global_basis.z * (REACH + 4.0), 1)
		rq.exclude = excl
		var hit := get_world_3d().direct_space_state.intersect_ray(rq)
		if not hit.is_empty():
			var n := hit["collider"] as Node3D
			if n != null and n.is_in_group("built_piece") and n.has_meta("cat"):
				if _player == null or n.global_position.distance_to(_player.global_position) <= REACH + 6.0:
					found = n
	if found != target:
		_clear_overlay()
		target = found
		_set_overlay()
		target_changed.emit()
	if target != null:
		_time += delta
		_overlay.albedo_color = _tint(0.25 + 0.15 * sin(_time * 6.0))


func _set_overlay() -> void:
	if target == null:
		return
	for ch in target.get_children():
		if ch is MeshInstance3D:
			(ch as MeshInstance3D).material_overlay = _overlay


func _clear_overlay() -> void:
	if target != null and is_instance_valid(target):
		for ch in target.get_children():
			if ch is MeshInstance3D:
				(ch as MeshInstance3D).material_overlay = null


func _price_of(n: Node3D) -> int:
	return int(n.get_meta("price", Pieces.price(String(n.get_meta("cat")), String(n.get_meta("mat")))))


## "" = this piece cannot be upgraded (already steel, or not wood / iron).
func next_mat() -> String:
	if target == null or not is_instance_valid(target):
		return ""
	return Pieces.next_material(String(target.get_meta("mat")))


func refund() -> int:
	if target == null or not is_instance_valid(target):
		return 0
	return int(round(float(_price_of(target)) * Pieces.REFUND_RATIO))


func upgrade_cost() -> int:
	var nxt := next_mat()
	if nxt == "":
		return 0
	return maxi(0, Pieces.price(String(target.get_meta("cat")), nxt) - _price_of(target))


func can_apply() -> bool:
	if target == null or not is_instance_valid(target):
		return false
	return tool == "demolish" or next_mat() != ""


func apply() -> void:
	if not can_apply():
		return
	var cat := String(target.get_meta("cat"))
	var mat := String(target.get_meta("mat"))
	if tool == "demolish":
		var back := refund()
		if back > 0:
			Wallet.add(back, "refund")
		var dead := target
		var lan_d := get_tree().get_first_node_in_group("lan_net")   # multiplayer: it disappears for everybody
		if lan_d != null and lan_d.has_method("send_build_remove"):
			lan_d.call("send_build_remove", dead)
		_clear_overlay()
		target = null
		dead.remove_from_group("built_piece")
		dead.queue_free()
		applied.emit("demolish", cat, mat)
		target_changed.emit()
		return
	var nxt := next_mat()
	var cost := upgrade_cost()
	if cost > 0 and not Wallet.spend(cost):
		no_money.emit(cost)
		return
	Pieces.set_material(target, nxt)
	target.set_meta("price", Pieces.price(cat, nxt))
	var lan_u := get_tree().get_first_node_in_group("lan_net")   # multiplayer: everybody sees the new material
	if lan_u != null and lan_u.has_method("send_build_mat"):
		lan_u.call("send_build_mat", target)
	_set_overlay()   # the new mesh materials keep the tint
	applied.emit("upgrade", cat, nxt)
	target_changed.emit()
