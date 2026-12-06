extends "res://world/maps/forest/ForestApi.gd"

const WaterFx = preload("res://world/WaterEffects.gd")   # section 2: bodies in the water -> the lake / river shaders


func _ready() -> void:
	var preview: bool = get_viewport() is SubViewport   # the small menu preview only needs the picture
	var _t0 = Time.get_ticks_msec()
	_fs_t0 = Time.get_ticks_usec()
	_setup_noise()
	print("FORESTT _setup_noise() ", Time.get_ticks_msec() - _t0)
	_t0 = Time.get_ticks_msec()
	await _setup_features()
	await _fslice()
	print("FORESTT _setup_features() ", Time.get_ticks_msec() - _t0)
	_t0 = Time.get_ticks_msec()
	await _load_ground_textures()
	await _fslice()
	print("FORESTT _load_ground_textures() ", Time.get_ticks_msec() - _t0)
	_t0 = Time.get_ticks_msec()
	await _build_height_grid()
	await _fslice()
	print("FORESTT _build_height_grid() ", Time.get_ticks_msec() - _t0)
	if preview:
		# the small menu preview only needs the picture: no collision nodes
		for nm in ["Ground", "MapLimit"]:
			var extra: Node = get_node_or_null(nm)
			if extra != null:
				extra.free()
	_t0 = Time.get_ticks_msec()
	await _build_chunks(preview)
	await _fslice()
	print("FORESTT _build_chunks(preview) ", Time.get_ticks_msec() - _t0)
	_t0 = Time.get_ticks_msec()
	await _build_water()
	await _fslice()
	print("FORESTT _build_water() ", Time.get_ticks_msec() - _t0)
	_t0 = Time.get_ticks_msec()
	await _build_vegetation(preview)
	await _fslice()
	print("FORESTT _build_vegetation(preview) ", Time.get_ticks_msec() - _t0)
	_t0 = Time.get_ticks_msec()
	await _build_buildings(preview)
	await _fslice()
	print("FORESTT _build_buildings(preview) ", Time.get_ticks_msec() - _t0)
	_t0 = Time.get_ticks_msec()
	await _build_mines(preview)
	await _fslice()
	print("FORESTT _build_mines(preview) ", Time.get_ticks_msec() - _t0)
	_t0 = Time.get_ticks_msec()
	await _build_ambience(preview)
	await _fslice()
	print("FORESTT _build_ambience(preview) ", Time.get_ticks_msec() - _t0)
	_t0 = Time.get_ticks_msec()
	await _register_lake_physics(preview)
	await _fslice()
	print("FORESTT _register_lake_physics(preview ", Time.get_ticks_msec() - _t0)
	if not preview:
		_t0 = Time.get_ticks_msec()
		await _build_walls()
		await _fslice()
		print("FORESTT _build_walls() ", Time.get_ticks_msec() - _t0)
	_t0 = Time.get_ticks_msec()
	await _place_spawns()
	await _fslice()
	print("FORESTT _place_spawns() ", Time.get_ticks_msec() - _t0)
	_t0 = Time.get_ticks_msec()
	_set_preview_camera()
	print("FORESTT _set_preview_camera() ", Time.get_ticks_msec() - _t0)
	map_is_ready = true
	map_ready.emit()


# ───────────────────────────── scene nodes ─────────────────────────────
# The scene (Mountain_Forest.tscn) holds the real nodes: Ground, Chunks, Water/Lake, Water/River, Vegetation, MapLimit,
# SpawnPoints/Spawn1..9. The script only FILLS them (terrain meshes, collision, river mesh, tree/grass scatter, spawn heights).
# If a node is missing (old scene) it is created, so the map works either way.

func _slot(node_name: String, make: Callable, parent: Node = null) -> Node:
	var host: Node = parent if parent != null else self
	var n: Node = host.get_node_or_null(node_name)
	if n == null:
		n = make.call()
		n.name = node_name
		host.add_child(n)
	return n


# ───────────────────────────── public helpers ─────────────────────────────

