extends "res://world/maps/forest/ForestRoads.gd"


# ───────────────────────────── the final height grid ─────────────────────────────

func _build_height_grid() -> void:
	_hg.resize(N * N)
	for iz in range(N):
		await _fslice()
		var z: float = float(iz) * STEP - HALF
		for ix in range(N):
			var x: float = float(ix) * STEP - HALF
			var i: int = iz * N + ix
			var h: float = _terrain_h(x, z)
			# the river: the banks come down toward the water, then the bed is cut (not inside the lake basin)
			var lk: float = smoothstep(0.95, 1.2, _lake_e(x, z))
			var rw: float = _riv_wide[i] * lk
			if rw > 0.0:
				var ry: float = _riv_y[i]
				var bank: float = ry + 1.0 + 0.25 * maxf(h - ry - 1.0, 0.0)
				h = lerpf(h, bank, rw)
				var rc: float = _riv_core[i] * lk
				if rc > 0.0:
					h = lerpf(h, ry - 2.2, smoothstep(0.0, 0.9, rc))
			# roads are cut / filled to the smoothed road profile
			var rr: float = _road_w[i]
			if rr > 0.0:
				h = lerpf(h, _road_h[i], smoothstep(0.0, 0.7, rr))
			# fishing beaches: a gravel shelf that slopes gently into the water
			var gw: float = _grav_w[i]
			if gw > 0.0:
				var shelf: float = WATER_Y - 1.4 + 1.9 * gw
				h = lerpf(h, shelf, smoothstep(0.0, 0.6, gw))
			_hg[i] = h
	_carve_mines()


func _normal_at(ix: int, iz: int) -> Vector3:
	var xl: int = maxi(ix - 1, 0)
	var xr: int = mini(ix + 1, N - 1)
	var zd: int = maxi(iz - 1, 0)
	var zu: int = mini(iz + 1, N - 1)
	var dhdx: float = (_hg[iz * N + xr] - _hg[iz * N + xl]) / (float(xr - xl) * STEP)
	var dhdz: float = (_hg[zu * N + ix] - _hg[zd * N + ix]) / (float(zu - zd) * STEP)
	return Vector3(-dhdx, 1.0, -dhdz).normalized()


func _color_at(ix: int, iz: int, h: float, nrm: Vector3) -> Color:
	var i: int = iz * N + ix
	var x: float = float(ix) * STEP - HALF
	var z: float = float(iz) * STEP - HALF
	var steep: float = 1.0 - nrm.y
	var patch: float = clampf(_n_detail.get_noise_2d(x * 0.6 + 300.0, z * 0.6) * 0.5 + 0.5, 0.0, 1.0)
	var c: Color = C_FOREST.lerp(C_GRASS, clampf(_meadow_w(x, z) + patch * 0.35, 0.0, 1.0))
	# bare rock on steep ground and high up
	var rock_k: float = maxf(smoothstep(0.17, 0.36, steep), smoothstep(70.0, 150.0, h) * 0.85)
	c = c.lerp(C_ROCK.lerp(C_ROCK_DARK, patch * 0.5), rock_k)
	# snow on the peaks
	var snow_k: float = smoothstep(175.0, 215.0, h) * (1.0 - smoothstep(0.25, 0.5, steep) * 0.6)
	c = c.lerp(C_SNOW, snow_k)
	# wet ground, lake bed and river bed
	c = c.lerp(C_LAKEBED, 1.0 - smoothstep(WATER_Y - 0.5, WATER_Y + 0.6, h))
	c = c.lerp(C_LAKEBED, smoothstep(0.3, 0.65, _riv_core[i]) * 0.85)
	c = c.lerp(C_GRAVEL, smoothstep(0.2, 0.6, _grav_w[i]))
	c = c.lerp(C_DIRT, smoothstep(0.45, 0.8, _road_w[i]))
	return c


## Ground texture weights for the shader (world/maps/mountain_ground.gdshader): Color(rock, walkway, beach/river/lake bed, snow).
## The second result (wet lake-bed darkening, meadow) goes to the vertex UV.
func _splat_at(ix: int, iz: int, h: float, nrm: Vector3) -> Color:
	var i: int = iz * N + ix
	var steep: float = 1.0 - nrm.y
	var rock_k: float = maxf(smoothstep(0.17, 0.36, steep), smoothstep(70.0, 150.0, h) * 0.85)
	var snow_k: float = smoothstep(175.0, 215.0, h) * (1.0 - smoothstep(0.25, 0.5, steep) * 0.6)
	var lake_k: float = 1.0 - smoothstep(WATER_Y - 0.5, WATER_Y + 0.6, h)
	var river_k: float = smoothstep(0.3, 0.65, _riv_core[i]) * 0.85
	var beach_k: float = maxf(smoothstep(0.2, 0.6, _grav_w[i]), maxf(lake_k, river_k))
	var path_k: float = smoothstep(0.45, 0.8, _road_w[i])
	# the beach / river / lake bed does not show through rock or the walkway
	rock_k *= 1.0 - beach_k
	return Color(rock_k, path_k, beach_k, snow_k)


