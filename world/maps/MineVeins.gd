extends Node3D
## Ore veins in the end room of one mining cave (section 5). Added by MineBuilder.gd (child "Veins" of Cave_<id>).
##
## * The veins are low-poly crystal clusters on the wall of the round room. Their kind = the kind of the cave (gold / iron / coal).
##   Count, hits, drops and respawn time per kind: MineSites.VEINS.  Positions come from a RandomNumberGenerator seeded with the
##   cave id, so every LAN player sees the same veins in the same places.
## * Every pickaxe hit takes one hit off the nearest vein in front of the camera (within REACH); the vein shrinks, chips fly.
##   The last hit breaks it: pieces fly to the player and go into the bag (MineBag.gd), the vein disappears and comes back
##   after the respawn time. A full bag (MineBag.is_full()) blocks the hit: nothing is damaged (section 8 shows the message).
## * Entry point:  MineVeins.swing() -> Dictionary   (local player only)
##     {} = the player is not in a cave.  Otherwise {ok, hit, full, kind, broken, hp, max, drop, taken}
## * Every vein has a stable key  "<cave_id>:<index>"  (the index is the creation order) for the multiplayer sync (section 10):
##     vein_state(i) -> hp (0 = broken),  apply_state(i, hp)
## * Who calls swing(): world/maps/MineGear.gd, at the moment the pickaxe hits in its swing animation (section 6).

const MineSites = preload("res://world/maps/MineSites.gd")
const MineState = preload("res://world/maps/MineState.gd")
const MineBag = preload("res://world/maps/MineBag.gd")

const REACH: float = 3.6          # metres from the player's chest to the vein centre
const MIN_DOT: float = 0.5        # the vein must be within ~60 degrees of the camera direction
const SWING_GAP_MS: int = 450     # least time between two swings
const MAX_FLY_PIECES: int = 6     # pieces drawn flying to the player (the bag gets the real number)

static var _nodes: Array = []     # every MineVeins node alive (one per cave)
static var _last_swing_ms: int = 0

var cave_id: String = ""
var kind: String = "coal"

var _room := Vector3.ZERO
var _d := Vector3.FORWARD
var _pr := Vector3.RIGHT
var _veins: Array = []            # per vein: {node, hp, max, scale, respawn_at (msec), inward, tw}
var _mat: StandardMaterial3D
var _chips: CPUParticles3D
var _clock: float = 0.0


func setup(id: String, k: String, room: Vector3, d: Vector3, pr: Vector3) -> void:
	cave_id = id
	kind = k if MineSites.VEINS.has(k) else "coal"
	_room = room
	_d = d
	_pr = pr


func _ready() -> void:
	_nodes.append(self)
	var spec: Dictionary = MineSites.VEINS[kind]
	var col: Color = MineSites.KINDS[kind]["color"]
	_mat = _make_material(col)
	_make_chips(col)

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(cave_id)
	var meshes: Array[ArrayMesh] = []
	for i in range(3):
		meshes.append(_cluster_mesh(rng))

	var count: int = int(spec["count"])
	var span: float = TAU - 2.0 * MineSites.VEIN_GATE
	var max_hits: int = int(spec["hits"])
	for i in range(count):
		var th: float = MineSites.VEIN_GATE + span * (float(i) + 0.5) / float(count) + rng.randf_range(-0.12, 0.12)
		var y: float = rng.randf_range(MineSites.VEIN_Y_MIN, MineSites.VEIN_Y_MAX)
		# same ring formula as MineBuilder._room: theta = 0 points at the tunnel
		var out: Vector3 = -_d * cos(th) + _pr * sin(th)
		var inward: Vector3 = -out
		var p: Vector3 = _room + out * (MineSites.ROOM_R - 0.05) + Vector3.UP * y
		var xaxis: Vector3 = Vector3.UP.cross(inward).normalized()
		var bs := Basis(xaxis, Vector3.UP, inward)
		bs = bs * Basis(Vector3(0.0, 0.0, 1.0), rng.randf_range(0.0, TAU))   # roll around its own axis
		var s: float = rng.randf_range(0.9, 1.3)
		var mi := MeshInstance3D.new()
		mi.name = "Vein_%d" % i
		mi.mesh = meshes[rng.randi() % meshes.size()]
		mi.material_override = _mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 45.0
		add_child(mi)
		mi.basis = bs
		mi.scale = Vector3.ONE * s
		mi.position = p
		_veins.append({"node": mi, "hp": max_hits, "max": max_hits, "scale": s, "respawn_at": 0, "inward": inward, "tw": null})


