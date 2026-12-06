extends Node
class_name WeatherController
## Weather system.
##
## Conditions: clear, normal rain, HEAVY rain, snow  (set_condition("clear" | "rain" | "heavy_rain" | "snow")).
##
##  * Sky / light: the sky fades to grey, the sun dims, haze appears (through DayNightCycle.set_weather_look).
##  * Rain: streaks follow the camera (one GPU particle system), splash rings appear where drops hit the ground, a rain
##    sound (two layers: light rain / heavy downpour). Under a roof the rain is sparse and quiet.
##  * Wind: ALWAYS on, even in clear weather. The strength changes all the time (slow noise + gusts). It drives the pitch and
##    volume of a generated wind sound (filtered noise whose brightness follows the wind) and the slant of
##    the rain. Read it with wind_strength().
##  * Wet ground (rain): the ground darkens and WATER PUDDLES appear on flat surfaces. The puddles are smooth, so the sky is
##    mirrored in them (fake reflection: the sky radiance map, no screen-space reflections = cheap) and rain ripples run over
##    them. Shader: world/surface_weather.gdshader.
##  * Snow: flakes drift down around the camera; a white layer slowly grows on every up-facing surface of the map (ground,
##    crates, platforms, tree branches) and melts / dries again when the weather changes. While the ground is covered,
##    walking leaves FOOTPRINTS that slowly fill up again.
##
## How the ground effects work: while the ground is wet or snowy, every MeshInstance3D under the "Map" node gets the same
## ShaderMaterial as `material_overlay`; it is removed again when the ground is dry. The amounts are global shader
## uniforms (project.godot [shader_globals]): weather_wet, weather_snow, weather_rain.
##
## API:  set_condition(id),  set_intensity(0..1),  set_wind(0..1) (-1 = automatic),  condition_list(),  wind_strength().

signal changed

const GS = preload("res://ui/GameSettings.gd")
const FpsMode = preload("res://world/maps/FpsMode.gd")   # the FPS team map: weather is always clear
const SURFACE_SHADER: Shader = preload("res://world/surface_weather.gdshader")

## id, Arabic title, sky grey (0..1), haze density, rain amount (0..1), snow amount (0..1), base wind (0..1).
const CONDITIONS: Array[Dictionary] = [
	{"id": "clear", "title": "صافٍ", "gray": 0.0, "fog": 0.0, "rain": 0.0, "snow": 0.0, "wind": 0.15},
	{"id": "rain", "title": "مطر عادي", "gray": 0.70, "fog": 0.011, "rain": 0.5, "snow": 0.0, "wind": 0.30},
	{"id": "heavy_rain", "title": "مطر قوي", "gray": 0.94, "fog": 0.024, "rain": 1.0, "snow": 0.0, "wind": 0.68},
	{"id": "snow", "title": "ثلج", "gray": 0.60, "fog": 0.016, "rain": 0.0, "snow": 1.0, "wind": 0.22},
]

const RAIN_AREA: float = 16.0        # half-size (m) of the square around the camera where rain is drawn
const RAIN_HEIGHT: float = 11.0      # drops start this high above the camera
const DROP_SPEED: float = 15.5       # steady fall speed (m/s)
const SNOW_HEIGHT: float = 9.0
const SNOW_AREA: float = 13.0
const SPLASH_POOL: int = 64
const SPLASH_LIFE: float = 0.42
const FOOT_POOL: int = 56

var condition: String = "clear"
var intensity: float = 1.0
## Effective wind right now (0..1, gusts included). Read-only for other scripts: use wind_strength().
var wind: float = 0.15

var _target: Dictionary = CONDITIONS[0]
var _wind_override: float = -1.0
var _time: float = 0.0
var _rain: float = 0.0               # current rain amount (0..1), fades toward the condition's value
var _snow: float = 0.0               # current snowfall amount
var _gray: float = 0.0
var _fog: float = 0.0
var _wind_base: float = 0.15
var _gust: float = 0.0
var _gust_noise: FastNoiseLite
var _wet: float = 0.0                # 0..1 how wet the ground is
var _snow_ground: float = 0.0        # 0..1 how deep the snow cover is
var _wet_sent: float = -1.0
var _snow_sent: float = -1.0
var _rain_sent: float = -1.0

var _covered: float = 0.0            # 0..1 smoothed "standing under a roof"
var _covered_target: float = 0.0
var _cover_timer: float = 0.0
var _slow_timer: float = 0.0
var _light_level: float = 1.0
var _env: Environment
var _fog_forced: bool = false
var _player: Node3D
var _map: Node

var _drops: GPUParticles3D
var _drop_mat: StandardMaterial3D
var _flakes: GPUParticles3D
var _flake_mat: StandardMaterial3D

var _rain_audio: AudioStreamPlayer
var _heavy_audio: AudioStreamPlayer
var _wind_audio: AudioStreamPlayer
var _wind_filter: AudioEffectLowPassFilter

