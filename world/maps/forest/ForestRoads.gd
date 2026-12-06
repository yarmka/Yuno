extends "res://world/maps/forest/ForestTerrain.gd"


## Step 2 of _setup_features: only the x / z line of every road is painted (into _road_plan_w), no heights.
## Buildings (_site_probe) and caves (_mine_scan) read it to stay off the roads before the real road grids exist.
func _plan_roads() -> void:
	_road_plan_w.resize(N * N)
	_road_plan_w.fill(0.0)
	for ctrl in ROADS:
		var pts: PackedVector2Array = _spline(ctrl, 3.0)
		for p in pts:
			_stamp(_road_plan_w, _dummy, p.x, p.y, ROAD_CORE, ROAD_RADIUS, 0.0)


## True when the planned (or already painted) road passes over this x / z.
func _road_planned_at(x: float, z: float) -> bool:
	var gi: int = _grid_i(x, z)
	return _road_plan_w[gi] > 0.0 or _road_w[gi] > 0.0


## Step 5 of _setup_features: the road heights, read from the terrain that already holds the levelled pads of buildings / bridge / caves.
func _setup_roads() -> void:
	for ctrl in ROADS:
		var pts: PackedVector2Array = _spline(ctrl, 3.0)
		var n: int = pts.size()
		var hs := PackedFloat32Array()
		hs.resize(n)
		for i in range(n):
			hs[i] = _terrain_h(pts[i].x, pts[i].y)
		# smooth the profile along the road so it has no bumps (three passes of a 30 m moving average)
		for _pass in range(3):
			var tmp: PackedFloat32Array = hs.duplicate()
			for i in range(n):
				var sum: float = 0.0
				var cnt: int = 0
				for k in range(maxi(0, i - 5), mini(n - 1, i + 5) + 1):
					sum += tmp[k]
					cnt += 1
				hs[i] = sum / float(cnt)
		for i in range(n):
			_stamp(_road_w, _road_h, pts[i].x, pts[i].y, ROAD_CORE, ROAD_RADIUS, hs[i])
			if i % 3 == 0:
				_road_pts_all.append(pts[i])   # thinned (every 9 m): the cave roads only need the nearest road point
