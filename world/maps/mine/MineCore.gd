extends "res://world/maps/mine/MineApi.gd"


func _ready() -> void:
	if preview or map == null:
		return
	_mat = _make_material()
	_make_extra_materials()
	var mines: Array = map.call("mine_sites")
	for mn in mines:
		_build_one(mn)
	_gear = MineGear.new()   # helmet + lamp + pickaxe + swing (section 6)
	_gear.name = "Gear"
	add_child(_gear)
	var hud := MineBagHud.new()   # bag counter at the top of the screen (section 8)
	hud.name = "BagHud"
	add_child(hud)
	_add_car_blockers()
	MineState.point_blocker = _point_in_mine
	set_process(not _caves.is_empty())


func _add_car_blockers() -> void:
	for cv in _caves:
		var c: Dictionary = cv
		var d: Vector3 = c["dir"]
		var pr: Vector3 = c["pr"]
		var mouth: Vector3 = c["mouth"]
		var body := StaticBody3D.new()
		body.name = "CarBlock_" + String(c["id"])
		body.collision_layer = CAR_BLOCK_LAYER
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(MineSites.TUNNEL_W + 1.0, MineSites.TUNNEL_H + 2.0, 0.8)
		cs.shape = box
		body.add_child(cs)
		add_child(body)
		var pos: Vector3 = mouth + d * (-MineSites.FRONT + 0.4) + Vector3.UP * (MineSites.TUNNEL_H * 0.5)
		body.transform = Transform3D(Basis(pr, Vector3.UP, -d), pos)


## World point -> is it inside a cave (tunnel or end room), growing both by margin metres.
func _point_in_mine(wp: Vector3, margin: float) -> bool:
	var gp: Vector3 = to_local(wp)
	for cv in _caves:
		var c: Dictionary = cv
		var rel: Vector3 = gp - (c["mouth"] as Vector3)
		var t: float = rel.dot(c["dir"] as Vector3)
		var u: float = rel.dot(c["pr"] as Vector3)
		var len_t: float = float(c["len"])
		if t > -MineSites.FRONT - margin and t <= len_t + 0.5 + margin and absf(u) <= float(c["hw"]) + 0.8 + margin and rel.y > -1.5 - margin and rel.y < MineSites.TUNNEL_H + 1.5 + margin:
			return true
		var rc: Vector3 = c["room"]
		var dh := Vector2(gp.x - rc.x, gp.z - rc.z)
		if dh.length() <= MineSites.ROOM_R + 0.8 + margin and gp.y - rc.y > -1.5 - margin and gp.y - rc.y < MineSites.ROOM_H + 1.5 + margin:
			return true
	return false


func _exit_tree() -> void:
	MineState.reset()


func _process(delta: float) -> void:
	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = 0.1
		_scan_player()
	MineState.dark = move_toward(MineState.dark, _target_dark, delta * 1.2)


## Is the local player inside a tunnel / room? Publishes MineState (inside_id, depth) and the darkness target.
func _scan_player() -> void:
	var pl := get_tree().get_first_node_in_group("player") as Node3D
	if pl == null:
		_target_dark = 0.0
		MineState.set_inside("", 0.0)
		_set_lamps("")
		return
	var gp: Vector3 = to_local(pl.global_position)
	var found: String = ""
	var depth: float = 0.0
	for cv in _caves:
		var c: Dictionary = cv
		var mouth: Vector3 = c["mouth"]
		var rel: Vector3 = gp - mouth
		var dirv: Vector3 = c["dir"]
		var prv: Vector3 = c["pr"]
		var t: float = rel.dot(dirv)
		var u: float = rel.dot(prv)
		var y: float = rel.y
		var len_t: float = float(c["len"])
		if t > 0.3 and t <= len_t + 0.5 and absf(u) <= float(c["hw"]) + 0.8 and y > -1.5 and y < MineSites.TUNNEL_H + 1.5:
			found = String(c["id"])
			depth = smoothstep(2.0, 12.0, t)
			break
		var rc: Vector3 = c["room"]
		var dh: Vector2 = Vector2(gp.x - rc.x, gp.z - rc.z)
		if dh.length() <= MineSites.ROOM_R + 0.8 and gp.y - rc.y > -1.5 and gp.y - rc.y < MineSites.ROOM_H + 1.5:
			found = String(c["id"])
			depth = 1.0
			break
	_target_dark = depth if not found.is_empty() else 0.0
	MineState.set_inside(found, depth)
	_set_lamps(found)


func _make_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.roughness = 0.95
	m.metallic = 0.0
	m.albedo_color = Color(0.45, 0.43, 0.40)
	if ResourceLoader.exists(TEX_IN):
		_tex = load(TEX_IN) as Texture2D
	if ResourceLoader.exists(TEX_OUT):
		_tex_out = load(TEX_OUT) as Texture2D
	if _tex_out != null:
		m.albedo_texture = _tex_out
		m.albedo_color = Color(0.9, 0.9, 0.9)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m