var _splashes: Array[MeshInstance3D] = []
var _splash_mats: Array[StandardMaterial3D] = []
var _splash_age: PackedFloat32Array = PackedFloat32Array()
var _splash_next: int = 0
var _splash_budget: float = 0.0

var _surface_mat: ShaderMaterial
var _overlay_on: bool = false
var _overlay_timer: float = 0.0

var _foot_meshes: Array[MeshInstance3D] = []
var _foot_mats: Array[StandardMaterial3D] = []
var _foot_age: PackedFloat32Array = PackedFloat32Array()
var _foot_next: int = 0
var _step_dist: float = 0.0
var _foot_side: float = 1.0


func _ready() -> void:
	add_to_group("weather_controller")
	_declare_global(&"weather_wet")
	_declare_global(&"weather_snow")
	_declare_global(&"weather_rain")
	_gust_noise = FastNoiseLite.new()
	_gust_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_gust_noise.frequency = 0.10
	_gust_noise.fractal_octaves = 2
	_gust_noise.seed = randi()
	_time = randf() * 100.0
	_build_wind()
	_find_world()
	_wav_task = WorkerThreadPool.add_task(_gen_rain_wavs, false, "rain audio")


# ------------------------------------------------------------------ public API
func set_condition(id: String) -> void:
	for c in CONDITIONS:
		if c["id"] == id:
			condition = id
			_target = c
			_find_world()
			if float(c["rain"]) > 0.0:
				_build_rain()
			if float(c["snow"]) > 0.0:
				_build_snow()
			changed.emit()
			if is_inside_tree():
				get_tree().call_group("lan_net", "world_changed") # أونلاين: الطقس يتغيّر عند كل اللاعبين
			return


func set_intensity(v: float) -> void:
	intensity = clampf(v, 0.0, 1.0)
	changed.emit()
	if is_inside_tree():
		get_tree().call_group("lan_net", "world_changed")


## 0..1 sets the base wind by hand; a negative value gives control back to the weather (each condition has its own wind).
func set_wind(v: float) -> void:
	_wind_override = clampf(v, 0.0, 1.0) if v >= 0.0 else -1.0
	changed.emit()
	if is_inside_tree():
		get_tree().call_group("lan_net", "world_changed")


## Current wind strength 0..1 including gusts (for trees, particles, sounds ...).
func wind_strength() -> float:
	return wind


func condition_info() -> Dictionary:
	return _target


func condition_list() -> Array:
	return CONDITIONS.duplicate()


func is_raining() -> bool:
	return _rain > 0.04


func is_snowing() -> bool:
	return _snow > 0.04


func wetness() -> float:
	return _wet


func snow_cover() -> float:
	return _snow_ground


# ------------------------------------------------------------------ world lookups
func _declare_global(global_name: StringName) -> void:
	# RenderingServer.global_shader_parameter_get() is editor-only: look the declaration up in the project settings instead
	if not ProjectSettings.has_setting("shader_globals/" + String(global_name)):
		RenderingServer.global_shader_parameter_add(global_name, RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)


var _find_world_at := 0   # throttle: retry the lookups every 0.5s while something is still missing

func _find_world() -> void:
	if _env != null and _player != null and is_instance_valid(_player) and _map != null and is_instance_valid(_map):
		return
	var now: int = Time.get_ticks_msec()
	if now < _find_world_at:
		return
	_find_world_at = now + 500
	if _env == null:
		var we := GS.find_first(get_tree(), "WorldEnvironment") as WorldEnvironment
		if we != null:
			_env = we.environment
	if _player == null or not is_instance_valid(_player):
		var p: Array[Node] = get_tree().get_nodes_in_group("player")
		_player = p[0] as Node3D if not p.is_empty() else null
	if _map == null or not is_instance_valid(_map):
		var root: Node = get_parent()
		_map = root.get_node_or_null("Map") if root != null else null


func _camera() -> Camera3D:
	return get_viewport().get_camera_3d()


func _quality() -> int:
	return clampi(int(GS.get_value("mesh_detail")), 0, 3)


# ------------------------------------------------------------------ build: rain
func _build_rain() -> void:
	if _drops == null:
		_drops = GPUParticles3D.new()
		_drops.name = "RainDrops"
		_drops.local_coords = false
		_drops.lifetime = (RAIN_HEIGHT + 2.5) / DROP_SPEED
		_drops.preprocess = _drops.lifetime
		_drops.visibility_aabb = AABB(Vector3(-RAIN_AREA - 6.0, -RAIN_HEIGHT - 12.0, -RAIN_AREA - 6.0), Vector3((RAIN_AREA + 6.0) * 2.0, RAIN_HEIGHT + 18.0, (RAIN_AREA + 6.0) * 2.0))
		_drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_drops.draw_pass_1 = _make_drop_mesh()
		_drops.process_material = _make_drop_material()
		_drops.amount = [1000, 1600, 2400, 3400][_quality()]
		_drops.amount_ratio = 0.0
		_drops.emitting = true
		add_child(_drops)
	if _splashes.is_empty():
		_build_splashes()
	_try_rain_audio()   # the two 8-second rain loops are made on a worker thread (see _gen_rain_wavs): generating them here froze the game for ~80 ms (hundreds of ms on a phone)


