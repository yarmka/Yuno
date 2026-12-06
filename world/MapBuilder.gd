extends Node3D
## The city map, surrounded by sea on all four sides.
##
##  * The city (assets/map/city_building_set_1.glb) and the Hungry Jack's restaurant are plain scene nodes in world/Map.tscn,
##    with their collision baked into assets/map/*.tres (nothing is read back from the GPU while loading).
##  * The city stands on a flat slab 1.5 m ABOVE the sea. From every edge of the slab a sand beach slopes down into
##    shallow water, then the sea floor drops away. Everything below is built here, from the footprint of the slab:
##      - the beach / sea-floor mesh (a ring of vertices around the slab, so there is no seam at the slab's edge)
##      - the collision of the beach
##      - an invisible wall in the water (about 1.3 m deep) so nobody wades out into deep water, marked with buoys
##      - the sea surface (world/sea_water.gdshader), which reaches the horizon on every side.
##
## If the city node is moved in Map.tscn the beach, the sea and the wall follow it (they are computed from its position).
## SEA_Y / BEACH_W / FLOOR_Y and the profile in height_at() are repeated in world/sea_water.gdshader: change both together.

const TexLib = preload("res://world/Tex.gd")
const WATER_SHADER: Shader = preload("res://world/sea_water.gdshader")
const SeaController = preload("res://world/SeaController.gd")

## Footprint of the city's ground slab in the CityRoot node's own space (metres): x min, z min / x max, z max.
const CITY_MIN := Vector2(-308.8, -179.6)
const CITY_MAX := Vector2(137.6, 7.6)

const SEA_Y: float = -1.5       # water level; the top of the city slab is at y = 0
const BEACH_W: float = 28.0     # horizontal width of the beach (slab edge -> waterline)
const WADE_D: float = 48.0      # distance from the slab edge where the invisible wall stands (water ~1.3 m deep)
const FLOOR_Y: float = -16.0    # deepest part of the sea floor
const WALL_TOP: float = 3.0
const COLLIDE_D: float = 52.0   # the beach has collision up to this distance (a little past the wall)
const BUOY_SPACING: float = 14.0
const WATER_SIZE: float = 4400.0
const SIDE_STEP: float = 4.0    # vertex spacing along the edges of the slab (m)
const CORNER_STEPS: int = 8     # the corners of the rings are rounded: this many segments per corner

## Distances (m) from the slab edge of the rings of the beach mesh (denser near the beach where the shape changes fast).
const RING_D = [0.0, 2.0, 4.0, 6.0, 8.0, 10.0, 12.0, 14.0, 16.0, 18.0, 20.0, 22.0, 24.0, 26.0, 28.0,
		32.0, 36.0, 40.0, 44.0, 48.0, 52.0, 60.0, 70.0, 80.0, 100.0, 120.0, 150.0, 200.0]

## The city dresses itself over many frames (world/CityDressing.gd): MenuGame waits for map_ready before it places the player.
signal map_ready
var map_is_ready: bool = false

var _water_mat: ShaderMaterial
var _env_node: WorldEnvironment
var _env_timer: float = 0.0
var _env_tries: int = 0

# scratch buffers of the terrain build
var _verts := PackedVector3Array()
var _idx := PackedInt32Array()
var _col_faces := PackedVector3Array()


## Ground height (relative to the slab top) at distance d (m) from the slab edge. Same function as in sea_water.gdshader.
static func height_at(d: float) -> float:
	if d <= 0.0:
		return 0.0
	if d < BEACH_W:
		var t := d / BEACH_W
		return SEA_Y * (0.55 * t + 0.45 * t * t)
	var k := d - BEACH_W
	var h := SEA_Y - 0.0667 * k
	if k > 60.0:
		h = SEA_Y - 4.0 - (k - 60.0) * 0.12
	return maxf(h, FLOOR_Y)


static func slope_at(d: float) -> float:
	var d0 := maxf(d - 0.5, 0.0)
	var d1 := d + 0.5
	return (height_at(d1) - height_at(d0)) / (d1 - d0)


