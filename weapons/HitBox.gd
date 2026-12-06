extends StaticBody3D
## Hit zones of a remote player (puppet). Bullets are ray casts; the puppet's own capsule is disabled, so this body
## (physics layer 2) gives the ray something to hit: head / chest / abdomen / arms / legs, each its own shape.
## zone_for_shape(hit["shape"]) tells which zone a ray hit. Sizes are metres for a standing 1.8 m character.

var owner_player: Node
var bot_owner: Node = null   # set by world/maps/FpsBot.gd: bullets call bot_owner.take_hit() instead of sending a network hit

const LAYER := 2


func _ready() -> void:
	collision_layer = LAYER
	collision_mask = 0
	_add("head", _sphere(0.155), Vector3(0.0, 1.66, 0.0))
	_add("chest", _box(Vector3(0.46, 0.38, 0.30)), Vector3(0.0, 1.33, 0.0))
	_add("abdomen", _box(Vector3(0.38, 0.34, 0.27)), Vector3(0.0, 1.0, 0.0))
	_add("arm", _capsule(0.065, 0.66), Vector3(-0.30, 1.24, 0.0))
	_add("arm", _capsule(0.065, 0.66), Vector3(0.30, 1.24, 0.0))
	_add("leg", _capsule(0.10, 0.84), Vector3(-0.115, 0.42, 0.0))
	_add("leg", _capsule(0.10, 0.84), Vector3(0.115, 0.42, 0.0))


func _add(zone: String, shape: Shape3D, pos: Vector3) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = pos
	cs.set_meta("zone", zone)
	add_child(cs)


func _sphere(r: float) -> SphereShape3D:
	var s := SphereShape3D.new()
	s.radius = r
	return s


func _box(size: Vector3) -> BoxShape3D:
	var s := BoxShape3D.new()
	s.size = size
	return s


func _capsule(r: float, h: float) -> CapsuleShape3D:
	var s := CapsuleShape3D.new()
	s.radius = r
	s.height = h
	return s


## "head" | "chest" | "abdomen" | "arm" | "leg"
func zone_for_shape(shape_idx: int) -> String:
	var oid := shape_find_owner(shape_idx)
	if oid < 0:
		return "chest"
	var n := shape_owner_get_owner(oid) as Node
	if n == null:
		return "chest"
	return String(n.get_meta("zone", "chest"))


## peer id of the remote player this body belongs to (-1 when unknown).
func peer_id() -> int:
	if owner_player != null and owner_player.has_meta("peer_id"):
		return int(owner_player.get_meta("peer_id"))
	return -1