## The rain sound is 2 x 176 000 samples made in a GDScript loop. It starts on a worker thread when the weather controller is ready, so the first rain
## does not hitch. _make_rain_loop() only touches local variables, which makes it safe off the main thread.
var _wav_task: int = -1
var _wav_mutex: Mutex = Mutex.new()
var _rain_wav: AudioStreamWAV
var _heavy_wav: AudioStreamWAV

func _gen_rain_wavs() -> void:
	var a: AudioStreamWAV = _make_rain_loop(0.62, 0.0016, 0.0, 11)
	var b: AudioStreamWAV = _make_rain_loop(0.40, 0.0050, 0.55, 23)
	_wav_mutex.lock()
	_rain_wav = a
	_heavy_wav = b
	_wav_mutex.unlock()


## Makes the two rain players as soon as their sound is ready (called when rain is built, then again from the slow tick until both exist).
func _try_rain_audio() -> void:
	if _rain_audio != null and _heavy_audio != null:
		return
	_wav_mutex.lock()
	var a: AudioStreamWAV = _rain_wav
	var b: AudioStreamWAV = _heavy_wav
	_wav_mutex.unlock()
	if a == null or b == null:
		return
	if _rain_audio == null:
		_rain_audio = _make_player("RainSound", a)
	if _heavy_audio == null:
		_heavy_audio = _make_player("HeavyRainSound", b)


func _exit_tree() -> void:
	if _wav_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_wav_task)
		_wav_task = -1


func _make_player(player_name: String, stream: AudioStream) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = player_name
	p.stream = stream
	p.volume_db = -80.0
	p.bus = "SFX" if AudioServer.get_bus_index("SFX") != -1 else "Master"
	add_child(p)
	return p


func _make_drop_mesh() -> Mesh:
	# A thin streak that fades at both ends. Two crossed quads (so it is visible from every side); the particle system turns
	# the mesh's Y axis along the drop's velocity (particle_flag_align_y), so slanted rain is drawn slanted.
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.35, 0.8, 1.0])
	grad.colors = PackedColorArray([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.0)])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_LINEAR
	tex.fill_from = Vector2(0.5, 0.0)
	tex.fill_to = Vector2(0.5, 1.0)
	tex.width = 8
	tex.height = 64
	_drop_mat = StandardMaterial3D.new()
	_drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_drop_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_drop_mat.albedo_texture = tex
	_drop_mat.albedo_color = Color(0.62, 0.68, 0.76, 0.30)
	var half_w: float = 0.007
	var half_h: float = 0.36
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(_drop_mat)
	for quad in range(2):
		var corners: Array[Vector3] = []
		if quad == 0:
			corners = [Vector3(-half_w, half_h, 0.0), Vector3(half_w, half_h, 0.0), Vector3(half_w, -half_h, 0.0), Vector3(-half_w, -half_h, 0.0)]
		else:
			corners = [Vector3(0.0, half_h, -half_w), Vector3(0.0, half_h, half_w), Vector3(0.0, -half_h, half_w), Vector3(0.0, -half_h, -half_w)]
		var uvs: Array[Vector2] = [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.BACK)
			st.set_uv(uvs[idx])
			st.add_vertex(corners[idx])
	return st.commit()


func _make_drop_material() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(RAIN_AREA, 0.4, RAIN_AREA)
	pm.direction = Vector3(0.2, -1.0, 0.06).normalized()
	pm.spread = 9.0 # every drop leaves at a slightly different angle: the rain is not a curtain of parallel lines
	pm.particle_flag_align_y = true
	pm.initial_velocity_min = DROP_SPEED * 0.82
	pm.initial_velocity_max = DROP_SPEED * 1.15
	pm.gravity = Vector3.ZERO # drops fall at a steady speed (terminal velocity), they do not accelerate
	pm.scale_min = 0.8
	pm.scale_max = 1.2
	return pm


func _build_splashes() -> void:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.55, 0.8, 1.0])
	grad.colors = PackedColorArray([Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.0)])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64
	var plane := PlaneMesh.new() # faces up
	plane.size = Vector2(1.0, 1.0)
	for i in range(SPLASH_POOL):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_texture = tex
		m.albedo_color = Color(0.86, 0.92, 1.0, 0.0)
		m.render_priority = 12 # always drawn after the wet-ground overlay
		var mi := MeshInstance3D.new()
		mi.mesh = plane
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		mi.top_level = true
		add_child(mi)
		_splashes.append(mi)
		_splash_mats.append(m)
		_splash_age.append(SPLASH_LIFE)


