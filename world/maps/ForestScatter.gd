extends Node3D
## Vegetation of the Mountain Forest map (phase 2): oak + birch trees and four kinds of grass.
## Only this map uses it (the city map is not touched). Created by MountainForest.gd (_build_vegetation).
##
## Trees   : 5 oak + 3 birch variants (assets/forest/Trees), placed on a jittered grid inside forest patches (noise).
##           Never on roads, river, lake, beaches, meadow, clearings, spawn points, steep rock or high up
##           (MountainForest.tree_allowed decides). Every tree is the same everywhere (fixed seed) -> same forest on all LAN players.
## Grass   : 4 kinds (assets/forest/Grass/Tufts_*.glb, small tufts cut from the original huge grass meshes),
##           MultiMesh per 150 m chunk. Only the grass sways with the wind (world/maps/grass_wind.gdshader);
##           the strength follows WeatherController.wind_strength().
## Speed   : MultiMesh (one draw call per chunk+variant), no shadows, leaves use alpha-scissor (no blending).
##           LOD by distance: far chunks show fewer and fewer instances (visible_instance_count) and nothing beyond ~500 m;
##           the distances shrink on their own when PerformanceManager reports slow frames (quality 1.0 -> 0.45).
## Collision: only the trees near the camera get a trunk collider (a pool of 28 cylinders that follows the camera).
##
## Env pack (assets/forest/Env, compressed for the phone: see ForestEnv.gd): 3 pines (mostly higher up) and 3 maples are mixed into the forest,
##           plus 4 bushes (understory), ferns / leafy clumps and two kinds of grass cards spread over the ground. Missing files are skipped.
##
## Nothing here needs the editor: the meshes come from the .gltf / .glb files (their .import files are made by Godot).

const TREE_DIR: String = "res://assets/forest/Trees/"
const GRASS_DIR: String = "res://assets/forest/Grass/"
const WIND_SHADER: Shader = preload("res://world/maps/grass_wind.gdshader")
const Env = preload("res://world/maps/ForestEnv.gd")

const OAKS: Array[String] = ["Oak_658", "Oak_038", "Oak_585", "Oak_920", "Oak_813"]
const BIRCHES: Array[String] = ["Birch_124", "Birch_154", "Birch_025"]

const HALF: float = 500.0
const CHUNK: float = 150.0
## Grid spacing of the trees (m): smaller = denser forest. 4.4 m (was 5.5) + a higher base chance below = about 1.8x more trees.
const TREE_CELL: float = 4.4
const TREE_SEED: int = 20261122
## How green the leaves of the old oak / birch trees are made (0 = texture colour, 1 = fully green).
const OLD_LEAF_GREEN: float = 0.15

## Grass kinds. cell = grid spacing (m), smin/smax = random scale, range = distance (m) where it fades out,
## sway = height (m, tuft space) where the wind movement is full, tufts = which tufts of the .glb are used.
## (range is never above 85 m: grass_wind.gdshader shrinks every tuft to nothing at 85 m, so drawing it further was wasted work.)
const GRASS_TYPES: Array = [
	{"id": "close", "file": "Tufts_Close.glb", "tufts": [3, 4], "cell": 3.6, "smin": 0.8, "smax": 1.15, "range": 85.0, "sway": 0.6, "seed": 101, "w": 1.5, "h": 0.5, "ystretch": 1.5},
	{"id": "green", "file": "Tufts_Green.glb", "tufts": [0, 1], "cell": 6.0, "smin": 0.75, "smax": 1.15, "range": 85.0, "sway": 2.0, "seed": 202, "w": 1.3, "h": 0.75, "ystretch": 1.0},
	{"id": "dry", "file": "Tufts_Dry.glb", "tufts": [0, 1], "cell": 8.0, "smin": 0.7, "smax": 1.1, "range": 85.0, "sway": 2.5, "seed": 303, "w": 1.2, "h": 0.85, "ystretch": 1.0},
]
## The raw tufts of the .glb are HUGE (3-5 m wide, up to 5 m tall) and the "close" ones are flat mats (that was the giant / fallen grass).
## _build_grass() measures every tuft mesh and scales it to the width "w" / height "h" (metres) of its kind, so all of them stand about the same size.
## ystretch = extra height for the flat "close" tufts (stands up instead of lying down).

const COLLIDER_POOL: int = 40
const ROCK_POOL: int = 28
const ROCK_COLLIDER_RADIUS: float = 40.0
const COLLIDER_RADIUS: float = 30.0
const TRUNK_COLLIDER_H: float = 24.0   # trunk collider height at scale 1 (covers the tree top, so a helicopter hits the upper trunk too)

## Set by MountainForest.gd before add_child().
var map: Node3D
var preview: bool = false