func _splat_aux_at(ix: int, iz: int, h: float) -> Vector2:
	var i: int = iz * N + ix
	var x: float = float(ix) * STEP - HALF
	var z: float = float(iz) * STEP - HALF
	var patch: float = clampf(_n_detail.get_noise_2d(x * 0.6 + 300.0, z * 0.6) * 0.5 + 0.5, 0.0, 1.0)
	var lake_k: float = 1.0 - smoothstep(WATER_Y - 0.5, WATER_Y + 0.6, h)
	var river_k: float = smoothstep(0.3, 0.65, _riv_core[i]) * 0.85
	return Vector2(maxf(lake_k, river_k) * 0.8, clampf(_meadow_w(x, z) + patch * 0.35, 0.0, 1.0))


# ───────────────────────────── meshes + collision ─────────────────────────────

## Loads one ground texture. Order: imported resource -> raw image file (works even when Godot has not imported it yet)
## -> null (and a clear warning in the Output panel, so a missing file is never silent).
func _load_tex(file_name: String, mipmaps: bool = true) -> Texture2D:
	var path: String = TEX_DIR + file_name
	if ResourceLoader.exists(path):
		var t: Resource = load(path)
		if t is Texture2D:
			return _with_mipmaps(t as Texture2D, file_name.contains("normal"), mipmaps)
	if FileAccess.file_exists(path):
		var img: Image = Image.load_from_file(path)
		if img != null and not img.is_empty():
			if mipmaps:
				img.generate_mipmaps()
			return ImageTexture.create_from_image(img)
	push_warning("MountainForest: ground texture NOT found: " + path + " (copy assets/terrain/* from the assets repo)")
	return null


## The ground shader reads these textures through shader uniforms, so Godot's "Detect 3D" never sees them and imports them as plain
## uncompressed images WITHOUT mipmaps: far ground then sparkles (the noise on the screen) and every pixel reads the full 1024 image.
## This fixes it by itself at load time, with no editor step: mipmaps are generated, and on phones the colour textures are packed to
## ETC2 (4x less memory and bandwidth). A texture that already has mipmaps (good import settings) is used as it is.
## Normal maps keep full precision (only mipmaps are added).
func _with_mipmaps(t: Texture2D, is_normal: bool, want_mipmaps: bool) -> Texture2D:
	if not want_mipmaps:
		return t
	var img: Image = t.get_image()
	if img == null or img.is_empty() or img.has_mipmaps():
		return t
	if img.is_compressed():
		img.decompress()
	img.generate_mipmaps()
	if not is_normal and (OS.has_feature("android") or OS.has_feature("ios")):
		img.compress_from_channels(Image.COMPRESS_ETC2, Image.USED_CHANNELS_RGB)
	return ImageTexture.create_from_image(img)


func _flat_normal() -> Texture2D:
	var img := Image.create(4, 4, false, Image.FORMAT_RGB8)
	img.fill(Color(0.5, 0.5, 1.0))
	return ImageTexture.create_from_image(img)


func _load_ground_textures() -> void:
	_gt.clear()
	for k in ["forest_floor_color", "rock_color", "path_color", "beach_color"]:
		_gt[k] = _load_tex(k + ".jpg")
	for k2 in ["forest_floor_normal", "rock_normal"]:
		var t: Texture2D = _load_tex(k2 + ".jpg")
		_gt[k2] = t if t != null else _flat_normal()
	_use_tex = true
	for k3 in ["forest_floor_color", "rock_color", "path_color", "beach_color"]:
		if _gt[k3] == null:
			_use_tex = false
	if _use_tex:
		print("MountainForest: ground textures loaded (4 colour + 2 normal)")
	else:
		push_warning("MountainForest: using the plain-colour ground because a colour texture is missing")


func _make_ground_material() -> Material:
	if _use_tex:
		var sm := ShaderMaterial.new()
		sm.shader = GROUND_SHADER
		sm.set_shader_parameter("forest_tex", _gt["forest_floor_color"])
		sm.set_shader_parameter("forest_nrm", _gt["forest_floor_normal"])
		sm.set_shader_parameter("rock_tex", _gt["rock_color"])
		sm.set_shader_parameter("rock_nrm", _gt["rock_normal"])
		sm.set_shader_parameter("path_tex", _gt["path_color"])
		sm.set_shader_parameter("beach_tex", _gt["beach_color"])
		return sm
	var mat := TexLib.material("sand", Color.WHITE, 0.95, 0.12).duplicate() as StandardMaterial3D
	mat.vertex_color_use_as_albedo = true
	return mat