func _exit_tree() -> void:
	_nodes.erase(self)


func _process(delta: float) -> void:
	_clock += delta
	if _clock >= 1.0:
		_clock = 0.0
		_check_respawn()


# ───────────────────────────── public API ─────────────────────────────

## One pickaxe swing of the local player. {} = not inside a cave.
static func swing() -> Dictionary:
	for n in _nodes:
		var vn: Node = n
		if is_instance_valid(vn) and String(vn.get("cave_id")) == MineState.inside_id and not MineState.inside_id.is_empty():
			return vn.call("_swing")
	return {}


## Multiplayer (LanNet._vein / _vein_snapshot): puts vein i of cave `cave` at `hp` on THIS device. age_ms = how long ago it changed (a broken
## vein then comes back sooner), fx = chips + punch as if somebody hit it. Returns false when that cave does not exist here (yet).
static func net_apply(cave: String, idx: int, hp: int, age_ms: int = 0, fx: bool = false) -> bool:
	for n in _nodes:
		if is_instance_valid(n) and String(n.get("cave_id")) == cave:
			n.call("net_state", idx, hp, age_ms, fx)
			return true
	return false


func net_state(i: int, hp: int, age_ms: int, fx: bool) -> void:
	if i < 0 or i >= _veins.size():
		return
	var v: Dictionary = _veins[i]
	var old: int = int(v["hp"])
	hp = clampi(hp, 0, int(v["max"]))
	if hp == old:
		return
	apply_state(i, hp)
	if hp <= 0 and age_ms > 0:
		v["respawn_at"] = int(v["respawn_at"]) - age_ms
	if fx:
		var mi: MeshInstance3D = v["node"]
		_burst(mi.global_position + (v["inward"] as Vector3) * 0.25, v["inward"])
		if hp > 0 and hp < old:
			var oldtw: Variant = v["tw"]
			if oldtw is Tween and (oldtw as Tween).is_valid():
				(oldtw as Tween).kill()
			var target: float = _vein_scale(v)
			var tw := create_tween()
			tw.tween_property(mi, "scale", Vector3.ONE * target * 0.8, 0.05)
			tw.tween_property(mi, "scale", Vector3.ONE * target, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			v["tw"] = tw


func _net_report(i: int, hp: int) -> void:
	var lan := get_tree().get_first_node_in_group("lan_net")
	if lan != null and lan.has_method("send_vein"):
		lan.call("send_vein", cave_id, i, hp)


func vein_count() -> int:
	return _veins.size()


## Health of vein i (0 = broken). For the multiplayer sync.
func vein_state(i: int) -> int:
	if i < 0 or i >= _veins.size():
		return 0
	return int(_veins[i]["hp"])


## Puts vein i at `hp` (0 = broken / hidden, max = whole) without drops: used by the multiplayer sync.
func apply_state(i: int, hp: int) -> void:
	if i < 0 or i >= _veins.size():
		return
	var v: Dictionary = _veins[i]
	v["hp"] = clampi(hp, 0, int(v["max"]))
	var mi: MeshInstance3D = v["node"]
	mi.visible = int(v["hp"]) > 0
	if int(v["hp"]) > 0:
		mi.scale = Vector3.ONE * _vein_scale(v)
	else:
		var spec: Dictionary = MineSites.VEINS[kind]
		v["respawn_at"] = Time.get_ticks_msec() + int(float(spec["respawn"]) * 1000.0)


# ───────────────────────────── hitting ─────────────────────────────

func _swing() -> Dictionary:
	var now: int = Time.get_ticks_msec()
	if now - _last_swing_ms < SWING_GAP_MS:
		return {"ok": false, "hit": false}
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	var cam: Camera3D = get_viewport().get_camera_3d()
	if pl == null or cam == null:
		return {"ok": false, "hit": false}
	_last_swing_ms = now
	var org: Vector3 = pl.global_position + Vector3.UP * 1.3
	var fwd: Vector3 = -cam.global_transform.basis.z
	var best: int = -1
	var best_score: float = 1.0e9
	for i in range(_veins.size()):
		var v: Dictionary = _veins[i]
		if int(v["hp"]) <= 0:
			continue
		var mi: MeshInstance3D = v["node"]
		var to: Vector3 = mi.global_position - org
		var dist: float = to.length()
		if dist > REACH or dist < 0.01:
			continue
		var dt: float = fwd.dot(to / dist)
		if dt < MIN_DOT:
			continue
		var score: float = dist - dt * 1.5   # near + well centred wins
		if score < best_score:
			best_score = score
			best = i
	if best < 0:
		return {"ok": true, "hit": false, "full": false}
	if MineBag.is_full():
		return {"ok": true, "hit": false, "full": true}
	return _damage(best, pl)


func _damage(i: int, pl: Node3D) -> Dictionary:
	var v: Dictionary = _veins[i]
	var mi: MeshInstance3D = v["node"]
	v["hp"] = int(v["hp"]) - 1
	var hp: int = int(v["hp"])
	var mx: int = int(v["max"])
	_net_report(i, hp)   # multiplayer: the others see the vein shrink / break

	# the vein shrinks with every hit, with a small punch
	var old: Variant = v["tw"]
	if old is Tween and (old as Tween).is_valid():
		(old as Tween).kill()
	var res: Dictionary = {"ok": true, "hit": true, "full": false, "kind": kind, "broken": hp <= 0, "hp": hp, "max": mx, "drop": 0, "taken": 0}
	var inward: Vector3 = v["inward"]
	_burst(mi.global_position + inward * 0.25, inward)
	if hp > 0:
		var target: float = _vein_scale(v)
		var tw := create_tween()
		tw.tween_property(mi, "scale", Vector3.ONE * target * 0.8, 0.05)
		tw.tween_property(mi, "scale", Vector3.ONE * target, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		v["tw"] = tw
		return res

	# broken: ore into the bag, pieces fly to the player, the vein hides until the respawn
	var spec: Dictionary = MineSites.VEINS[kind]
	var drop: int = randi_range(int(spec["drop_min"]), int(spec["drop_max"]))
	var taken: int = MineBag.add(kind, drop)
	res["drop"] = drop
	res["taken"] = taken
	var from: Vector3 = mi.global_position + inward * 0.4
	for k in range(mini(maxi(taken, 1), MAX_FLY_PIECES)):
		_fly_piece(from, pl)
	mi.visible = false
	v["respawn_at"] = Time.get_ticks_msec() + int(float(spec["respawn"]) * 1000.0)
	return res


## Scale of a vein with `hp` hits left: whole = base scale, almost broken = ~55 %.
func _vein_scale(v: Dictionary) -> float:
	var frac: float = float(int(v["hp"])) / float(maxi(1, int(v["max"])))
	return float(v["scale"]) * lerpf(0.55, 1.0, frac)


func _check_respawn() -> void:
	var now: int = Time.get_ticks_msec()
	for v in _veins:
		var vd: Dictionary = v
		if int(vd["hp"]) > 0 or now < int(vd["respawn_at"]):
			continue
		vd["hp"] = int(vd["max"])
		var mi: MeshInstance3D = vd["node"]
		mi.scale = Vector3.ONE * 0.05
		mi.visible = true
		var tw := create_tween()
		tw.tween_property(mi, "scale", Vector3.ONE * _vein_scale(vd), 0.6).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		vd["tw"] = tw


# ───────────────────────────── effects ─────────────────────────────

func _burst(at: Vector3, inward: Vector3) -> void:
	_chips.global_position = at
	_chips.direction = (inward + Vector3.UP * 0.5).normalized()
	_chips.restart()


func _fly_piece(from: Vector3, pl: Node3D) -> void:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.13, 0.10, 0.11)
	m.mesh = bm
	m.material_override = _mat
	m.top_level = true
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	m.global_position = from
	m.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
	var peak: Vector3 = from + Vector3(randf_range(-0.7, 0.7), randf_range(0.5, 1.1), randf_range(-0.7, 0.7))
	var tw := m.create_tween()
	tw.tween_property(m, "global_position", peak, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_method(_fly_step.bind(m, pl, peak), 0.0, 1.0, 0.32)
	tw.tween_callback(m.queue_free)


func _fly_step(t: float, m: Object, pl: Object, peak: Vector3) -> void:
	if not is_instance_valid(m) or not is_instance_valid(pl):
		return
	var goal: Vector3 = (pl as Node3D).global_position + Vector3.UP * 1.1
	(m as Node3D).global_position = peak.lerp(goal, t * t)


func _make_chips(col: Color) -> void:
	_chips = CPUParticles3D.new()
	_chips.name = "Chips"
	_chips.top_level = true
	_chips.one_shot = true
	_chips.emitting = false
	_chips.amount = 16
	_chips.lifetime = 0.55
	_chips.explosiveness = 0.95
	_chips.local_coords = false
	_chips.spread = 65.0
	_chips.initial_velocity_min = 2.0
	_chips.initial_velocity_max = 4.2
	_chips.gravity = Vector3(0.0, -9.8, 0.0)
	_chips.scale_amount_min = 0.6
	_chips.scale_amount_max = 1.2
	_chips.color = col.lightened(0.25)
	var bm := BoxMesh.new()
	bm.size = Vector3(0.07, 0.07, 0.07)
	var pm := StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.vertex_color_use_as_albedo = true
	bm.material = pm
	_chips.mesh = bm
	_chips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_chips)


## Look of the ore (kept faintly glowing: the cave is dark, only the helmet lamp lights it).
func _make_material(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	match kind:
		"gold":
			m.albedo_color = Color(1.0, 0.78, 0.2)
			m.metallic = 0.55
			m.roughness = 0.28
			m.emission_enabled = true
			m.emission = col
			m.emission_energy_multiplier = 0.45
		"iron":
			m.albedo_color = Color(0.58, 0.52, 0.48)
			m.metallic = 0.6
			m.roughness = 0.45
			m.emission_enabled = true
			m.emission = Color(0.55, 0.32, 0.2)
			m.emission_energy_multiplier = 0.22
		_:
			m.albedo_color = Color(0.06, 0.06, 0.07)
			m.metallic = 0.15
			m.roughness = 0.3
			m.emission_enabled = true
			m.emission = Color(0.32, 0.34, 0.4)
			m.emission_energy_multiplier = 0.18
	return m


# ───────────────────────────── geometry ─────────────────────────────

## One vein: a flat lump on the wall + 5-7 pointed crystals. Local +Z points into the room, z = 0 is the wall.
func _cluster_mesh(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)   # flat shading
	_crystal(st, Vector3(0.0, 0.0, -0.15), Vector3(0.0, 0.0, 1.0), 0.42, 0.62)
	var k: int = 5 + rng.randi() % 3
	for i in range(k):
		var a: float = rng.randf() * TAU
		var rad: float = rng.randf_range(0.0, 0.38)
		var base := Vector3(cos(a) * rad, sin(a) * rad, -0.05)
		var tilt := Vector3(rng.randf_range(-0.55, 0.55), rng.randf_range(-0.55, 0.55), 1.0).normalized()
		_crystal(st, base, tilt, rng.randf_range(0.28, 0.6), rng.randf_range(0.09, 0.17))
	st.generate_normals()
	return st.commit()


## A double pyramid (octahedron): bottom at `base`, tip at base + axis * len, widest ring `rad` at 35 % of the length.
func _crystal(st: SurfaceTool, base: Vector3, axis: Vector3, length: float, rad: float) -> void:
	var a: Vector3 = axis.normalized()
	var u: Vector3 = a.cross(Vector3.UP)
	if u.length_squared() < 0.01:
		u = a.cross(Vector3.RIGHT)
	u = u.normalized()
	var w: Vector3 = a.cross(u).normalized()
	var tip: Vector3 = base + a * length
	var mid: Vector3 = base + a * length * 0.35
	var ring: Array[Vector3] = [mid + u * rad, mid + w * rad, mid - u * rad, mid - w * rad]
	for i in range(4):
		var r0: Vector3 = ring[i]
		var r1: Vector3 = ring[(i + 1) % 4]
		_tri(st, tip, r0, r1, mid)
		_tri(st, base, r1, r0, mid)


## One triangle, wound so that its visible side faces away from `center` (Godot: clockwise = front, visible normal = -cross).
func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, center: Vector3) -> void:
	var cr: Vector3 = (b - a).cross(c - a)
	var outward: Vector3 = (a + b + c) / 3.0 - center
	if (-cr).dot(outward) < 0.0:
		var t: Vector3 = b
		b = c
		c = t
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