var _chunks: Array = []                # {"mmi", "mm", "n", "c", "k" (0 tree / 1 grass), "r", "shown"}
var _tree_pos: Dictionary = {}         # Vector2i chunk -> Array of Vector4(x, y, z, scale)
var _grass_mats: Array[ShaderMaterial] = []
var _quality: float = 1.0
## Graphics tier (0.55 weak phone .. 1.0 strong): scales how far trees and grass are drawn. Follows the settings (view distance).
var _tier: float = 1.0
## Settings "foliage" (0.3 .. 1.0): scales how far trees / grass / bushes are drawn. The forest is the biggest GPU cost on weak phones.
## Only the drawing is thinned (visible_instance_count): the trees themselves and their colliders are the same for every player.
var _foliage: float = 0.8
## Real draw distance of the player camera (settings "view_distance"): nothing beyond it is worth drawing.
var _view_far: float = 500.0
var _lod_t: float = 0.0
var _wind_t: float = 0.0
var _qual_t: float = 0.0
var _col_t: float = 0.0
var _wc: Node
var _pm: Node
var _col_body: StaticBody3D
var _col_shapes: Array[CollisionShape3D] = []
var _rock_pos: Dictionary = {}         # Vector2i chunk -> Array of [Vector3 centre, float yaw, Vector3 box size] (big rocks only)
var _rock_body: StaticBody3D
var _rock_shapes: Array[CollisionShape3D] = []
var _rock_slot_id: Array[int] = []      # which rock (its id) every pool slot holds now (-1 = free): a rock keeps its slot while near, so no collider pops / swaps under the player
var _rock_next_id: int = 0
var _rock_by_id: Dictionary = {}        # id -> the [centre, yaw, box size, id] entry
var _last_col := Vector3(1.0e9, 0.0, 1.0e9)


var _started: bool = false


const _GS = preload("res://ui/GameSettings.gd")

func _ready() -> void:
	# Created by script (map already set) -> start now. Placed in the scene (map still null) -> MountainForest.gd calls start().
	if map == null:
		set_process(false)
		return
	start()


## Emitted when every tree / grass / plant / rock is in place (the build is spread over many frames, see _slice()).
signal built
var is_built: bool = false

## The build used to run in ONE frame (about 3.3 s here, many seconds on a phone: the 2 s "stopped drawing frames" stalls in the logs).
## Now every row of the placement loops checks the clock and gives the frame back after SLICE_US microseconds.
## The numbers drawn are exactly the same as before (same seeds, same order), so every LAN player still gets the same forest.
const SLICE_US: int = 5000
var _slice_t0: int = 0

func _slice() -> void:
	if Time.get_ticks_usec() - _slice_t0 > SLICE_US:
		await get_tree().process_frame
		_slice_t0 = Time.get_ticks_usec()


func start() -> void:
	if _started or map == null:
		return
	_started = true
	_wc = get_tree().root.find_child("WeatherController", true, false)
	_pm = get_tree().root.find_child("PerformanceManager", true, false)
	_slice_t0 = Time.get_ticks_usec()
	await _build_trees()
	if not preview:
		await _build_grass()
		await _build_env_plants()
		await _build_rocks()
		_build_colliders()
	set_process(not preview)
	is_built = true
	built.emit()


# ───────────────────────────── helpers ─────────────────────────────