func _build_chunks(preview: bool) -> void:
	var mat: Material = _make_ground_material()
	var body: StaticBody3D = null
	if not preview:
		body = _slot("Ground", func() -> Node: return StaticBody3D.new()) as StaticBody3D
		body.set_meta("surface", "grass")
		body.set_meta("surface_fn", Callable(self, "surface_at"))
	var chunks_root: Node = _slot("Chunks", func() -> Node: return Node3D.new())
	var vc: int = CHUNK_CELLS + 1
	for cz in range(CHUNKS):
		for cx in range(CHUNKS):
			await _fslice()
			var x0: int = cx * CHUNK_CELLS
			var z0: int = cz * CHUNK_CELLS
			var verts := PackedVector3Array()
			var normals := PackedVector3Array()
			var colors := PackedColorArray()
			var uvs := PackedVector2Array()
			uvs.resize(vc * vc)
			verts.resize(vc * vc)
			normals.resize(vc * vc)
			colors.resize(vc * vc)
			for lz in range(vc):
				for lx in range(vc):
					var ix: int = x0 + lx
					var iz: int = z0 + lz
					var h: float = _hg[iz * N + ix]
					var nrm: Vector3 = _normal_at(ix, iz)
					var k: int = lz * vc + lx
					verts[k] = Vector3(float(ix) * STEP - HALF, h, float(iz) * STEP - HALF)
					normals[k] = nrm
					if _use_tex:
						colors[k] = _splat_at(ix, iz, h, nrm)
						uvs[k] = _splat_aux_at(ix, iz, h)
					else:
						colors[k] = _color_at(ix, iz, h, nrm)
			var idx := PackedInt32Array()
			idx.resize(CHUNK_CELLS * CHUNK_CELLS * 6)
			var q: int = 0
			for lz in range(CHUNK_CELLS):
				for lx in range(CHUNK_CELLS):
					if not _holes.is_empty() and _holes.has((z0 + lz) * (N - 1) + (x0 + lx)):
						continue   # a cave tunnel runs under this cell (MineBuilder.gd builds the opening)
					var a: int = lz * vc + lx
					var b: int = a + 1
					var c: int = a + vc
					var d: int = c + 1
					idx[q] = a
					idx[q + 1] = b
					idx[q + 2] = c
					idx[q + 3] = b
					idx[q + 4] = d
					idx[q + 5] = c
					q += 6
			idx.resize(q)
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = verts
			arrays[Mesh.ARRAY_NORMAL] = normals
			arrays[Mesh.ARRAY_COLOR] = colors
			if _use_tex:
				arrays[Mesh.ARRAY_TEX_UV] = uvs
			arrays[Mesh.ARRAY_INDEX] = idx
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(0, mat)
			var mi := MeshInstance3D.new()
			mi.name = "Chunk_%d_%d" % [cx, cz]
			mi.mesh = mesh
			# The terrain (mountains) must cast shadows: with OFF the sun shone straight through the mountains and into the caves.
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
			chunks_root.add_child(mi)
			if body != null:
				var faces := PackedVector3Array()
				faces.resize(idx.size())
				for f in range(idx.size()):
					faces[f] = verts[idx[f]]
				var shape := ConcavePolygonShape3D.new()
				shape.backface_collision = true
				shape.set_faces(faces)
				var cs := CollisionShape3D.new()
				cs.name = "Shape_%d_%d" % [cx, cz]
				cs.shape = shape
				body.add_child(cs)


# ───────────────────────────── water ─────────────────────────────