# ------------------------------------------------------------------ build: snow
func _build_snow() -> void:
	if _flakes == null:
		_flakes = GPUParticles3D.new()
		_flakes.name = "SnowFlakes"
		_flakes.local_coords = false
		_flakes.lifetime = 5.0   # flakes fall ~2.8 m/s: 5 s is enough to cross the whole column, none lingers
		_flakes.preprocess = _flakes.lifetime
		_flakes.visibility_aabb = AABB(Vector3(-SNOW_AREA - 4.0, -14.0, -SNOW_AREA - 4.0), Vector3((SNOW_AREA + 4.0) * 2.0, SNOW_HEIGHT + 20.0, (SNOW_AREA + 4.0) * 2.0))
		_flakes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_flakes.draw_pass_1 = _make_flake_mesh()
		_flakes.process_material = _make_flake_material()
		_flakes.amount = [1500, 2400, 3400, 4600][_quality()]
		_flakes.amount_ratio = 0.0
		_flakes.emitting = true
		add_child(_flakes)
	if _foot_meshes.is_empty():
		_build_footprints()


func _make_flake_mesh() -> Mesh:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	grad.colors = PackedColorArray([Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.8), Color(1, 1, 1, 0.0)])
	grad.interpolation_color_space = Gradient.GRADIENT_COLOR_SPACE_SRGB
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 32
	tex.height = 32
	_flake_mat = StandardMaterial3D.new()
	_flake_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flake_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_flake_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_flake_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_flake_mat.billboard_keep_scale = true
	_flake_mat.vertex_color_use_as_albedo = true
	_flake_mat.disable_receive_shadows = true
	_flake_mat.fixed_size = false
	_flake_mat.albedo_texture = tex
	_flake_mat.albedo_color = Color(1, 1, 1, 0.95)
	var q := QuadMesh.new()
	q.size = Vector2(0.12, 0.12)
	q.material = _flake_mat
	return q


func _make_flake_material() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	# flakes are born all over the column around the camera (not only at the top), so snowfall is there from the first seconds
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(SNOW_AREA, (SNOW_HEIGHT + 2.0) * 0.5, SNOW_AREA)
	pm.direction = Vector3(0.05, -1.0, 0.0)
	pm.spread = 14.0
	pm.initial_velocity_min = 2.3
	pm.initial_velocity_max = 3.3   # clearly FALLING (was 0.8-1.7 + strong swirl = flakes hung in the air)
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.45
	pm.scale_max = 1.7
	# the swirl: flakes drift left / right / back and forth instead of falling in straight lines
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.0
	pm.turbulence_noise_scale = 2.0
	pm.turbulence_noise_speed = Vector3(0.0, 0.25, 0.0)
	pm.turbulence_influence_min = 0.02
	pm.turbulence_influence_max = 0.05
	# fade in at birth and out at the end of life: flakes never pop in or out of the air
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.08, 0.85, 1.0])
	fade.colors = PackedColorArray([Color(1, 1, 1, 0.0), Color(1, 1, 1, 1.0), Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.0)])
	var fade_tex := GradientTexture1D.new()
	fade_tex.gradient = fade
	pm.color_ramp = fade_tex
	return pm


# ------------------------------------------------------------------ build: footprints
func _build_footprints() -> void:
	var tex: ImageTexture = _make_footprint_texture()
	var plane := PlaneMesh.new()
	plane.size = Vector2(0.15, 0.32)
	for i in range(FOOT_POOL):
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_texture = tex
		m.albedo_color = Color(1, 1, 1, 0.0)
		m.roughness = 1.0
		m.render_priority = 10 # after the snow overlay (-10), so the print is never hidden by the snow layer
		var mi := MeshInstance3D.new()
		mi.mesh = plane
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		mi.top_level = true
		add_child(mi)
		_foot_meshes.append(mi)
		_foot_mats.append(m)
		_foot_age.append(1.0e6)


## A shoe sole (toe at the top of the image, heel at the bottom): ball + toes, a narrow arch, a heel.
func _make_footprint_texture() -> ImageTexture:
	var w: int = 32
	var h: int = 64
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		for x in range(w):
			var p := Vector2((float(x) + 0.5) / float(w), (float(y) + 0.5) / float(h))
			var d1: float = ((p - Vector2(0.50, 0.27)) / Vector2(0.40, 0.25)).length()
			var d2: float = ((p - Vector2(0.50, 0.55)) / Vector2(0.20, 0.15)).length()
			var d3: float = ((p - Vector2(0.50, 0.82)) / Vector2(0.28, 0.15)).length()
			var d: float = minf(d1, minf(d2, d3))
			var a: float = 1.0 - smoothstep(0.78, 1.0, d)
			# a few tread lines
			var tread: float = 0.86 + 0.14 * sin(float(y) * 0.9)
			img.set_pixel(x, y, Color(0.50, 0.58, 0.72, a * 0.9 * tread))
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------------ build: sounds
func _build_wind() -> void:
	# Real wind = noise whose brightness AND volume rise together with the wind speed. A dedicated bus with a low-pass filter
	# gives that: its cutoff follows the wind (dull rumble in a breeze, rushing hiss in a gust). No pitch shifting.
	var bus_index: int = AudioServer.get_bus_index("Weather")
	if bus_index == -1:
		AudioServer.add_bus()
		bus_index = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus_index, "Weather")
		if AudioServer.get_bus_index("SFX") != -1:
			AudioServer.set_bus_send(bus_index, "SFX")
		_wind_filter = AudioEffectLowPassFilter.new()
		_wind_filter.cutoff_hz = 400.0
		AudioServer.add_bus_effect(bus_index, _wind_filter)
	else:
		for i in range(AudioServer.get_bus_effect_count(bus_index)):
			var fx := AudioServer.get_bus_effect(bus_index, i) as AudioEffectLowPassFilter
			if fx != null:
				_wind_filter = fx
	_wind_audio = _make_player("WindSound", _make_wind_loop())
	_wind_audio.bus = "Weather"
	_wind_audio.play()


