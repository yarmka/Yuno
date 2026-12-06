extends Node3D
## Landmark buildings of the Mountain Forest map: war-damaged hall, ruined church, old stone bridge.
## MountainForest.gd picks the spots (building_sites()); this node loads the .glb files (assets/map/forest_buildings/) and adds them.
## Every .glb holds the visible meshes + one low-poly mesh called "COL": it becomes the (concave) collision and is not drawn.
## Missing files are skipped with a warning. Created by MountainForest._build_buildings().

const DIR: String = "res://assets/map/forest_buildings/"
const DRAW_RANGE: float = 450.0

## Set by MountainForest.gd before add_child().
var map: Node3D
var preview: bool = false


func _ready() -> void:
	if map == null:
		return
	for st in map.call("building_sites"):
		_spawn(st)


func _spawn(st: Dictionary) -> void:
	var path: String = DIR + String(st["file"])
	var ps := load(path) as PackedScene
	if ps == null:
		push_warning("ForestBuildings: missing " + path)
		return
	var sc: float = float(st["scale"])
	var root := Node3D.new()
	root.name = String(st["id"])
	root.position = st["pos"]
	root.rotation.y = float(st["yaw"])
	add_child(root)
	var inst: Node3D = ps.instantiate() as Node3D
	if inst == null:
		return
	inst.scale = Vector3(sc, sc, sc)
	root.add_child(inst)
	# collision mesh -> concave shape (scaled by hand: bodies must not be scaled)
	var col: MeshInstance3D = inst.find_child("COL", true, false) as MeshInstance3D
	if col != null:
		if not preview and col.mesh != null:
			var shape: ConcavePolygonShape3D = col.mesh.create_trimesh_shape()
			if shape != null:
				var faces: PackedVector3Array = shape.get_faces()
				var xf: Transform3D = Transform3D(Basis.from_scale(Vector3(sc, sc, sc)), Vector3.ZERO) * col.transform
				for i in range(faces.size()):
					faces[i] = xf * faces[i]
				var sh2 := ConcavePolygonShape3D.new()
				sh2.backface_collision = true
				sh2.set_faces(faces)
				var body := StaticBody3D.new()
				body.name = "Collision"
				body.set_meta("surface", String(st["surface"]))
				var cs := CollisionShape3D.new()
				cs.shape = sh2
				body.add_child(cs)
				root.add_child(body)
		col.get_parent().remove_child(col)
		col.free()
	for mi in inst.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi as MeshInstance3D
		m.visibility_range_end = DRAW_RANGE
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