func _noise(freq: float, octaves: int, seed_v: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.frequency = freq
	n.fractal_octaves = octaves
	n.seed = seed_v
	return n


func _find_mesh(root: Node, mesh_name: String = "") -> MeshInstance3D:
	if mesh_name != "":
		var named: Node = root.find_child(mesh_name, true, false)
		if named is MeshInstance3D:
			return named as MeshInstance3D
	if root is MeshInstance3D:
		return root as MeshInstance3D
	var all: Array[Node] = root.find_children("*", "MeshInstance3D", true, false)
	if all.size() > 0:
		return all[0] as MeshInstance3D
	return null


## A tree mesh whose leaf material (the one with alpha) is switched from blending to alpha-scissor: cheaper and
## no sorting problems between the leaf cards.
func _load_tree_mesh(path: String) -> Mesh:
	var ps := load(path) as PackedScene
	if ps == null:
		push_warning("ForestScatter: missing " + path)
		return null
	var inst: Node = ps.instantiate()
	var mi: MeshInstance3D = _find_mesh(inst)
	var out: Mesh = null
	if mi != null and mi.mesh != null:
		out = mi.mesh.duplicate()
		for s in range(out.get_surface_count()):
			var src := out.surface_get_material(s) as StandardMaterial3D
			if src == null:
				continue
			var m := src.duplicate() as StandardMaterial3D
			if m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and m.albedo_texture != null:
				# leaves: the same light on both sides of a card (no neon / dull sides) and greener (the old leaves had almost no green)
				out.surface_set_material(s, Env.leaf_material(m.albedo_texture, Color(0.85, 1.0, 0.75) * m.albedo_color, 0.5, OLD_LEAF_GREEN))
				continue
			if m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				m.alpha_scissor_threshold = 0.5
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
			out.surface_set_material(s, m)
	inst.free()
	return out


func _shuffle(a: Array, rng: RandomNumberGenerator) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var t: Variant = a[i]
		a[i] = a[j]
		a[j] = t


func _chunk_index(v: float) -> int:
	return clampi(floori((v + HALF) / CHUNK), 0, 6)


func _spawn_multimesh(mesh: Mesh, xf: Array, rng: RandomNumberGenerator, cx: int, cz: int, kind: int, range_m: float, tag: String = "") -> void:
	if xf.is_empty():
		return
	_shuffle(xf, rng)   # random order: showing only the first part of the list thins the chunk evenly
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xf.size()
	# one buffer upload instead of N set_instance_transform() calls (12 floats per instance: 3x4 matrix, row by row)
	var buf := PackedFloat32Array()
	buf.resize(xf.size() * 12)
	var o: int = 0
	for t in xf:
		var tr: Transform3D = t
		var b: Basis = tr.basis
		var org: Vector3 = tr.origin
		buf[o] = b.x.x; buf[o + 1] = b.y.x; buf[o + 2] = b.z.x; buf[o + 3] = org.x
		buf[o + 4] = b.x.y; buf[o + 5] = b.y.y; buf[o + 6] = b.z.y; buf[o + 7] = org.y
		buf[o + 8] = b.x.z; buf[o + 9] = b.y.z; buf[o + 10] = b.z.z; buf[o + 11] = org.z
		o += 12
	mm.buffer = buf
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mmi.set_meta("no_weather_overlay", true)
	mmi.set_meta("veg_kind", tag)   # only read by PerfLogger (per-kind cost test); no effect on the game
	add_child(mmi)
	var center := Vector3(-HALF + (float(cx) + 0.5) * CHUNK, 0.0, -HALF + (float(cz) + 0.5) * CHUNK)
	_chunks.append({"mmi": mmi, "mm": mm, "n": xf.size(), "c": center, "k": kind, "r": range_m, "shown": xf.size()})


# ───────────────────────────── trees ─────────────────────────────

func _build_trees() -> void:
	var meshes_oak: Array[Mesh] = []
	var meshes_birch: Array[Mesh] = []
	for nm in OAKS:
		var m: Mesh = _load_tree_mesh(TREE_DIR + "Oak/" + nm + ".gltf")
		if m != null:
			meshes_oak.append(m)
	for nm in BIRCHES:
		var m2: Mesh = _load_tree_mesh(TREE_DIR + "Birch/" + nm + ".gltf")
		if m2 != null:
			meshes_birch.append(m2)
	var env: Dictionary = Env.trees()
	var meshes_pine: Array[Mesh] = []
	var meshes_maple: Array[Mesh] = []
	meshes_pine.assign(env["pines"])
	meshes_maple.assign(env["maples"])
	if meshes_oak.is_empty() and meshes_birch.is_empty() and meshes_pine.is_empty() and meshes_maple.is_empty():
		return
	var all_meshes: Array[Mesh] = []
	all_meshes.append_array(meshes_oak)
	all_meshes.append_array(meshes_birch)
	all_meshes.append_array(meshes_maple)
	all_meshes.append_array(meshes_pine)
	# the tree leaf shader sways with the same `wind` value as the grass: register its materials in the list _process feeds
	for am in all_meshes:
		for si in range(am.get_surface_count()):
			var lm := am.surface_get_material(si) as ShaderMaterial
			if lm != null and lm.shader != null and lm.shader.resource_path.ends_with("forest_leaf.gdshader") and not _grass_mats.has(lm):
				_grass_mats.append(lm)
	var base_birch: int = meshes_oak.size()
	var base_maple: int = base_birch + meshes_birch.size()
	var base_pine: int = base_maple + meshes_maple.size()

	var rng := RandomNumberGenerator.new()
	rng.seed = TREE_SEED
	var n_dens: FastNoiseLite = _noise(0.0055, 3, 811)
	var n_mix: FastNoiseLite = _noise(0.011, 2, 977)
	var n_pine: FastNoiseLite = _noise(0.0042, 2, 1203)
	var cells: int = int(2.0 * HALF / TREE_CELL)
	var buckets: Dictionary = {}   # Vector3i(cx, cz, variant) -> Array[Transform3D]
	for gz in range(cells):
		await _slice()
		for gx in range(cells):
			# every random number is drawn before any check, so the forest never depends on which checks pass
			var jx: float = rng.randf_range(0.12, 0.88)
			var jz: float = rng.randf_range(0.12, 0.88)
			var r_acc: float = rng.randf()
			var r_kind: float = rng.randf()
			var r_var: float = rng.randf()
			var r_yaw: float = rng.randf() * TAU
			var r_sc: float = rng.randf()
			var r_pine: float = rng.randf()
			var r_maple: float = rng.randf()
			var x: float = -HALF + (float(gx) + jx) * TREE_CELL
			var z: float = -HALF + (float(gz) + jz) * TREE_CELL
			var dens: float = smoothstep(-0.45, 0.15, n_dens.get_noise_2d(x, z))
			if r_acc > 0.36 + 0.64 * dens:
				continue
			if not map.call("tree_allowed", x, z):
				continue
			var birch_zone: bool = n_mix.get_noise_2d(x, z) > 0.18
			var want_birch: bool = (birch_zone and r_kind < 0.85) or r_kind < 0.04
			var y: float = float(map.call("height_at", x, z))
			# pines like it higher up and in their own patches; maples are mixed in among the oaks
			var conifer_p: float = clampf(smoothstep(18.0, 65.0, y) * 0.85 + 0.30 * n_pine.get_noise_2d(x, z) + 0.12, 0.0, 0.95)
			var variant: int = -1
			var scale_v: float = 1.0
			if want_birch and not meshes_birch.is_empty():
				variant = base_birch + mini(int(r_var * float(meshes_birch.size())), meshes_birch.size() - 1)
				scale_v = 0.9 + 0.35 * r_sc
			elif not meshes_pine.is_empty() and r_pine < conifer_p:
				variant = base_pine + mini(int(r_var * float(meshes_pine.size())), meshes_pine.size() - 1)
				scale_v = 0.8 + 0.4 * r_sc
			elif not meshes_maple.is_empty() and (r_maple < 0.38 or meshes_oak.is_empty()):
				variant = base_maple + mini(int(r_var * float(meshes_maple.size())), meshes_maple.size() - 1)
				scale_v = 0.8 + 0.35 * r_sc
			elif not meshes_oak.is_empty():
				variant = mini(int(r_var * float(meshes_oak.size())), meshes_oak.size() - 1)
				scale_v = 0.85 + 0.35 * r_sc
			elif not meshes_birch.is_empty():
				variant = base_birch + mini(int(r_var * float(meshes_birch.size())), meshes_birch.size() - 1)
				scale_v = 0.9 + 0.35 * r_sc
			else:
				variant = base_pine + mini(int(r_var * float(meshes_pine.size())), meshes_pine.size() - 1)
				scale_v = 0.8 + 0.4 * r_sc
			var basis := Basis(Vector3.UP, r_yaw).scaled(Vector3.ONE * scale_v)
			var cx: int = _chunk_index(x)
			var cz: int = _chunk_index(z)
			var key := Vector3i(cx, cz, variant)
			if not buckets.has(key):
				buckets[key] = []
			(buckets[key] as Array).append(Transform3D(basis, Vector3(x, y - 0.25, z)))
			var ck := Vector2i(cx, cz)
			if not _tree_pos.has(ck):
				_tree_pos[ck] = []
			(_tree_pos[ck] as Array).append(Vector4(x, y, z, scale_v))
	for key in buckets.keys():
		var k: Vector3i = key
		_spawn_multimesh(all_meshes[k.z], buckets[key], rng, k.x, k.y, 0, 0.0, "tree")
		await _slice()


# ───────────────────────────── grass ─────────────────────────────

func _grass_material(src: Material, sway: float) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = WIND_SHADER
	var st := src as StandardMaterial3D
	if st != null:
		sm.set_shader_parameter("albedo_tex", st.albedo_texture)
		sm.set_shader_parameter("tint", Color(st.albedo_color.r, st.albedo_color.g, st.albedo_color.b, 1.0))
		# every grass texture has an alpha channel (Tufts_Close.glb is flagged opaque, which made solid squares): always cut by alpha
	sm.set_shader_parameter("use_alpha", true)
	sm.set_shader_parameter("sway_height", sway)
	sm.set_shader_parameter("wind", 0.15)
	_grass_mats.append(sm)
	return sm


func _build_grass() -> void:
	var n_g: FastNoiseLite = _noise(0.018, 3, 31)
	var n_dry: FastNoiseLite = _noise(0.012, 3, 53)
	for gt in GRASS_TYPES:
		var def: Dictionary = gt
		var ps := load(GRASS_DIR + String(def["file"])) as PackedScene
		if ps == null:
			push_warning("ForestScatter: missing grass " + String(def["file"]))
			continue
		var inst: Node = ps.instantiate()
		var meshes: Array[Mesh] = []
		var norms: Array[float] = []   # per mesh: scale that brings the raw tuft to the size of its kind
		for ti in def["tufts"]:
			var mi: MeshInstance3D = _find_mesh(inst, "Tuft_%d" % int(ti))
			if mi == null or mi.mesh == null:
				continue
			var mesh: Mesh = mi.mesh.duplicate()
			if mesh.get_surface_count() > 0:
				mesh.surface_set_material(0, _grass_material(mi.mesh.surface_get_material(0), float(def["sway"])))
			meshes.append(mesh)
			var sz: Vector3 = mesh.get_aabb().size
			var by_h: float = float(def["h"]) / maxf(sz.y * float(def["ystretch"]), 0.05)
			var by_w: float = float(def["w"]) / maxf(maxf(sz.x, sz.z), 0.05)
			norms.append(minf(by_h, by_w))
		inst.free()
		if meshes.is_empty():
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = int(def["seed"])
		var cell: float = float(def["cell"])
		var cells: int = int(2.0 * HALF / cell)
		var buckets: Dictionary = {}
		var id: String = String(def["id"])
		for gz in range(cells):
			await _slice()
			for gx in range(cells):
				var jx: float = rng.randf_range(0.1, 0.9)
				var jz: float = rng.randf_range(0.1, 0.9)
				var r_acc: float = rng.randf()
				var r_var: float = rng.randf()
				var r_yaw: float = rng.randf() * TAU
				var r_sc: float = rng.randf()
				var x: float = -HALF + (float(gx) + jx) * cell
				var z: float = -HALF + (float(gz) + jz) * cell
				var p: float = 0.0
				match id:
					"close":
						p = 0.55 + 0.25 * n_g.get_noise_2d(x, z)
					"green":
						p = smoothstep(-0.1, 0.5, n_g.get_noise_2d(x, z)) * 0.85
					"dry":
						p = smoothstep(0.15, 0.55, n_dry.get_noise_2d(x, z)) * 0.85
					_:
						p = 0.45
				if r_acc > p:
					continue
				if not map.call("grass_allowed", x, z):
					continue
				var y: float = float(map.call("height_at", x, z))
				var vi: int = mini(int(r_var * float(meshes.size())), meshes.size() - 1)
				var s: float = lerpf(float(def["smin"]), float(def["smax"]), r_sc) * norms[vi]
				var basis := Basis(Vector3.UP, r_yaw).scaled(Vector3(s, s * float(def["ystretch"]), s))
				var key := Vector3i(_chunk_index(x), _chunk_index(z), vi)
				if not buckets.has(key):
					buckets[key] = []
				(buckets[key] as Array).append(Transform3D(basis, Vector3(x, y - 0.03, z)))
		for key in buckets.keys():
			var k: Vector3i = key
			_spawn_multimesh(meshes[k.z], buckets[key], rng, k.x, k.y, 1, float(def["range"]), "tufts_" + id)
			await _slice()


# ───────────────────────────── env pack: bushes, ferns, grass cards ─────────────────────────────

## Bushes (understory, standing still) + the ground cover of ForestEnv.plant_defs() (sways with the wind).
## Same fixed seeds everywhere -> the same plants on all LAN players. Far chunks thin out with distance like the grass (_update_lod).
func _build_env_plants() -> void:
	var n_a: FastNoiseLite = _noise(0.021, 3, 6101)
	var n_b: FastNoiseLite = _noise(0.013, 3, 6203)
	var defs: Array = Env.plant_defs(_grass_mats)
	var bush_meshes: Array[Mesh] = Env.bushes()
	if not bush_meshes.is_empty():
		defs.append({"id": "bush", "meshes": bush_meshes, "cell": 13.0, "smin": 0.5, "smax": 0.9, "range": 170.0, "seed": 4505})
	for dv in defs:
		var def: Dictionary = dv
		var meshes: Array[Mesh] = []
		meshes.assign(def["meshes"])
		if meshes.is_empty():
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = int(def["seed"])
		var cell: float = float(def["cell"])
		var cells: int = int(2.0 * HALF / cell)
		var id: String = String(def["id"])
		var buckets: Dictionary = {}
		for gz in range(cells):
			await _slice()
			for gx in range(cells):
				var jx: float = rng.randf_range(0.1, 0.9)
				var jz: float = rng.randf_range(0.1, 0.9)
				var r_acc: float = rng.randf()
				var r_var: float = rng.randf()
				var r_yaw: float = rng.randf() * TAU
				var r_sc: float = rng.randf()
				var x: float = -HALF + (float(gx) + jx) * cell
				var z: float = -HALF + (float(gz) + jz) * cell
				var p: float = 0.0
				var on_forest_ground: bool = false   # true = only where trees may stand (not on roads / meadow / beaches / river bank)
				match id:
					"fern":
						p = smoothstep(-0.1, 0.45, n_a.get_noise_2d(x, z)) * 0.75
						on_forest_ground = true
					"leafy":
						p = 0.12 + 0.35 * smoothstep(-0.3, 0.4, n_b.get_noise_2d(x, z))
						on_forest_ground = true
					"blades":
						p = 0.55 + 0.25 * n_a.get_noise_2d(x, z)
					"tall":
						p = smoothstep(-0.2, 0.5, n_b.get_noise_2d(x, z)) * 0.8
					"bush":
						p = 0.10 + 0.55 * smoothstep(0.0, 0.5, n_a.get_noise_2d(x, z))
						on_forest_ground = true
					_:
						p = 0.4
				if r_acc > p:
					continue
				if on_forest_ground:
					if not map.call("tree_allowed", x, z):
						continue
				elif not map.call("grass_allowed", x, z):
					continue
				var y: float = float(map.call("height_at", x, z))
				var s: float = lerpf(float(def["smin"]), float(def["smax"]), r_sc)
				var basis := Basis(Vector3.UP, r_yaw).scaled(Vector3.ONE * s)
				var vi: int = mini(int(r_var * float(meshes.size())), meshes.size() - 1)
				var key := Vector3i(_chunk_index(x), _chunk_index(z), vi)
				if not buckets.has(key):
					buckets[key] = []
				(buckets[key] as Array).append(Transform3D(basis, Vector3(x, y - 0.04, z)))
		for key in buckets.keys():
			var k: Vector3i = key
			_spawn_multimesh(meshes[k.z], buckets[key], rng, k.x, k.y, 1, float(def["range"]), "env_" + id)
			await _slice()


# ───────────────────────────── rocks (env pack) ─────────────────────────────

## Big rocks (2-6 m, patchy, 38 m grid) and small rocks (about 11 m grid), spread at random with fixed seeds (same on every LAN player).
## Never on roads, river, lake, beaches. They sink a little into the ground. Only the big ones get a collider (a box, see _update_colliders).
func _build_rocks() -> void:
	var rocks: Dictionary = Env.rocks()
	var n_r: FastNoiseLite = _noise(0.009, 2, 7301)
	for kind in range(2):
		var list: Array = rocks["big"] if kind == 0 else rocks["small"]
		if list.is_empty():
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = 7400 + kind
		var cell: float = 38.0 if kind == 0 else 11.0
		var cells: int = int(2.0 * HALF / cell)
		var buckets: Dictionary = {}
		for gz in range(cells):
			await _slice()
			for gx in range(cells):
				var jx: float = rng.randf_range(0.1, 0.9)
				var jz: float = rng.randf_range(0.1, 0.9)
				var r_acc: float = rng.randf()
				var r_var: float = rng.randf()
				var r_yaw: float = rng.randf() * TAU
				var r_sc: float = rng.randf()
				var r_tx: float = rng.randf_range(-1.0, 1.0)
				var r_tz: float = rng.randf_range(-1.0, 1.0)
				var x: float = -HALF + (float(gx) + jx) * cell
				var z: float = -HALF + (float(gz) + jz) * cell
				var patch: float = smoothstep(0.0, 0.5, n_r.get_noise_2d(x, z))   # rocks come in patches
				var p: float = (0.28 + 0.40 * patch) if kind == 0 else (0.14 + 0.36 * patch)
				if r_acc > p:
					continue
				if not map.call("grass_allowed", x, z):
					continue
				var vi: int = mini(int(r_var * float(list.size())), list.size() - 1)
				var def: Dictionary = list[vi]
				var sc: float = float(def["scale"]) * (lerpf(0.7, 1.3, r_sc) if kind == 0 else lerpf(0.6, 1.5, r_sc))
				var size: Vector3 = def["size"]
				var y: float = float(map.call("height_at", x, z)) - size.y * sc * 0.22   # sunk into the ground
				var tilt: float = 0.05 if kind == 0 else 0.12
				var basis := Basis(Vector3.UP, r_yaw) * Basis(Vector3.RIGHT, r_tx * tilt) * Basis(Vector3.FORWARD, r_tz * tilt)
				basis = basis.scaled_local(Vector3.ONE * sc)
				var key := Vector3i(_chunk_index(x), _chunk_index(z), vi)
				if not buckets.has(key):
					buckets[key] = []
				(buckets[key] as Array).append(Transform3D(basis, Vector3(x, y, z)))
				# every rock the player can touch gets a collider (small ones too, if big enough to bump into); box = 0.95 of the mesh box
				if kind == 0 or size.y * sc > 0.45:
					var ck := Vector2i(_chunk_index(x), _chunk_index(z))
					if not _rock_pos.has(ck):
						_rock_pos[ck] = []
					var rentry: Array = [Vector3(x, y + size.y * sc * 0.5, z), r_yaw, size * sc * (0.95 if kind == 0 else 0.9), _rock_next_id]
					_rock_by_id[_rock_next_id] = rentry
					_rock_next_id += 1
					(_rock_pos[ck] as Array).append(rentry)
		for key in buckets.keys():
			var k: Vector3i = key
			var md: Dictionary = list[k.z]
			_spawn_multimesh(md["mesh"], buckets[key], rng, k.x, k.y, 1, 420.0 if kind == 0 else 120.0, "rock_big" if kind == 0 else "rock_small")
			await _slice()


# ───────────────────────────── tree trunk colliders (only near the camera) ─────────────────────────────

func _build_colliders() -> void:
	_col_body = StaticBody3D.new()
	_col_body.name = "TreeColliders"
	_col_body.set_meta("surface", "grass")
	add_child(_col_body)
	for i in range(COLLIDER_POOL):
		var sh := CylinderShape3D.new()
		sh.radius = 0.5
		sh.height = TRUNK_COLLIDER_H
		var cs := CollisionShape3D.new()
		cs.shape = sh
		cs.disabled = true
		_col_body.add_child(cs)
		_col_shapes.append(cs)
	# the big rocks: a few boxes that follow the camera (bare rock under the feet)
	_rock_body = StaticBody3D.new()
	_rock_body.name = "RockColliders"
	_rock_body.set_meta("surface", "concrete")
	add_child(_rock_body)
	for i in range(ROCK_POOL):
		var rs := CollisionShape3D.new()
		rs.shape = BoxShape3D.new()
		rs.disabled = true
		_rock_body.add_child(rs)
		_rock_shapes.append(rs)
		_rock_slot_id.append(-1)


func _update_colliders(center: Vector3) -> void:
	if _col_shapes.is_empty():
		return
	var ci: int = _chunk_index(center.x)
	var cj: int = _chunk_index(center.z)
	var r2: float = COLLIDER_RADIUS * COLLIDER_RADIUS
	var cands: Array = []
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var key := Vector2i(ci + dx, cj + dz)
			if not _tree_pos.has(key):
				continue
			for v in (_tree_pos[key] as Array):
				var t: Vector4 = v
				var d2: float = (t.x - center.x) * (t.x - center.x) + (t.z - center.z) * (t.z - center.z)
				if d2 < r2:
					cands.append([d2, t])
	cands.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for i in range(_col_shapes.size()):
		var cs: CollisionShape3D = _col_shapes[i]
		if i < cands.size():
			var t2: Vector4 = (cands[i] as Array)[1]
			var ch: float = TRUNK_COLLIDER_H * maxf(t2.w, 1.0)
			(cs.shape as CylinderShape3D).radius = 0.5 * t2.w
			(cs.shape as CylinderShape3D).height = ch
			cs.position = Vector3(t2.x, t2.y + ch * 0.5 - 0.5, t2.z)
			cs.disabled = false
		else:
			cs.disabled = true
	_update_rock_colliders(center, ci, cj)


func _update_rock_colliders(center: Vector3, ci: int, cj: int) -> void:
	if _rock_shapes.is_empty():
		return
	var r2: float = ROCK_COLLIDER_RADIUS * ROCK_COLLIDER_RADIUS
	var keep2: float = (ROCK_COLLIDER_RADIUS + 8.0) * (ROCK_COLLIDER_RADIUS + 8.0)   # hysteresis: a rock leaves its slot only 8 m after it left the radius
	var cands: Array = []
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var key := Vector2i(ci + dx, cj + dz)
			if not _rock_pos.has(key):
				continue
			for rv in (_rock_pos[key] as Array):
				var rk: Array = rv
				var c: Vector3 = rk[0]
				var d2: float = (c.x - center.x) * (c.x - center.x) + (c.z - center.z) * (c.z - center.z)
				if d2 < r2:
					cands.append([d2, rk])
	cands.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	# 1) rocks that already own a slot keep it (never rewritten, so nothing moves while the player stands on / leans against it)
	var have: Dictionary = {}
	for i in range(_rock_shapes.size()):
		var rid: int = _rock_slot_id[i]
		if rid < 0:
			continue
		var rk3: Array = _rock_by_id[rid]
		var c3: Vector3 = rk3[0]
		var dd: float = (c3.x - center.x) * (c3.x - center.x) + (c3.z - center.z) * (c3.z - center.z)
		if dd > keep2:
			_rock_slot_id[i] = -1
			_rock_shapes[i].disabled = true
		else:
			have[rid] = true
	# 2) the nearest new rocks take the free slots
	var slot: int = 0
	for cd in cands:
		var rk2: Array = (cd as Array)[1]
		var id2: int = int(rk2[3])
		if have.has(id2):
			continue
		while slot < _rock_shapes.size() and _rock_slot_id[slot] >= 0:
			slot += 1
		if slot >= _rock_shapes.size():
			break
		_rock_slot_id[slot] = id2
		have[id2] = true
		var rs: CollisionShape3D = _rock_shapes[slot]
		rs.shape = _rock_hull(rk2[2])
		rs.position = rk2[0]
		rs.rotation = Vector3(0.0, float(rk2[1]), 0.0)
		rs.disabled = false


## The collider of a rock: a box whose top is narrower than its foot (a squat pyramid with a flat top). A plain box was a vertical wall
## wider than the visible rock: the player stuck to it, jittered along it and could not slide off the top. The sloped sides let him slide.
func _rock_hull(size: Vector3) -> ConvexPolygonShape3D:
	var hx: float = size.x * 0.5
	var hy: float = size.y * 0.5
	var hz: float = size.z * 0.5
	var tx: float = hx * 0.6
	var tz: float = hz * 0.6
	var pts := PackedVector3Array([
		Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz), Vector3(hx, -hy, hz), Vector3(-hx, -hy, hz),
		Vector3(-tx, hy, -tz), Vector3(tx, hy, -tz), Vector3(tx, hy, tz), Vector3(-tx, hy, tz)])
	var sh := ConvexPolygonShape3D.new()
	sh.points = pts
	return sh