## 3 s of soft, slightly pink noise (two low-pass stages mixed with a little white), looped without a click.
func _make_wind_loop() -> AudioStreamWAV:
	var rate: int = 16000
	var n: int = rate * 3
	var fade: int = 2400
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var raw := PackedFloat32Array()
	raw.resize(n + fade)
	var l1: float = 0.0
	var l2: float = 0.0
	var peak: float = 0.0001
	for i in range(n + fade):
		var white: float = rng.randf_range(-1.0, 1.0)
		l1 = lerpf(l1, white, 0.35)
		l2 = lerpf(l2, white, 0.04)
		var v: float = l1 * 0.55 + l2 * 2.2 + white * 0.12
		raw[i] = v
		peak = maxf(peak, absf(v))
	var gain: float = 0.9 / peak
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in range(n):
		var v: float = raw[i]
		if i < fade:
			var t: float = float(i) / float(fade)
			v = raw[i] * sin(t * PI * 0.5) + raw[i + n] * cos(t * PI * 0.5)
		bytes.encode_s16(i * 2, int(clampf(v * gain, -1.0, 1.0) * 26000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = bytes
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	return wav


## Rain: filtered noise with a few "ticks", looped without a click.  smooth: lower = brighter hiss,  tick_rate: drop
## impacts,  roar: low rumble of a downpour (0 = none).
func _make_rain_loop(smooth: float, tick_rate: float, roar: float, seed_value: int) -> AudioStreamWAV:
	var rate: int = 22050
	var n: int = rate * 8      # long loop: no audible repetition
	var fade: int = rate       # 1 s equal-power cross-fade at the loop point (no volume dip, no cut)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var raw := PackedFloat32Array()
	raw.resize(n + fade)
	var last: float = 0.0
	var deep: float = 0.0
	var tick: float = 0.0
	for i in range(n + fade):
		var white: float = rng.randf_range(-1.0, 1.0)
		last = lerpf(white, last, smooth)
		deep = lerpf(white, deep, 0.97)
		if rng.randf() < tick_rate:
			tick = rng.randf_range(0.5, 1.0)
		tick *= 0.9
		raw[i] = clampf(last * 0.55 + deep * roar * 3.0 + tick * rng.randf_range(-0.5, 0.5), -1.0, 1.0)
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in range(n):
		var v: float = raw[i]
		if i < fade: # cross-fade the start with the samples that follow the end, so the loop point is seamless
			var t: float = float(i) / float(fade)
			v = raw[i] * sin(t * PI * 0.5) + raw[i + n] * cos(t * PI * 0.5)
		bytes.encode_s16(i * 2, int(v * 24000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = bytes
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	return wav


# ------------------------------------------------------------------ per frame
var _look_timer: float = 0.0
var _audio_timer: float = 0.0


func _process(delta: float) -> void:
	# FPS team map only: the weather is always clear (the phone / LAN sync cannot change it there)
	if FpsMode.active and condition != "clear":
		set_condition("clear")
	_time += delta
	_find_world()
	var cam: Camera3D = _camera()

	# ---- everything fades toward the current condition (about 5 s)
	var step: float = delta / 5.0
	var k_int: float = 0.5 + 0.5 * intensity
	var rain_t: float = float(_target["rain"]) * k_int if float(_target["rain"]) > 0.0 else 0.0
	var snow_t: float = float(_target["snow"]) * k_int if float(_target["snow"]) > 0.0 else 0.0
	_rain = move_toward(_rain, rain_t, step)
	_snow = move_toward(_snow, snow_t, step)
	_gray = move_toward(_gray, float(_target["gray"]), step)
	_fog = move_toward(_fog, float(_target["fog"]), delta * 0.006)
	var base_wind: float = _wind_override if _wind_override >= 0.0 else float(_target["wind"])
	_wind_base = move_toward(_wind_base, base_wind, delta / 4.0)

	_update_wind(delta)
	_update_ground(delta)
	_look_timer -= delta
	if _look_timer <= 0.0:
		_look_timer = 0.05 # the weather fades over ~5 s: 20 updates a second are invisible steps
		_update_look()

	_slow_timer -= delta
	if _slow_timer <= 0.0:
		_slow_timer = 0.25
		_update_slow()
	_update_cover(delta)

	if _drops != null:
		if cam != null:
			_drops.global_position = cam.global_position + Vector3(0.0, RAIN_HEIGHT, 0.0)
		var open: float = 1.0 - 0.9 * _covered
		_drops.amount_ratio = clampf(_rain * open, 0.0, 1.0)
		_drops.visible = _rain > 0.01
	if _flakes != null:
		if cam != null:
			_flakes.global_position = cam.global_position + Vector3(0.0, (SNOW_HEIGHT - 2.0) * 0.5, 0.0) # the column spans 2 m below the camera to SNOW_HEIGHT above
		_flakes.amount_ratio = clampf(_snow * (1.0 - 0.9 * _covered), 0.0, 1.0)
		_flakes.visible = _snow > 0.01

	_audio_timer -= delta
	if _audio_timer <= 0.0:
		_audio_timer = 0.05
		_update_audio()
	_update_splashes(delta)
	_update_footprints(delta)


## Wind = slowly changing base + gusts (smooth noise; the strong gusts are rarer and sharper).
func _update_wind(delta: float) -> void:
	var n: float = _gust_noise.get_noise_1d(_time)               # about -0.7 .. 0.7
	var g: float = smoothstep(-0.45, 0.60, n)
	_gust = lerpf(_gust, g, 1.0 - exp(-3.0 * delta))
	wind = clampf(_wind_base + _gust * 0.38 + pow(_gust, 3.0) * 0.24, 0.0, 1.0)


## Wet ground and snow cover: they build up slowly while it rains / snows and fade slowly afterwards.
func _update_ground(delta: float) -> void:
	if _rain > 0.04:
		var wet_target: float = clampf(0.45 + _rain * 0.55, 0.0, 1.0)
		_wet = move_toward(_wet, wet_target, delta / lerpf(40.0, 14.0, _rain))
	else:
		_wet = move_toward(_wet, 0.0, delta / (12.0 if _snow > 0.04 else 480.0)) # puddles stay for minutes (about 8) and shrink slowly; snow covers them fast
	if _snow > 0.12:
		_snow_ground = move_toward(_snow_ground, clampf(0.35 + _snow * 0.65, 0.0, 1.0), delta / 45.0) # builds up slowly while flakes are really falling
	else:
		_snow_ground = move_toward(_snow_ground, 0.0, delta / (18.0 if _rain > 0.04 else 120.0)) # melts; faster under rain

	if absf(_wet - _wet_sent) > 0.002:
		_wet_sent = _wet
		RenderingServer.global_shader_parameter_set(&"weather_wet", _wet)
	if absf(_snow_ground - _snow_sent) > 0.002:
		_snow_sent = _snow_ground
		RenderingServer.global_shader_parameter_set(&"weather_snow", _snow_ground)
	if absf(_rain - _rain_sent) > 0.002:
		_rain_sent = _rain
		RenderingServer.global_shader_parameter_set(&"weather_rain", _rain)

	var need: bool = _wet > 0.01 or _snow_ground > 0.01
	if need:
		_overlay_timer -= delta
		if not _overlay_on or _overlay_timer <= 0.0:
			_overlay_timer = 0.5 # follows the camera (near meshes get the overlay) and picks up new crates / blocks
			_overlay_on = true
			_set_overlays(true)
	elif _overlay_on:
		_overlay_on = false
		_set_overlays(false)


## Puts the weather material on the meshes of the map that are near the camera (or takes it off again).
## A material_overlay is a second draw pass per mesh, so the far meshes (small on screen, mostly hidden by distance) skip it:
## it is applied inside OVERLAY_NEAR metres of the camera and removed again beyond OVERLAY_FAR (hysteresis: no flicker).
const OVERLAY_NEAR: float = 150.0
const OVERLAY_FAR: float = 185.0
var _ovl_list: Array = []
var _ovl_list_age: float = 999.0


func _set_overlays(on: bool) -> void:
	if _map == null or not is_instance_valid(_map):
		return
	if on and _surface_mat == null:
		var shader := Shader.new()
		shader.code = SURFACE_SHADER.code # built from source after the global uniforms are declared
		_surface_mat = ShaderMaterial.new()
		_surface_mat.shader = shader
		_surface_mat.render_priority = -10
	# the list of candidates (every mesh of the map, MultiMesh props too, and the group "snow_receiver") is rebuilt every 10 s only
	var now: float = Time.get_ticks_msec() * 0.001
	if not on or now - _ovl_list_age > 10.0 or _ovl_list.is_empty():
		_ovl_list_age = now
		_ovl_list = _map.find_children("*", "MeshInstance3D", true, false)
		_ovl_list.append_array(_map.find_children("*", "MultiMeshInstance3D", true, false))
		for extra in get_tree().get_nodes_in_group("snow_receiver"):
			if extra is GeometryInstance3D:
				_ovl_list.append(extra)
	var cam: Camera3D = get_viewport().get_camera_3d()
	var cam_pos: Vector3 = cam.global_position if cam != null else Vector3.ZERO
	for node in _ovl_list:
		if not is_instance_valid(node):
			continue
		var gi := node as GeometryInstance3D
		if gi == null:
			continue
		if gi is MeshInstance3D and (gi as MeshInstance3D).mesh == null:
			continue
		if gi.has_meta("no_weather_overlay"):
			continue # the sea (world/MapBuilder.gd) is not ground: no puddles / snow on it
		if on:
			var box: AABB = gi.global_transform * gi.get_aabb()
			var has: bool = gi.material_overlay == _surface_mat
			if cam == null or box.grow(OVERLAY_NEAR).has_point(cam_pos):
				if gi.material_overlay == null:
					gi.material_overlay = _surface_mat
			elif has and not box.grow(OVERLAY_FAR).has_point(cam_pos):
				gi.material_overlay = null
		elif gi.material_overlay == _surface_mat:
			gi.material_overlay = null


## Grey sky, dimmer sun and haze, all scaled by how far the weather has faded in.
func _update_look() -> void:
	var dn: Node = get_tree().get_first_node_in_group("day_night")
	if dn != null and dn.has_method("set_weather_look"):
		dn.call("set_weather_look", _gray, 0.0, _fog)
	# the haze only shows when fog is on: bad weather turns it on by itself and gives control back to the settings afterwards
	if _env != null:
		if _fog > 0.001:
			_env.fog_enabled = true
			_fog_forced = true
		elif _fog_forced:
			_env.fog_enabled = bool(GS.get_value("fog"))
			_fog_forced = false


## 4 times a second: things that do not need to be exact every frame.
func _update_slow() -> void:
	var dn: Node = get_tree().get_first_node_in_group("day_night")
	_light_level = 1.0
	if dn != null and dn.has_method("sun_direction"):
		var sy: float = (dn.call("sun_direction") as Vector3).y
		_light_level = lerpf(0.30, 1.0, smoothstep(-0.12, 0.30, sy))
	if _drops != null and (_rain_audio == null or _heavy_audio == null):
		_try_rain_audio()
	if _drops != null:
		var pm := _drops.process_material as ParticleProcessMaterial
		if pm != null:
			# the wind (gusts included) slants the rain; a downpour has longer, thicker streaks
			var sway: float = _gust_noise.get_noise_1d(_time * 0.6 + 40.0) # slow change of the angle
			pm.direction = Vector3(0.16 + wind * 0.50 + sway * 0.14, -1.0, 0.05 + wind * 0.16 + sway * 0.08).normalized()
			pm.spread = lerpf(7.0, 12.0, wind)
			pm.scale_min = lerpf(0.8, 1.05, _rain)
			pm.scale_max = lerpf(1.2, 1.55, _rain)
		_drop_mat.albedo_color = Color(0.60 * _light_level, 0.66 * _light_level, 0.74 * _light_level, lerpf(0.20, 0.34, _rain))
	if _flakes != null:
		var fm := _flakes.process_material as ParticleProcessMaterial
		if fm != null:
			fm.direction = Vector3(0.05 + wind * 0.55, -1.0, wind * 0.2).normalized()
		_flake_mat.albedo_color = Color(_light_level, _light_level, minf(_light_level * 1.04, 1.0), 0.95)


## Is something solid above the player's head? (a roof, a tower, a tree trunk ...)
func _update_cover(delta: float) -> void:
	_cover_timer -= delta
	if _cover_timer <= 0.0 and _player != null and is_instance_valid(_player):
		_cover_timer = 0.25
		var from: Vector3 = _player.global_position + Vector3(0.0, 1.7, 0.0)
		var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0.0, 9.0, 0.0))
		if _player is CollisionObject3D:
			q.exclude = [(_player as CollisionObject3D).get_rid()]
		var hit: Dictionary = _player.get_world_3d().direct_space_state.intersect_ray(q)
		_covered_target = 1.0 if not hit.is_empty() else 0.0
	_covered = lerpf(_covered, _covered_target, 1.0 - exp(-4.0 * delta))


func _update_audio() -> void:
	var gate: float = 1.0 - 0.6 * _covered
	# ---- rain: light rain layer + downpour layer, cross-faded by the rain amount
	var light_lvl: float = clampf(_rain * 2.0, 0.0, 1.0) * (1.0 - smoothstep(0.5, 1.0, _rain) * 0.75)
	var heavy_lvl: float = smoothstep(0.45, 1.0, _rain)
	_set_volume(_rain_audio, light_lvl * 0.5 * gate)
	_set_volume(_heavy_audio, heavy_lvl * 0.8 * gate)
	# ---- wind: always there. Louder AND brighter the stronger it blows (low-pass cutoff on the "Weather" bus).
	var wgate: float = 1.0 - 0.45 * _covered
	var w: float = wind
	_set_volume(_wind_audio, (0.010 + 0.17 * w * w + 0.025 * _gust) * 0.55 * wgate)
	if _wind_filter != null:
		_wind_filter.cutoff_hz = lerpf(220.0, 1300.0, clampf(w * 1.1, 0.0, 1.0) * (1.0 - 0.5 * _covered))


func _set_volume(p: AudioStreamPlayer, level: float) -> void:
	if p == null:
		return
	if level < 0.002:
		if p.playing and p != _wind_audio:
			p.stop()
		p.volume_db = -80.0
		return
	p.volume_db = linear_to_db(clampf(level, 0.002, 1.0))
	if not p.playing:
		p.play()


func _update_splashes(delta: float) -> void:
	if _splashes.is_empty():
		return
	# age and fade the rings that are alive
	for i in range(SPLASH_POOL):
		if _splash_age[i] >= SPLASH_LIFE:
			continue
		_splash_age[i] += delta
		var t: float = clampf(_splash_age[i] / SPLASH_LIFE, 0.0, 1.0)
		var mi: MeshInstance3D = _splashes[i]
		if t >= 1.0:
			mi.visible = false
			continue
		var size: float = lerpf(0.10, 0.46, sqrt(t))
		mi.scale = Vector3(size, 1.0, size)
		_splash_mats[i].albedo_color.a = (1.0 - t) * 0.5 * _light_level
	if _rain < 0.04 or _player == null or not is_instance_valid(_player):
		return
	# new rings: random spots on the ground around the player, found with a ray
	_splash_budget += delta * (10.0 + 70.0 * _rain) * (1.0 - 0.85 * _covered)
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	var excluded: Array[RID] = []
	if _player is CollisionObject3D:
		excluded.append((_player as CollisionObject3D).get_rid())
	var guard: int = 0
	while _splash_budget >= 1.0 and guard < 8:
		_splash_budget -= 1.0
		guard += 1
		var a: float = randf() * TAU
		var r: float = sqrt(randf()) * 11.0
		var base: Vector3 = _player.global_position + Vector3(cos(a) * r, 0.0, sin(a) * r)
		var q := PhysicsRayQueryParameters3D.create(base + Vector3(0.0, 4.0, 0.0), base + Vector3(0.0, -7.0, 0.0))
		q.exclude = excluded
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			continue
		var normal: Vector3 = hit["normal"]
		if normal.y < 0.6:
			continue # only roughly flat surfaces get rings
		var idx: int = _splash_next
		_splash_next = (_splash_next + 1) % SPLASH_POOL
		var mi: MeshInstance3D = _splashes[idx]
		mi.global_position = (hit["position"] as Vector3) + Vector3(0.0, 0.02, 0.0)
		mi.scale = Vector3(0.1, 1.0, 0.1)
		mi.visible = true
		_splash_age[idx] = 0.0


## Footprints in the snow: one print every stride while the player walks on snow-covered ground. They fade as new snow
## falls / the snow melts. Placed on whatever surface is under the foot (ground, crate, platform), tilted to its slope.
func _update_footprints(delta: float) -> void:
	if _foot_meshes.is_empty():
		return
	# age / fade the existing prints
	var fade_time: float = 150.0 if _snow < 0.04 else 70.0 # heavy snowfall fills them up faster
	var snow_k: float = smoothstep(0.08, 0.35, _snow_ground)
	for i in range(FOOT_POOL):
		var mi: MeshInstance3D = _foot_meshes[i]
		if not mi.visible:
			continue
		_foot_age[i] += delta
		var t: float = _foot_age[i] / fade_time
		if t >= 1.0 or snow_k <= 0.01:
			mi.visible = false
			continue
		_foot_mats[i].albedo_color.a = (1.0 - t * t) * snow_k
	# new prints
	var body := _player as CharacterBody3D
	if body == null or _snow_ground < 0.2 or not body.is_on_floor():
		_step_dist = 0.0
		return
	var speed: float = Vector2(body.velocity.x, body.velocity.z).length()
	if speed < 0.4:
		return
	_step_dist += speed * delta
	var stride: float = clampf(speed * 0.28, 0.5, 1.5)
	if _step_dist < stride:
		return
	_step_dist = 0.0
	_foot_side = -_foot_side
	var dir: Vector3 = Vector3(body.velocity.x, 0.0, body.velocity.z).normalized()
	var right: Vector3 = dir.cross(Vector3.UP).normalized()
	var from: Vector3 = body.global_position + right * (_foot_side * 0.11) + Vector3(0.0, 0.6, 0.0)
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3(0.0, -1.4, 0.0))
	q.exclude = [body.get_rid()]
	var hit: Dictionary = body.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return
	var normal: Vector3 = hit["normal"]
	if normal.y < 0.7:
		return
	var idx: int = _foot_next
	_foot_next = (_foot_next + 1) % FOOT_POOL
	var mi: MeshInstance3D = _foot_meshes[idx]
	var up_push: float = 0.012 + 0.035 * _snow_ground # just above the snow layer (see surface_weather.gdshader)
	var pos: Vector3 = (hit["position"] as Vector3) + normal * up_push
	var foot_basis: Basis = Basis.looking_at(dir, normal) * Basis.from_scale(Vector3(_foot_side, 1.0, 1.0)) # the right foot is the mirror image
	mi.global_transform = Transform3D(foot_basis, pos)
	mi.visible = true
	_foot_age[idx] = 0.0
	_foot_mats[idx].albedo_color = Color(_light_level, _light_level, _light_level, 0.0)
