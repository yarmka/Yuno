extends Node3D
## Nature sound of the Mountain Forest map. Short seamless mono OGG loops (assets/forest/Env/audio, 0.6 MB in all):
##   wind      2D, follows the weather wind and gets louder up on the mountains (wind.ogg, + wind2.ogg in strong wind)
##   birds     4 emitters that keep hopping to a random forest spot 14-48 m around the camera, high up in the trees, each for 9-18 s
##             (birds1 / birds2 / birds_wind loops, random start + pitch). Daytime only: quiet at night, in rain and high on the mountains
##   river     3 emitters that slide along the river next to the camera (river.ogg / stream.ogg), heard from about 90 m
##   lake      1 emitter on the lake shore nearest to the camera: soft lapping water (stream.ogg, lower and slower), heard from about 70 m
##   gusts     the wind loops swell and fade slowly like real gusts (just a volume curve: no extra cost)
## Only created for the real map (not the menu preview). Created by MountainForest.gd.

const GameSfx = preload("res://audio/GameSfx.gd")
const DIR: String = "res://assets/forest/Env/audio/"
const BIRD_POOL: int = 4
const BIRD_NAMES: Array[String] = ["birds1", "birds2", "birds_wind"]
const RIVER_NAMES: Array[String] = ["river", "stream", "river"]
const RIVER_HEARD: float = 95.0   # m: nearer than this to the river = the river is heard

var map: Node3D

var _rng := RandomNumberGenerator.new()
var _wind: AudioStreamPlayer
var _wind2: AudioStreamPlayer
var _birds: Array = []    # {"p": AudioStreamPlayer3D, "on": bool, "t": float, "life": float, "db": float, "cool": float}
var _rivers: Array = []   # {"p": AudioStreamPlayer3D, "off": int (samples along the river from the nearest point), "on": bool}
var _streams: Dictionary = {}
var _wc: Node
var _day: Node
var _tick: float = 0.0
var _bird_k: float = 1.0
var _river_pts := PackedVector2Array()
var _river_y := PackedFloat32Array()
var _lake: AudioStreamPlayer3D          # lake shore lapping
var _lake_on: bool = false
var _lake_c := Vector2.ZERO
var _lake_r := Vector2.ONE
var _gust_t: float = 0.0
var _valid: Array[int] = []   # river samples that really carry water (not the spring, not inside the lake)


func _ready() -> void:
	_rng.randomize()
	if map == null:
		set_process(false)
		return
	_wc = get_tree().root.find_child("WeatherController", true, false)
	_day = get_tree().root.find_child("DayNightCycle", true, false)
	_river_pts = map.get("_river_pts")
	_river_y = map.get("_river_y")
	var rs: PackedFloat32Array = map.get("_river_s")
	for i in range(_river_pts.size()):
		var p: Vector2 = _river_pts[i]
		if i < rs.size() and rs[i] >= 18.0 and float(map.call("_lake_e", p.x, p.y)) >= 0.86:
			_valid.append(i)
	var consts: Dictionary = (map.get_script() as Script).get_script_constant_map()
	_lake_c = consts.get("LAKE_C", Vector2.ZERO)
	_lake_r = consts.get("LAKE_R", Vector2.ONE)
	_lake = _make_3d(8.0, 70.0)
	_lake.volume_db = -80.0
	_lake.pitch_scale = 0.78
	_lake.stream = _load("stream")
	_wind = _make_2d("wind")
	_wind2 = _make_2d("wind2")
	for i in range(BIRD_POOL):
		var p3: AudioStreamPlayer3D = _make_3d(14.0, 70.0)
		_birds.append({"p": p3, "on": false, "t": 0.0, "life": 10.0, "db": -8.0, "cool": _rng.randf_range(0.0, 6.0)})
	for i in range(RIVER_NAMES.size()):
		var p4: AudioStreamPlayer3D = _make_3d(9.0, 90.0)
		p4.volume_db = -80.0
		p4.stream = _load(RIVER_NAMES[i])
		_rivers.append({"p": p4, "off": [0, 10, -10][i], "on": false})