## Sand colour by height above / below the water line: dry and pale up on the beach, darker where it is wet, murky under water.
static func sand_color(h: float) -> Color:
	var dry := Color(0.93, 0.85, 0.66)
	var wet := Color(0.60, 0.51, 0.38)
	var under := Color(0.52, 0.49, 0.42)
	var rel := h - SEA_Y
	if rel > 0.0:
		var w := 1.0 - smoothstep(0.0, 0.7, rel)
		return dry.lerp(wet, w * 0.85)
	return wet.lerp(under, smoothstep(0.0, 1.5, -rel))


func _ready() -> void:
	_build_world()
	var dress := get_node_or_null("CityRoot/CityDressing")
	if dress != null and dress.has_signal("dressing_ready") and not bool(dress.get("is_built")):
		await dress.dressing_ready
	map_is_ready = true
	map_ready.emit()


func _build_world() -> void:
	var city_root := get_node_or_null("CityRoot") as Node3D
	var origin := Vector2.ZERO
	if city_root != null:
		origin = Vector2(city_root.position.x, city_root.position.z)
	var rect := Rect2(origin + CITY_MIN, CITY_MAX - CITY_MIN)
	_tag_surfaces(city_root)
	# Map.tscn already holds the baked beach / sea / buoys / wall as normal nodes (tools/BakeWorld.gd): edit them in the editor.
	# Delete the "Sea" node (and BeachTerrain, SeaFloor, BeachBody, SeaLimit, Buoys) to get the old code-built sea back.
	var baked_sea := get_node_or_null("Sea") as MeshInstance3D
	if baked_sea != null:
		_water_mat = baked_sea.mesh.material as ShaderMaterial
		set_process(_water_mat != null)
		if _water_mat != null and not (get_viewport() is SubViewport):
			# real waves: swaps the flat plane for the wave mesh and drives it with the weather (world/SeaController.gd)
			var sea_ctl := SeaController.new()
			sea_ctl.name = "SeaController"
			add_child(sea_ctl)
			sea_ctl.setup(baked_sea, _water_mat)
		return
	# the small menu preview (a SubViewport) only needs the pictures, not the physics parts
	var preview: bool = get_viewport() is SubViewport

	var ring := _perimeter(rect)
	var base: Array = ring[0]
	var nrm: Array = ring[1]
	_build_terrain(base, nrm, preview)
	if not preview:
		_build_wall(base, nrm)
	_build_buoys(base, nrm)
	_build_sea(rect)
	_verts = PackedVector3Array()
	_idx = PackedInt32Array()
	_col_faces = PackedVector3Array()
	set_process(true)


## Tells the footsteps (and anything else that asks world/SurfaceLookup.gd) what the floors are made of.
## The city slab is one collision shape, so it is tagged "city_grid": the material comes from the baked street / sidewalk grid.
func _tag_surfaces(city_root: Node3D) -> void:
	if city_root != null:
		var city_col := city_root.get_node_or_null("Collision")
		if city_col != null:
			city_col.set_meta("surface", "city_grid")
	var rest_col := get_node_or_null("Restaurant/Collision")
	if rest_col != null:
		rest_col.set_meta("surface", "tile")


func _process(delta: float) -> void:
	# keep the far water the same colour as the sky's horizon (the day / night cycle changes it all day)
	_env_timer -= delta
	if _env_timer > 0.0 or _water_mat == null:
		return
	_env_timer = 0.5
	if _env_node == null or not is_instance_valid(_env_node):
		var p: Node = get_parent()
		if p != null:
			_env_node = p.get_node_or_null("WorldEnvironment") as WorldEnvironment
		if _env_node == null:
			_env_tries += 1
			if _env_tries > 20:
				set_process(false)
			return
	var env: Environment = _env_node.environment
	if env != null:
		_water_mat.set_shader_parameter("horizon_color", env.fog_light_color)