# ───────────────────────────── per-frame: LOD, wind, quality, colliders ─────────────────────────────

func _reference_point() -> Vector3:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null:
		return cam.global_position
	var pl: Node3D = get_tree().get_first_node_in_group("player") as Node3D
	if pl != null:
		return pl.global_position
	return Vector3(1.0e9, 0.0, 1.0e9)


func _process(delta: float) -> void:
	_lod_t += delta
	_wind_t += delta
	_qual_t += delta
	_col_t += delta
	if _qual_t >= 1.0:
		_qual_t = 0.0
		if _pm != null:
			var ms: float = float(_pm.get("_frame_ms"))
			var target: float = clampf(remap(ms, 22.0, 45.0, 1.0, 0.45), 0.45, 1.0)
			_quality = lerpf(_quality, target, 0.25)
		var gs = _GS   # untyped on purpose: its functions are static
		_view_far = float(gs.get_value("view_distance"))
		_tier = clampf(_view_far / 380.0, 0.55, 1.0)
		_foliage = clampf(float(gs.get_value("foliage")), 0.3, 1.0)
	if _wind_t >= 0.3:
		_wind_t = 0.0
		var w: float = 0.15
		if _wc != null and _wc.has_method("wind_strength"):
			w = float(_wc.call("wind_strength"))
		for m in _grass_mats:
			m.set_shader_parameter("wind", w)
	if _lod_t >= 0.4:
		_lod_t = 0.0
		_update_lod(_reference_point())
	if _col_t >= 0.25:
		_col_t = 0.0
		var rp: Vector3 = _reference_point()
		if rp.x < 1.0e8 and rp.distance_squared_to(_last_col) > 1.0:
			_last_col = rp
			_update_colliders(rp)


