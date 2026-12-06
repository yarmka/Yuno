@tool
extends StaticBody3D
## Static textured box. Size and color are set per instance in the map.

const TexLib = preload("res://world/Tex.gd")

@export var block_size: Vector3 = Vector3(2, 1, 2):
	set(value):
		block_size = value
		_rebuild()
@export var block_color: Color = Color(0.5, 0.5, 0.5):
	set(value):
		block_color = value
		_rebuild()
@export var hit_points: float = 150.0



func _ready() -> void:
	set_meta("surface", "concrete")   # footsteps on top of a block
	_rebuild()


func _rebuild() -> void:
	var mesh_instance := get_node_or_null("Mesh") as MeshInstance3D
	var collision_shape := get_node_or_null("Shape") as CollisionShape3D
	if mesh_instance == null or collision_shape == null:
		return
	var box := BoxMesh.new()
	box.size = block_size
	box.material = TexLib.material("stone", block_color, 0.85, 0.3)
	mesh_instance.mesh = box

	var shape := BoxShape3D.new()
	shape.size = block_size
	collision_shape.shape = shape
	_update_occluder()


## A box occluder: everything hidden behind this block is not drawn (needs occlusion culling in the project settings).
func _update_occluder() -> void:
	if Engine.is_editor_hint():
		return
	var occluder_node := get_node_or_null("Occluder") as OccluderInstance3D
	if block_size.length() < 2.0:
		if occluder_node != null:
			occluder_node.queue_free()
		return
	if occluder_node == null:
		occluder_node = OccluderInstance3D.new()
		occluder_node.name = "Occluder"
		add_child(occluder_node)
	var box := BoxOccluder3D.new()
	box.size = block_size * 0.97 # a hair smaller than the visible box: no flicker on the edges
	occluder_node.occluder = box


func take_damage(amount: float) -> void:
	hit_points -= maxf(amount, 0.0)
	if hit_points <= 0.0:
		queue_free()