## The outline of the slab as a list of points with outward normals: the sides, and a fan of normals at each corner
## (the fan makes the rings around the slab rounded at the corners instead of pointed). Returns [base points, normals].
func _perimeter(rect: Rect2) -> Array:
	var pts: Array = []
	var nrm: Array = []
	var x0 := rect.position.x
	var z0 := rect.position.y
	var x1 := rect.end.x
	var z1 := rect.end.y
	_fan(pts, nrm, Vector2(x0, z0), Vector2(-1, 0), Vector2(0, -1))
	_side(pts, nrm, Vector2(x0, z0), Vector2(x1, z0), Vector2(0, -1))
	_fan(pts, nrm, Vector2(x1, z0), Vector2(0, -1), Vector2(1, 0))
	_side(pts, nrm, Vector2(x1, z0), Vector2(x1, z1), Vector2(1, 0))
	_fan(pts, nrm, Vector2(x1, z1), Vector2(1, 0), Vector2(0, 1))
	_side(pts, nrm, Vector2(x1, z1), Vector2(x0, z1), Vector2(0, 1))
	_fan(pts, nrm, Vector2(x0, z1), Vector2(0, 1), Vector2(-1, 0))
	_side(pts, nrm, Vector2(x0, z1), Vector2(x0, z0), Vector2(-1, 0))
	return [pts, nrm]


func _fan(pts: Array, nrm: Array, corner: Vector2, from_n: Vector2, to_n: Vector2) -> void:
	var a0 := from_n.angle()
	var a1 := to_n.angle()
	for j in range(CORNER_STEPS + 1):
		var t := float(j) / float(CORNER_STEPS)
		pts.append(corner)
		nrm.append(Vector2.from_angle(lerp_angle(a0, a1, t)))


## Points strictly between the two corners (the corners themselves belong to the fans).
func _side(pts: Array, nrm: Array, a: Vector2, b: Vector2, n: Vector2) -> void:
	var count := maxi(1, int(ceil(a.distance_to(b) / SIDE_STEP)))
	for j in range(1, count):
		pts.append(a.lerp(b, float(j) / float(count)))
		nrm.append(n)


func _build_terrain(base: Array, nrm: Array, preview: bool) -> void:
	var n := base.size()
	var rings := RING_D.size()
	_verts.resize(n * rings)
	var normals := PackedVector3Array()
	normals.resize(n * rings)
	var colors := PackedColorArray()
	colors.resize(n * rings)
	for k in range(rings):
		var d: float = RING_D[k]
		var h := height_at(d)
		var sl := slope_at(d)
		var c := sand_color(h)
		for i in range(n):
			var b: Vector2 = base[i]
			var o: Vector2 = nrm[i]
			var p := b + o * d
			var vi := k * n + i
			_verts[vi] = Vector3(p.x, h, p.y)
			normals[vi] = Vector3(-sl * o.x, 1.0, -sl * o.y).normalized()
			colors[vi] = c

	_idx = PackedInt32Array()
	_col_faces = PackedVector3Array()
	for k in range(rings - 1):
		var collide: bool = float(RING_D[k + 1]) <= COLLIDE_D and not preview
		for i in range(n):
			var i1 := (i + 1) % n
			var a := k * n + i
			var b := k * n + i1
			var c := (k + 1) * n + i1
			var e := (k + 1) * n + i
			_add_tri(a, e, c, collide)
			_add_tri(a, c, b, collide)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = _idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var sand := TexLib.material("sand", Color.WHITE, 0.95, 0.12).duplicate() as StandardMaterial3D
	sand.vertex_color_use_as_albedo = true
	mesh.surface_set_material(0, sand)
	var mi := MeshInstance3D.new()
	mi.name = "BeachTerrain"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

	# a plain dark sea floor far below, so the deep sea never shows a hole
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(WATER_SIZE, WATER_SIZE)
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = sand_color(FLOOR_Y)
	floor_mat.roughness = 1.0
	floor_mesh.material = floor_mat
	var floor_mi := MeshInstance3D.new()
	floor_mi.name = "SeaFloor"
	floor_mi.mesh = floor_mesh
	floor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var centre := _centre_of(base)
	floor_mi.position = Vector3(centre.x, FLOOR_Y - 0.05, centre.y)
	add_child(floor_mi)

	if not preview:
		var body := StaticBody3D.new()
		body.name = "BeachBody"
		body.set_meta("surface", "sand")   # wet sand / wading water are decided by height (SurfaceLookup)
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(_col_faces)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		add_child(body)