func _update_lod(cam: Vector3) -> void:
	for e in _chunks:
		var c: Vector3 = e["c"]
		var d: float = maxf(Vector2(cam.x - c.x, cam.z - c.z).length() - CHUNK * 0.7, 0.0)
		var f: float = 0.0
		if int(e["k"]) == 0:
			# dense forest: everything near, then quickly fewer trees (1.0 -> 0.25 -> 0.06) and nothing beyond ~480 m
			var qt: float = _quality * _tier * _foliage
			var full: float = 85.0 * qt
			var mid: float = 210.0 * qt
			# beyond the camera's far plane nothing is seen anyway. The old 420 m end of the forest is kept for view distances up to ~470 m;
			# with a longer view distance (up to 1000 m) the thinnest ring (6% of the trees) is drawn out to 90% of it.
			var cut: float = minf(maxf(420.0, _view_far * 0.9) * qt, _view_far)
			if d >= cut:
				f = 0.0
			elif d < full:
				f = 1.0
			elif d < mid:
				f = lerpf(1.0, 0.25, (d - full) / maxf(mid - full, 1.0))
			elif d < cut:
				f = lerpf(0.25, 0.06, (d - mid) / maxf(cut - mid, 1.0))
		else:
			var r: float = minf(float(e["r"]) * _quality * _tier * _foliage, _view_far)
			if d < r * 0.5:
				f = 1.0
			elif d < r:
				f = 1.0 - (d - r * 0.5) / (r * 0.5)
		var n: int = int(e["n"])
		var want: int = int(ceil(float(n) * f))
		if want != int(e["shown"]):
			e["shown"] = want
			(e["mm"] as MultiMesh).visible_instance_count = want
			(e["mmi"] as MultiMeshInstance3D).visible = want > 0
