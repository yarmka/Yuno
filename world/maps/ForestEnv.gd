extends RefCounted
## Forest environment pack of the Mountain Forest map (assets/forest/Env): extra trees (3 pines + 3 maples), 4 bushes, ferns and grass cards.
## Everything was compressed for the phone: meshes simplified (trees ~2.6-3k triangles), textures are small WebP atlases (only the colour map:
## no normal / roughness / AO maps), the sounds are short mono OGG loops (see world/maps/ForestAmbience.gd).
## The materials are made here in code (cheap StandardMaterial3D, alpha-scissor leaves, no blending). Nothing needs the editor: missing files are skipped.
##
## Used by ForestScatter.gd:   trees() -> {"pines": [Mesh], "maples": [Mesh]}      bushes() -> [Mesh]      plant_defs(wind_mats) -> [Dictionary]
##                             rocks() -> {"big": [{mesh, scale}], "small": [...]}      leaf_material(texture, tint, cut, green_mix) (also for the old trees)

const DIR: String = "res://assets/forest/Env/"
const WIND_SHADER: Shader = preload("res://world/maps/grass_wind.gdshader")
const LEAF_SHADER: Shader = preload("res://world/maps/forest_leaf.gdshader")

static var _tex: Dictionary = {}


static func texture(tex_name: String) -> Texture2D:
	if _tex.has(tex_name):
		return _tex[tex_name]
	var t := load(DIR + "textures/" + tex_name + ".webp") as Texture2D
	if t == null:
		push_warning("ForestEnv: missing texture " + tex_name)
	_tex[tex_name] = t
	return t


## The mesh of models/<file>.glb (surface 0 = bark / trunk, surface 1 = leaves for trees and bushes).
static func _mesh_of(file: String) -> Mesh:
	var ps := load(DIR + "models/" + file + ".glb") as PackedScene
	if ps == null:
		push_warning("ForestEnv: missing model " + file)
		return null
	var inst: Node = ps.instantiate()
	var out: Mesh = null
	var found: Array[Node] = inst.find_children("*", "MeshInstance3D", true, false)
	if found.size() > 0 and (found[0] as MeshInstance3D).mesh != null:
		out = (found[0] as MeshInstance3D).mesh.duplicate()
	inst.free()
	return out