## One triangle of the beach. Winding is fixed so the face looks up (Godot: front faces are clockwise).
func _add_tri(a: int, b: int, c: int, collide: bool) -> void:
	var pa := _verts[a]
	var pb := _verts[b]
	var pc := _verts[c]
	var face_n := (pa - pc).cross(pa - pb)
	if face_n.length_squared() < 1e-6:
		return # the corner fans start as a point: nothing to draw there
	if face_n.y < 0.0:
		var t := b
		b = c
		c = t
		var tp := pb
		pb = pc
		pc = tp
	_idx.append(a)
	_idx.append(b)
	_idx.append(c)
	if collide:
		_col_faces.append(pa)
		_col_faces.append(pb)
		_col_faces.append(pc)


func _centre_of(base: Array) -> Vector2:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in base:
		var v: Vector2 = p
		lo = Vector2(minf(lo.x, v.x), minf(lo.y, v.y))
		hi = Vector2(maxf(hi.x, v.x), maxf(hi.y, v.y))
	return (lo + hi) * 0.5


## Invisible wall along the line WADE_D metres out from the slab: you can wade in the shallows but not out to deep water.
func _build_wall(base: Array, nrm: Array) -> void:
	var n := base.size()
	var faces := PackedVector3Array()
	for i in range(n):
		var i1 := (i + 1) % n
		var p0: Vector2 = (base[i] as Vector2) + (nrm[i] as Vector2) * WADE_D
		var p1: Vector2 = (base[i1] as Vector2) + (nrm[i1] as Vector2) * WADE_D
		if p0.distance_to(p1) < 0.001:
			continue
		var a := Vector3(p0.x, FLOOR_Y, p0.y)
		var b := Vector3(p1.x, FLOOR_Y, p1.y)
		var c := Vector3(p1.x, WALL_TOP, p1.y)
		var e := Vector3(p0.x, WALL_TOP, p0.y)
		faces.append_array(PackedVector3Array([a, b, c, a, c, e]))
	var body := StaticBody3D.new()
	body.name = "SeaLimit"
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	add_child(body)


## A line of buoys along the wall so the limit of the swimming area can be seen.
func _build_buoys(base: Array, nrm: Array) -> void:
	var n := base.size()
	var spots: Array[Vector3] = []
	var carry := BUOY_SPACING * 0.5
	for i in range(n):
		var i1 := (i + 1) % n
		var p0: Vector2 = (base[i] as Vector2) + (nrm[i] as Vector2) * WADE_D
		var p1: Vector2 = (base[i1] as Vector2) + (nrm[i1] as Vector2) * WADE_D
		var seg := p0.distance_to(p1)
		if seg < 0.001:
			continue
		var walked := 0.0
		while carry <= seg - walked:
			walked += carry
			var q := p0.lerp(p1, walked / seg)
			spots.append(Vector3(q.x, SEA_Y + 0.05, q.y))
			carry = BUOY_SPACING
		carry -= seg - walked
	if spots.is_empty():
		return
	var sphere := SphereMesh.new()
	sphere.radius = 0.4
	sphere.height = 0.8
	sphere.radial_segments = 12
	sphere.rings = 6
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.36, 0.1)
	mat.roughness = 0.45
	sphere.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = sphere
	mm.instance_count = spots.size()
	for i in range(spots.size()):
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, spots[i]))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Buoys"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _build_sea(rect: Rect2) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(WATER_SIZE, WATER_SIZE)
	_water_mat = ShaderMaterial.new()
	_water_mat.shader = WATER_SHADER
	_water_mat.set_shader_parameter("city_min", rect.position)
	_water_mat.set_shader_parameter("city_max", rect.end)
	_water_mat.set_shader_parameter("sea_y", SEA_Y)
	_water_mat.set_shader_parameter("beach_w", BEACH_W)
	_water_mat.set_shader_parameter("floor_y", FLOOR_Y)
	plane.material = _water_mat
	var mi := MeshInstance3D.new()
	mi.name = "Sea"
	mi.mesh = plane
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("no_weather_overlay", true) # rain / snow overlay is for ground, not for the sea
	var centre := rect.get_center()
	mi.position = Vector3(centre.x, SEA_Y, centre.y)
	add_child(mi)