func _build_water() -> void:
	# the lake: one plane, hidden under the ground everywhere except inside the basin.
	# The scene (Mountain_Forest.tscn) already holds a plain "Lake" node: it gets the wave material + a subdivided plane too (before, it never had waves).
	var water_root: Node = _slot("Water", func() -> Node: return Node3D.new())
	var lake_mat := ShaderMaterial.new()
	lake_mat.shader = WATER_SHADER
	lake_mat.set_shader_parameter("lake_waves", 1.0)
	lake_mat.set_shader_parameter("lake_c", LAKE_C)
	lake_mat.set_shader_parameter("lake_r", LAKE_R)
	lake_mat.set_shader_parameter("foam_amount", 0.8)
	_lake_mat = lake_mat
	var plane := PlaneMesh.new()
	plane.size = Vector2(LAKE_R.x * 2.0 * 1.9, LAKE_R.y * 2.0 * 1.9)
	plane.subdivide_width = 179    # the waves move the vertices: about 2 m between two vertices (the rings of bodies need it)
	plane.subdivide_depth = 119
	lake_mat.set_shader_parameter("fx_cell", 2.1)
	plane.material = lake_mat
	var lake: MeshInstance3D = water_root.get_node_or_null("Lake") as MeshInstance3D
	if lake == null:
		lake = MeshInstance3D.new()
		lake.name = "Lake"
		water_root.add_child(lake)
	lake.mesh = plane
	lake.material_override = lake_mat
	lake.position = Vector3(LAKE_C.x, WATER_DRAW_Y, LAKE_C.y)
	lake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lake.extra_cull_margin = 3.0    # the waves lift the plane above its flat box
	lake.set_meta("no_weather_overlay", true)
	# the river: a ribbon (5 vertices across) that follows the river line downhill. Thin at the spring (fades in), wider downstream,
	# opens up at the mouth and runs a little into the lake plane. It has the sea waves, foam and sun glitter too.
	var river_mat := ShaderMaterial.new()
	river_mat.shader = WATER_SHADER
	river_mat.set_shader_parameter("edge_fade", 1.0)
	river_mat.set_shader_parameter("use_uv", 1.0)
	river_mat.set_shader_parameter("alpha_base", 0.85)
	river_mat.set_shader_parameter("river_waves", 1.0)
	river_mat.set_shader_parameter("foam_amount", 1.0)
	_river_mat = river_mat
	var n: int = _river_pts.size()
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var along: float = 0.0
	var last_base: int = -1
	const COLS: int = 5
	for i in range(n):
		var p: Vector2 = _river_pts[i]
		if i > 0:
			along += _river_pts[i - 1].distance_to(p)
		var s_m: float = _river_s[i]
		if s_m < 18.0 or _lake_e(p.x, p.y) < 0.86:
			last_base = -1   # no water at the very spring, and none deep inside the lake (the lake plane is there)
			continue
		var dir: Vector2 = (_river_pts[mini(i + 1, n - 1)] - _river_pts[maxi(i - 1, 0)]).normalized()
		var perp := Vector2(-dir.y, dir.x)
		var hw: float = lerpf(1.3, RIVER_HALF_WIDTH, smoothstep(0.0, 150.0, s_m)) * (1.0 + 0.8 * smoothstep(_river_total - 50.0, _river_total, s_m))
		var y: float = _river_y[i] - 0.2 + 0.03 * smoothstep(_river_total - 60.0, _river_total, s_m)   # a hair above the lake plane at the mouth (no z-fight)
		var fade_in: float = smoothstep(18.0, 80.0, s_m)   # the stream fades in from nothing
		var base: int = verts.size()
		for c in range(COLS):
			var cx: float = float(c) / float(COLS - 1) * 2.0 - 1.0
			var q: Vector2 = p + perp * (cx * hw)
			verts.append(Vector3(q.x, y, q.y))
			uvs.append(Vector2(float(c) / float(COLS - 1), along / 6.0))
			norms.append(Vector3.UP)
			var wave_k: float = (1.0 - smoothstep(0.6, 1.0, absf(cx))) * smoothstep(40.0, 160.0, s_m)   # no waves at the banks / the spring
			cols.append(Color(wave_k, 0.0, 0.0, fade_in))
		if last_base >= 0:
			for c in range(COLS - 1):
				var a0: int = last_base + c
				var b0: int = base + c
				idx.append(a0)
				idx.append(b0)
				idx.append(a0 + 1)
				idx.append(a0 + 1)
				idx.append(b0)
				idx.append(b0 + 1)
		last_base = base
	if verts.size() >= 2 * COLS:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_COLOR] = cols
		arrays[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var river: MeshInstance3D = water_root.get_node_or_null("River") as MeshInstance3D
		if river == null:
			river = MeshInstance3D.new()
			river.name = "River"
			water_root.add_child(river)
		river.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		river.set_meta("no_weather_overlay", true)
		river.mesh = mesh
		river.extra_cull_margin = 3.0
		river.material_override = river_mat   # always ours (the scene's River material has no waves)


## Invisible walls on the four edges (the mountains are already very high there; this only stops anybody on top of them).
func _build_walls() -> void:
	if has_node("MapLimit") and (get_node("MapLimit") as Node).get_child_count() > 0:
		return   # the four wall boxes are real nodes in the scene
	var body := StaticBody3D.new()
	body.name = "MapLimit"
	add_child(body)
	var span: float = HALF * 2.0 + 40.0
	var defs: Array = [
		[Vector3(0.0, 200.0, -HALF - 1.0), Vector3(span, 900.0, 2.0)],
		[Vector3(0.0, 200.0, HALF + 1.0), Vector3(span, 900.0, 2.0)],
		[Vector3(-HALF - 1.0, 200.0, 0.0), Vector3(2.0, 900.0, span)],
		[Vector3(HALF + 1.0, 200.0, 0.0), Vector3(2.0, 900.0, span)],
	]
	for d in defs:
		var sh := BoxShape3D.new()
		sh.size = d[1]
		var cs := CollisionShape3D.new()
		cs.shape = sh
		cs.position = d[0]
		body.add_child(cs)