static func _bark_mat(tex_name: String, tint: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = texture(tex_name)
	m.albedo_color = tint
	m.roughness = 1.0
	m.metallic_specular = 0.0
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return m


## Leaf cards: forest_leaf.gdshader (the same light on both sides of a card, alpha-scissor). green_mix > 0 turns the leaves green.
static func leaf_material(tex: Texture2D, tint: Color, cut: float = 0.42, green_mix: float = 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = LEAF_SHADER
	m.set_shader_parameter("albedo_tex", tex)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("alpha_cut", cut)
	m.set_shader_parameter("green_mix", green_mix)
	return m


static func _leaf_mat(tex_name: String, tint: Color, cut: float) -> ShaderMaterial:
	return leaf_material(texture(tex_name), tint, cut, 0.0)


static func _dressed(file: String, bark: StandardMaterial3D, leaf: ShaderMaterial) -> Mesh:
	var m: Mesh = _mesh_of(file)
	if m == null:
		return null
	if m.get_surface_count() > 0:
		m.surface_set_material(0, bark)
	if m.get_surface_count() > 1:
		m.surface_set_material(1, leaf)
	return m


static func trees() -> Dictionary:
	var pines: Array[Mesh] = []
	var maples: Array[Mesh] = []
	# one material pair per species, shared by its 3 variants (fewer state changes)
	var pine_bark := _bark_mat("pine_bark", Color(0.8, 0.75, 0.7))
	var pine_leaf := _leaf_mat("pine_leaf", Color(0.8, 1.0, 0.8), 0.42)
	var maple_bark := _bark_mat("maple_bark", Color(0.85, 0.8, 0.75))
	var maple_leaf := _leaf_mat("maple_leaf", Color(0.85, 1.3, 1.5), 0.42)
	for i in range(1, 4):
		var p: Mesh = _dressed("pine%d" % i, pine_bark, pine_leaf)
		if p != null:
			pines.append(p)
		var m: Mesh = _dressed("maple%d" % i, maple_bark, maple_leaf)
		if m != null:
			maples.append(m)
	return {"pines": pines, "maples": maples}


static func bushes() -> Array[Mesh]:
	var out: Array[Mesh] = []
	var bark := _bark_mat("bush_bark", Color(1.0, 1.0, 1.0))
	var leaf := _leaf_mat("bush_leaf", Color(0.85, 1.05, 0.85), 0.4)
	for i in range(1, 5):
		var b: Mesh = _dressed("bush%d" % i, bark, leaf)
		if b != null:
			out.append(b)
	return out


## Two crossed vertical quads (4 triangles), origin at the foot: a grass card.
static func card_mesh(width: float, height: float) -> ArrayMesh:
	var v := PackedVector3Array()
	var uv := PackedVector2Array()
	var nrm := PackedVector3Array()
	var idx := PackedInt32Array()
	var hw: float = width * 0.5
	for q in 2:
		var b: int = v.size()
		var a := Vector3(1.0, 0.0, 0.0) if q == 0 else Vector3(0.0, 0.0, 1.0)
		v.append(-a * hw)
		v.append(a * hw)
		v.append(a * hw + Vector3(0.0, height, 0.0))
		v.append(-a * hw + Vector3(0.0, height, 0.0))
		uv.append(Vector2(0.0, 1.0))
		uv.append(Vector2(1.0, 1.0))
		uv.append(Vector2(1.0, 0.0))
		uv.append(Vector2(0.0, 0.0))
		for k in 4:
			nrm.append(Vector3.UP)   # lit like the ground: soft, no dark back faces
		idx.append_array(PackedInt32Array([b, b + 1, b + 2, b, b + 2, b + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _wind_mat(tex_name: String, tint: Color, sway: float, cut: float, wind_mats: Array) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = WIND_SHADER
	sm.set_shader_parameter("albedo_tex", texture(tex_name))
	sm.set_shader_parameter("tint", tint)
	sm.set_shader_parameter("use_alpha", true)
	sm.set_shader_parameter("alpha_cut", cut)
	sm.set_shader_parameter("sway_height", sway)
	sm.set_shader_parameter("wind", 0.15)
	wind_mats.append(sm)   # ForestScatter sets "wind" on all of them from the weather
	return sm


## Ground cover. Every entry: id, meshes, cell (grid spacing m), smin / smax (scale), range (m where it fades out), seed, wind (true = sways).
## `wind_mats` receives the materials that sway (ForestScatter updates their wind strength).
static func plant_defs(wind_mats: Array) -> Array:
	var defs: Array = []
	# ferns / leafy clumps (5 models, one 256 px atlas)
	var fern_mat: ShaderMaterial = _wind_mat("fern", Color(1.25, 1.25, 1.2), 0.9, 0.4, wind_mats)
	var ferns: Array[Mesh] = []
	for nm in ["grass1", "grass2", "grass3"]:
		var m: Mesh = _mesh_of(nm)
		if m != null:
			m.surface_set_material(0, fern_mat)
			ferns.append(m)
	if not ferns.is_empty():
		defs.append({"id": "fern", "meshes": ferns, "cell": 9.0, "smin": 0.55, "smax": 1.0, "range": 85.0, "seed": 4101})
	var small: Array[Mesh] = []
	for nm in ["grass4", "grass5"]:
		var m2: Mesh = _mesh_of(nm)
		if m2 != null:
			m2.surface_set_material(0, fern_mat)
			small.append(m2)
	if not small.is_empty():
		defs.append({"id": "leafy", "meshes": small, "cell": 5.5, "smin": 0.6, "smax": 1.1, "range": 80.0, "seed": 4202})
	# grass blade cards (crossed quads, 4 triangles each)
	var card1 := card_mesh(1.3, 1.1)
	card1.surface_set_material(0, _wind_mat("grass_card1", Color(1.1, 1.5, 1.8), 1.0, 0.35, wind_mats))
	var card2 := card_mesh(1.1, 1.5)
	card2.surface_set_material(0, _wind_mat("grass_card2", Color(1.15, 1.5, 1.75), 1.4, 0.35, wind_mats))
	defs.append({"id": "blades", "meshes": [card1], "cell": 3.4, "smin": 0.8, "smax": 1.3, "range": 70.0, "seed": 4303})
	defs.append({"id": "tall", "meshes": [card2], "cell": 6.0, "smin": 0.8, "smax": 1.35, "range": 85.0, "seed": 4404})
	return defs


# ───────────────────────────── rocks ─────────────────────────────

## Base scale of every rock model (the raw models are 1-8 m): big rocks end up 2-6 m high, small rocks 0.5-1.3 m.
const BIG_ROCKS: Array = [["rock_big1", 2.0, 2], ["rock_big2", 2.2, 2], ["rock_big3", 1.6, 3], ["rock_big4", 1.0, 3], ["rock_big5", 0.8, 3]]
const SMALL_ROCKS: Array = [["rock_small1", 0.45, 2], ["rock_small2", 0.45, 2], ["rock_small3", 0.5, 2], ["rock_small4", 0.8, 3], ["rock_small5", 0.8, 3]]


static func _rock_mat(n: int) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = texture("rock%d_base" % n)
	m.normal_enabled = true
	m.normal_texture = texture("rock%d_normal" % n)
	m.roughness = 0.92
	m.metallic_specular = 0.2
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return m


## Every entry: {"mesh": Mesh (foot at y = 0, centred on x / z), "scale": base scale, "size": Vector3 raw size of the mesh}.
static func rocks() -> Dictionary:
	var mats: Dictionary = {2: _rock_mat(2), 3: _rock_mat(3)}
	var out: Dictionary = {"big": [], "small": []}
	for kind in ["big", "small"]:
		var src: Array = BIG_ROCKS if kind == "big" else SMALL_ROCKS
		for e in src:
			var d: Array = e
			var m: Mesh = _mesh_of(String(d[0]))
			if m == null:
				continue
			m.surface_set_material(0, mats[int(d[2])])
			(out[kind] as Array).append({"mesh": m, "scale": float(d[1]), "size": m.get_aabb().size})
	return out