## Ground height (world metres) at x / z (bilinear on the grid).
func height_at(x: float, z: float) -> float:
	var fx: float = clampf((x + HALF) / STEP, 0.0, float(N - 1))
	var fz: float = clampf((z + HALF) / STEP, 0.0, float(N - 1))
	var ix: int = mini(int(fx), N - 2)
	var iz: int = mini(int(fz), N - 2)
	var tx: float = fx - float(ix)
	var tz: float = fz - float(iz)
	var h00: float = _hg[iz * N + ix]
	var h10: float = _hg[iz * N + ix + 1]
	var h01: float = _hg[(iz + 1) * N + ix]
	var h11: float = _hg[(iz + 1) * N + ix + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


## Footstep material under a world point (world/SurfaceLookup.gd calls this through the "surface_fn" meta of the ground body).
## Names are the ones of audio/FootstepSfx.gd: grass, gravel, mud, wet_sand, water, concrete (= bare rock).
func surface_at(pos: Vector3) -> String:
	var p: Vector3 = to_local(pos)
	var ix: int = clampi(roundi((p.x + HALF) / STEP), 0, N - 1)
	var iz: int = clampi(roundi((p.z + HALF) / STEP), 0, N - 1)
	var i: int = iz * N + ix
	var e: float = _lake_e(p.x, p.z)
	if p.y < WATER_Y - 0.12 and e < 1.2:
		return "water"
	if _riv_core[i] > 0.35 and p.y < _riv_y[i] - 0.15:
		return "water"
	if _road_w[i] > 0.55 or _grav_w[i] > 0.3:
		return "gravel"
	if p.y < WATER_Y + 0.45 and e < 1.5:
		return "mud"
	if _normal_at(ix, iz).y < 0.83 or p.y > 150.0:
		return "concrete"
	return "grass"


## Is this x / z point in water (lake or river)? For the swimming / fishing code of the next phases.
func is_water(x: float, z: float) -> bool:
	if _lake_e(x, z) < 1.05:
		return true
	var ix: int = clampi(roundi((x + HALF) / STEP), 0, N - 1)
	var iz: int = clampi(roundi((z + HALF) / STEP), 0, N - 1)
	var i: int = iz * N + ix
	return _riv_core[i] > 0.35 and height_at(x, z) < _riv_y[i] - 0.15


# ───────────────────────────── vegetation (trees + grass) ─────────────────────────────

func _build_vegetation(preview: bool) -> void:
	var fs: Node3D = get_node_or_null("Vegetation") as Node3D
	if fs == null:
		fs = ForestScatter.new()
		fs.name = "Vegetation"
		fs.map = self
		fs.preview = preview
		add_child(fs)   # its _ready starts the scatter
		return
	# the scene already has the Vegetation node (with ForestScatter.gd): give it the map and start it
	fs.set("map", self)
	fs.set("preview", preview)
	fs.call("start")


## Wind, birds and river sound of the forest (world/maps/ForestAmbience.gd). Not in the small menu preview.
func _build_ambience(preview: bool) -> void:
	if preview or get_node_or_null("ForestAmbience") != null:
		return
	var amb := ForestAmbience.new()
	amb.name = "ForestAmbience"
	amb.map = self
	add_child(amb)


# ───────────────────────────── swimming + waves in the lake and the river ─────────────────────────────

## Flat water level at x / z for the swimming code (WaterQuery.lake_fn): the lake or the river water, else WaterQuery.NO_WATER.
func lake_surface(x: float, z: float) -> float:
	if _lake_e(x, z) < 1.12:
		return WATER_Y
	var ix: int = clampi(roundi((x + HALF) / STEP), 0, N - 1)
	var iz: int = clampi(roundi((z + HALF) / STEP), 0, N - 1)
	var i: int = iz * N + ix
	if _riv_core[i] > 0.35 and height_at(x, z) < _riv_y[i] - 0.15:
		return _riv_y[i] - 0.2
	return WaterQuery.NO_WATER


## Wave height above the flat lake level (WaterQuery.wave_func): the sea waves, smaller, fading out toward the shore. Same as lake_waves in mountain_lake.gdshader.
func _lake_wave(x: float, z: float) -> float:
	var shore: float = 1.0 - smoothstep(0.55, 0.95, _lake_e(x, z))
	if shore <= 0.0:
		return 0.0
	return SeaWaves.height(x, z) * LAKE_WAVE_K * shore


func _register_lake_physics(preview: bool) -> void:
	if preview:
		return
	WaterQuery.lake_fn = Callable(self, "lake_surface")
	WaterQuery.wave_func = Callable(self, "_lake_wave")
	SeaWaves.update_wind()
	_update_lake_weather(true)
	# section 2: every body in the lake / river (player, cars, NPCs, falling objects) is measured and sent to the water shaders
	var wfx: Node = WaterFx.ensure(self)
	wfx.bind_material(_lake_mat)
	wfx.bind_material(_river_mat)


func _exit_tree() -> void:
	if WaterQuery.lake_fn.is_valid() and WaterQuery.lake_fn.get_object() == self:
		WaterQuery.lake_fn = Callable()
		if WaterQuery.wave_func.is_valid() and WaterQuery.wave_func.get_object() == self:
			WaterQuery.wave_func = Callable()


func _process(delta: float) -> void:
	if _lake_mat == null and _river_mat == null:
		return
	if _lake_mat != null:
		_lake_mat.set_shader_parameter("wave_time", SeaWaves.time())
	if _river_mat != null:
		_river_mat.set_shader_parameter("wave_time", SeaWaves.time())
	_lake_t += delta
	if _lake_t >= 1.0:
		_lake_t = 0.0
		_update_lake_weather(false)


## Bigger waves with more wind (the weather), same rule as the sea: wind -> swell, a slowly turning wave direction.
func _update_lake_weather(snap: bool) -> void:
	var wc: Node = get_tree().root.find_child("WeatherController", true, false)
	var wind: float = 0.15
	if wc != null and wc.has_method("wind_strength"):
		wind = float(wc.call("wind_strength"))
	var target: float = clampf(0.10 + wind * 0.55, 0.08, 0.7)
	if snap:
		SeaWaves.swell = target
	else:
		SeaWaves.swell = move_toward(SeaWaves.swell, target, 0.04)
	SeaWaves.update_wind()
	# realism (section 1): sky colour for the mirror, rougher + whiter in wind, grey under rain (same rules as the sea)
	var hor: Color = Color(0.5, 0.66, 0.88)
	var env_node: WorldEnvironment = get_tree().root.find_child("WorldEnvironment", true, false) as WorldEnvironment
	if env_node != null and env_node.environment != null:
		hor = env_node.environment.fog_light_color
	var gray: float = 0.0
	if wc != null and wc.has_method("is_raining") and bool(wc.call("is_raining")):
		gray = 0.7
	for wm in [_lake_mat, _river_mat]:
		if wm == null:
			continue
		var wmat: ShaderMaterial = wm
		wmat.set_shader_parameter("horizon_color", hor)
		wmat.set_shader_parameter("weather_gray", gray)
		wmat.set_shader_parameter("chop", 0.25 + 0.75 * SeaWaves.swell)
		wmat.set_shader_parameter("foam_boost", pow(SeaWaves.swell, 1.5))
		wmat.set_shader_parameter("wave_amp", SeaWaves.amplitude() * LAKE_WAVE_K)
		wmat.set_shader_parameter("group_depth", SeaWaves.group_depth())
		wmat.set_shader_parameter("wind_dir", SeaWaves.wind_dir)
		wmat.set_shader_parameter("wave_period", SeaWaves.PERIOD)


func _grid_i(x: float, z: float) -> int:
	var ix: int = clampi(roundi((x + HALF) / STEP), 0, N - 1)
	var iz: int = clampi(roundi((z + HALF) / STEP), 0, N - 1)
	return iz * N + ix


## May a tree stand here? (ForestScatter.gd asks.) No trees: on roads (+5 m), river bank, lake shore, beaches, the open meadow,
## the clearings, near spawn points, on steep rock, high up on the mountains or at the very edge of the map.
func tree_allowed(x: float, z: float) -> bool:
	if _site_blocked(x, z, 0.0):
		return false
	if absf(x) > HALF - 12.0 or absf(z) > HALF - 12.0:
		return false
	var h: float = height_at(x, z)
	if h > 92.0 or h < WATER_Y + 0.8:
		return false
	var ix: int = clampi(roundi((x + HALF) / STEP), 0, N - 1)
	var iz: int = clampi(roundi((z + HALF) / STEP), 0, N - 1)
	if _normal_at(ix, iz).y < 0.80:
		return false
	if _meadow_w(x, z) > 0.04 or _lake_e(x, z) < 1.3:
		return false
	var i: int = iz * N + ix
	if _riv_wide[i] > 0.5 or _grav_w[i] > 0.02:
		return false
	if _road_w[i] > 0.0:
		return false
	var margin: float = 5.0
	if _road_w[_grid_i(x + margin, z)] > 0.0 or _road_w[_grid_i(x - margin, z)] > 0.0 \
			or _road_w[_grid_i(x, z + margin)] > 0.0 or _road_w[_grid_i(x, z - margin)] > 0.0:
		return false
	for c in CLEARINGS:
		var cv: Vector3 = c
		if Vector2(x, z).distance_to(Vector2(cv.x, cv.y)) < cv.z * 1.2:
			return false
	for sp in SPAWNS:
		var sv: Vector2 = sp
		if Vector2(x, z).distance_to(sv) < 10.0:
			return false
	return true


## May grass grow here? Everywhere except roads, river bed, water, gravel beaches, steep rock and high up (the meadow is allowed).
func grass_allowed(x: float, z: float) -> bool:
	if _site_blocked(x, z, -4.0):
		return false
	if absf(x) > HALF - 4.0 or absf(z) > HALF - 4.0:
		return false
	var h: float = height_at(x, z)
	if h > 78.0 or h < WATER_Y + 0.45:
		return false
	var ix: int = clampi(roundi((x + HALF) / STEP), 0, N - 1)
	var iz: int = clampi(roundi((z + HALF) / STEP), 0, N - 1)
	if _normal_at(ix, iz).y < 0.76:
		return false
	if _lake_e(x, z) < 1.15:
		return false
	var i: int = iz * N + ix
	if _road_w[i] > 0.02 or _riv_core[i] > 0.05 or _grav_w[i] > 0.05:
		return false
	return true
