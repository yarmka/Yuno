extends Node3D
## FPS TDM map (82 x 62 m, ground at y = 0, three big buildings in the middle row, crates / cover everywhere).
## Model: assets/map/fps_tdm_map.glb (one mesh, one 2048 texture, lossless WebP). Scale 1:1 (1 unit = 1 m, floor-to-floor ~3.5 m).
## The main menu finds this scene by itself (world/maps/*.tscn) and names it from the file name.
##
## What this script does: builds ONE concave collision shape from the model mesh (the glb has no collision of its own).
## Everything else (spawn points, invisible walls, safety floor, menu preview shot) lives in Fps_Tdm_Map.tscn.

const FpsMode = preload("res://world/maps/FpsMode.gd")

const SURFACE: String = "concrete"   # footsteps / bullet impacts (world/SurfaceLookup.gd)


func _ready() -> void:
	# the menu preview card builds this scene inside a SubViewport: it must not switch the game rules on
	if not (get_viewport() is SubViewport):
		FpsMode.active = true
	var model: Node = get_node_or_null("Model")
	if model == null:
		push_warning("FpsTdmMap: node 'Model' is missing, the map has no collision.")
		return
	var body := StaticBody3D.new()
	body.name = "Collision"
	body.set_meta("surface", SURFACE)
	add_child(body)
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var shape: Shape3D = mi.mesh.create_trimesh_shape()
		if shape == null:
			continue
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		# the collision body sits at the map root, so it takes the mesh's transform relative to it
		cs.transform = global_transform.affine_inverse() * mi.global_transform


func _exit_tree() -> void:
	if not (get_viewport() is SubViewport):
		FpsMode.active = false
