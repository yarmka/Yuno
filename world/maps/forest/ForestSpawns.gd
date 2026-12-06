extends "res://world/maps/forest/ForestMines.gd"


## The bridge goes straight across the river at the river point nearest to "at"; both banks are levelled to the same height.
func _setup_bridge(sp: Dictionary) -> void:
	var n: int = _river_pts.size()
	if n < 12:
		return
	var at: Vector2 = sp["at"]
	var bi: int = 0
	var bd: float = 1.0e9
	for i in range(n):
		var d: float = _river_pts[i].distance_to(at)
		if d < bd:
			bd = d
			bi = i
	var p: Vector2 = _river_pts[bi]
	var flow: Vector2 = (_river_pts[mini(bi + 4, n - 1)] - _river_pts[maxi(bi - 4, 0)]).normalized()
	var across := Vector2(-flow.y, flow.x)
	var sc: float = float(sp["scale"])
	var half_len: float = float(sp["len"]) * 0.5 * sc
	var ry: float = _river_y[bi]
	var c0: Vector2 = p - across * (half_len + 6.0)
	var c1: Vector2 = p + across * (half_len + 6.0)
	var h_pad: float = maxf((_terrain_h(c0.x, c0.y) + _terrain_h(c1.x, c1.y)) * 0.5, ry + 1.2)
	_pads.append(Vector4(c0.x, c0.y, 9.0, h_pad))
	_pads.append(Vector4(c1.x, c1.y, 9.0, h_pad))
	# the river code lowers the banks to  ry + 1 + 0.25 * (h - ry - 1)  within 10 m of the water: the deck sits just above that
	var bank: float = ry + 1.0 + 0.25 * maxf(h_pad - ry - 1.0, 0.0)
	var deck_y: float = bank + 0.3
	_br_on = true
	_br_a = p - across * (half_len + 8.0)
	_br_b = p + across * (half_len + 8.0)
	_br_half = float(sp["width"]) * 0.5 * sc + 4.0
	_sites.append({"id": sp["id"], "file": sp["file"], "pos": Vector3(p.x, deck_y, p.y), "yaw": atan2(across.x, across.y),
		"scale": sc, "surface": sp["surface"], "free": 0.0})
	print("MountainForest: bridge at (", snappedf(p.x, 0.1), ", ", snappedf(p.y, 0.1), ") deck ", snappedf(deck_y, 0.1), " water ", snappedf(ry, 0.1))


# ───────────────────────────── spawn points + menu preview ─────────────────────────────

func _place_spawns() -> void:
	var holder: Node = _slot("SpawnPoints", func() -> Node: return Node3D.new())
	for i in range(SPAWNS.size()):
		var sp: Vector2 = SPAWNS[i]
		var m: Marker3D = holder.get_node_or_null("Spawn%d" % (i + 1)) as Marker3D
		if m == null:
			m = Marker3D.new()
			m.name = "Spawn%d" % (i + 1)
			holder.add_child(m)
		m.position = Vector3(sp.x, height_at(sp.x, sp.y) + 1.5, sp.y)
		# face the middle of the valley (camera yaw convention: the camera looks along -Z rotated by yaw)
		var to_c: Vector2 = -sp
		m.set_meta("yaw", atan2(-to_c.x, -to_c.y))
		if not m.is_in_group("spawn_point"):
			m.add_to_group("spawn_point")


## The main-menu card of this map: a shot over the valley toward the north-west mountain wall.
func _set_preview_camera() -> void:
	var cam_x: float = 60.0
	var cam_z: float = 260.0
	set_meta("preview_position", Vector3(cam_x, height_at(cam_x, cam_z) + 28.0, cam_z))
	set_meta("preview_target", Vector3(-60.0, 90.0, -300.0))