func _load(snd: String) -> AudioStream:
	if _streams.has(snd):
		return _streams[snd]
	var s := load(DIR + snd + ".ogg") as AudioStreamOggVorbis
	if s == null:
		push_warning("ForestAmbience: missing " + snd + ".ogg")
	else:
		s.loop = true
	_streams[snd] = s
	return s


func _make_2d(snd: String) -> AudioStreamPlayer:
	var s: AudioStream = _load(snd)
	if s == null:
		return null
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = GameSfx.bus_name()
	p.volume_db = -80.0
	add_child(p)
	p.play(_rng.randf() * s.get_length())
	return p


func _make_3d(unit: float, max_d: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.bus = GameSfx.bus_name()
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.unit_size = unit
	p.max_distance = max_d
	add_child(p)
	return p


func _process(delta: float) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	# bird fade in / out every frame (cheap)
	for e in _birds:
		var d: Dictionary = e
		if not bool(d["on"]):
			continue
		d["t"] = float(d["t"]) + delta
		var life: float = float(d["life"])
		var k: float = clampf(minf(float(d["t"]) / 1.5, (life - float(d["t"])) / 1.5), 0.0, 1.0)
		var p: AudioStreamPlayer3D = d["p"]
		p.volume_db = float(d["db"]) + linear_to_db(maxf(k * _bird_k, 0.0001))
		if float(d["t"]) >= life:
			p.stop()
			d["on"] = false
	# river emitters glide along the river
	for e in _rivers:
		var r: Dictionary = e
		if bool(r["on"]):
			var rp: AudioStreamPlayer3D = r["p"]
			if r.has("target"):
				rp.global_position = rp.global_position.move_toward(r["target"], 60.0 * delta)
	if _lake_on and _lake != null:
		var lt: Vector3 = _lake.get_meta("target", _lake.global_position)
		_lake.global_position = _lake.global_position.move_toward(lt, 40.0 * delta)
	_tick += delta
	if _tick >= 0.5:
		_slow(_tick, cam.global_position)
		_tick = 0.0


func _slow(dt: float, cp: Vector3) -> void:
	var w: float = 0.15
	var raining: bool = false
	if _wc != null:
		if _wc.has_method("wind_strength"):
			w = float(_wc.call("wind_strength"))
		if _wc.has_method("is_raining"):
			raining = bool(_wc.call("is_raining"))
	# wind: weather + height
	var hf: float = clampf((cp.y - 20.0) / 80.0, 0.0, 1.0)
	_gust_t += dt
	var gust: float = 0.5 + 0.5 * sin(_gust_t * 0.37) * sin(_gust_t * 0.11 + 1.3)   # slow gusts: swell and fade
	var wl: float = clampf(w * 0.8 + hf * 0.4 + (gust - 0.5) * 0.30 * (0.3 + w), 0.0, 1.0)
	if _wind != null:
		_wind.volume_db = lerpf(_wind.volume_db, lerpf(-34.0, -15.0, wl), 0.3)
	if _wind2 != null:
		_wind2.volume_db = lerpf(_wind2.volume_db, lerpf(-80.0, -19.0, smoothstep(0.45, 0.9, wl)), 0.3)
	# birds: day only, quiet in rain and high up
	var hours: float = 12.0
	if _day != null:
		hours = float(_day.get("hours"))
	var day_k: float = smoothstep(4.8, 6.5, hours) * (1.0 - smoothstep(19.0, 21.0, hours))
	var target: float = day_k * (0.2 if raining else 1.0) * (1.0 - smoothstep(60.0, 110.0, cp.y) * 0.7)
	_bird_k = lerpf(_bird_k, target, 0.25)
	for e in _birds:
		var d: Dictionary = e
		if bool(d["on"]):
			continue
		d["cool"] = float(d["cool"]) - dt
		if float(d["cool"]) > 0.0 or _bird_k < 0.05:
			continue
		_spawn_bird(d, cp)
	_update_river(cp)
	_update_lake(cp)


## Lapping water on the lake shore nearest to the camera (or right at the camera when swimming).
func _update_lake(cp: Vector3) -> void:
	if _lake == null or _lake.stream == null:
		return
	var v: Vector2 = (Vector2(cp.x, cp.z) - _lake_c) / _lake_r
	var shore: Vector2
	if v.length() < 1.0:
		shore = Vector2(cp.x, cp.z)
	else:
		shore = _lake_c + (v / v.length()) * _lake_r
	var d: float = Vector2(cp.x, cp.z).distance_to(shore)
	if d > 78.0:
		if _lake_on:
			_lake.stop()
			_lake_on = false
		return
	var tgt := Vector3(shore.x, 0.3, shore.y)
	_lake.set_meta("target", tgt)
	_lake.volume_db = lerpf(_lake.volume_db, lerpf(-9.0, -22.0, smoothstep(5.0, 70.0, d)), 0.4)
	if not _lake_on:
		_lake.global_position = tgt
		_lake.volume_db = -22.0
		_lake.play(_rng.randf() * _lake.stream.get_length())
		_lake_on = true


func _spawn_bird(d: Dictionary, cp: Vector3) -> void:
	for attempt in range(8):
		var ang: float = _rng.randf() * TAU
		var dist: float = _rng.randf_range(14.0, 48.0)
		var x: float = cp.x + cos(ang) * dist
		var z: float = cp.z + sin(ang) * dist
		if not bool(map.call("tree_allowed", x, z)):
			continue
		var y: float = float(map.call("height_at", x, z)) + _rng.randf_range(5.0, 11.0)
		var snd: String = BIRD_NAMES[_rng.randi() % BIRD_NAMES.size()]
		var s: AudioStream = _load(snd)
		if s == null:
			break
		var p: AudioStreamPlayer3D = d["p"]
		p.stream = s
		p.global_position = Vector3(x, y, z)
		p.pitch_scale = _rng.randf_range(0.94, 1.06)
		d["db"] = _rng.randf_range(-11.0, -5.0)
		d["life"] = _rng.randf_range(9.0, 18.0)
		d["t"] = 0.0
		d["on"] = true
		d["cool"] = _rng.randf_range(2.0, 7.0)
		p.volume_db = -80.0
		p.play(_rng.randf() * s.get_length())
		return
	d["cool"] = 2.0   # no forest spot found: try again soon


func _update_river(cp: Vector3) -> void:
	if _valid.is_empty():
		return
	var best: int = -1
	var best_d: float = 1.0e12
	var c2 := Vector2(cp.x, cp.z)
	for i in _valid:
		var dd: float = c2.distance_squared_to(_river_pts[i])
		if dd < best_d:
			best_d = dd
			best = i
	var near: bool = best >= 0 and sqrt(best_d) < RIVER_HEARD + 15.0
	for e in _rivers:
		var r: Dictionary = e
		var p: AudioStreamPlayer3D = r["p"]
		if not near:
			if bool(r["on"]):
				p.stop()
				r["on"] = false
			continue
		var i2: int = clampi(best + int(r["off"]), 0, _river_pts.size() - 1)
		if not _valid.has(i2):
			i2 = best   # the neighbour is not a water sample (spring / lake): use the nearest one
		var pt: Vector2 = _river_pts[i2]
		var tgt := Vector3(pt.x, _river_y[i2] + 0.4, pt.y)
		r["target"] = tgt
		if not bool(r["on"]) and p.stream != null:
			p.global_position = tgt
			p.volume_db = -4.0
			p.pitch_scale = 0.97 if int(r["off"]) < 0 else 1.0
			p.play(_rng.randf() * p.stream.get_length())
			r["on"] = true
