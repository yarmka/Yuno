extends Node3D
## الثوابت والمتغيرات والإشارات المشتركة

const TexLib = preload("res://world/Tex.gd")
const WATER_SHADER: Shader = preload("res://world/maps/mountain_lake.gdshader")
const ForestScatter = preload("res://world/maps/ForestScatter.gd")
const ForestAmbience = preload("res://world/maps/ForestAmbience.gd")
const ForestBuildings = preload("res://world/maps/ForestBuildings.gd")
const MineSites = preload("res://world/maps/MineSites.gd")
const MineBuilder = preload("res://world/maps/mine/MineBuilder.gd")
const WaterQuery = preload("res://world/WaterQuery.gd")
const SeaWaves = preload("res://world/SeaWaves.gd")
const GROUND_SHADER: Shader = preload("res://world/maps/mountain_ground.gdshader")
const TEX_DIR: String = "res://assets/terrain/"

# ───────────────────────────── grid ─────────────────────────────
const HALF: float = 500.0
const STEP: float = 2.0
const N: int = 501            # vertices per side: 1000 / 2 + 1
const CHUNK_CELLS: int = 50   # cells per chunk side (= 100 m)
const CHUNKS: int = 10        # chunks per side

# ───────────────────────────── shape of the land ─────────────────────────────
const WATER_Y: float = 0.0          # water level of the lake (the swimming code of a later phase uses it too)
const WATER_DRAW_Y: float = -0.05   # the lake plane is drawn a little lower so the shore never z-fights
## The lake has the waves of the sea (world/SeaWaves.gd), this much smaller; they fade out near the shore. The swimmer (player/SwimController.gd) floats on them.
const LAKE_WAVE_K: float = 0.6
const LAKE_DEPTH: float = 12.0
const MOUNTAIN_START: float = 0.34  # mountains begin at this share of the half size (square-ish distance)
const MOUNTAIN_BASE: float = 170.0  # height of the mountain wall at the edge ...
const MOUNTAIN_RIDGE: float = 100.0 # ... plus up to this much on the ridges (peaks ~270 m)

const LAKE_C := Vector2(-120.0, 90.0)
const LAKE_R := Vector2(95.0, 65.0)
const MEADOW_C := Vector2(190.0, 10.0)
const MEADOW_R := Vector2(110.0, 120.0)

## Open areas (x, z, radius): flattened clearings without trees. The meadow and the beaches are open areas too.
const CLEARINGS = [Vector3(-200.0, -150.0, 45.0), Vector3(110.0, 240.0, 45.0)]

## The three fishing beaches (gravel) on the shore of the lake.
const BEACHES = [Vector2(-20.0, 92.0), Vector2(-125.0, 160.0), Vector2(-218.0, 90.0)]

## River: control points from the mountain foot (north-east) down into the lake. Smoothed with a Catmull-Rom spline.
const RIVER_CTRL = [Vector2(110.0, -235.0), Vector2(90.0, -170.0), Vector2(40.0, -120.0), Vector2(10.0, -60.0),
		Vector2(-40.0, -5.0), Vector2(-80.0, 25.0), Vector2(-98.0, 45.0)]
const RIVER_HALF_WIDTH: float = 7.5   # half width of the drawn water ribbon

## Dirt roads (control points). They avoid the river on purpose (no bridges yet).
const ROADS = [
	# R1: from the meadow to the east beach of the lake
	[Vector2(190.0, 40.0), Vector2(140.0, 70.0), Vector2(80.0, 100.0), Vector2(20.0, 105.0), Vector2(-22.0, 95.0)],
	# R2: the southern loop to the south beach
	[Vector2(80.0, 100.0), Vector2(95.0, 160.0), Vector2(75.0, 230.0), Vector2(20.0, 285.0), Vector2(-60.0, 300.0),
		Vector2(-130.0, 265.0), Vector2(-138.0, 200.0), Vector2(-128.0, 162.0)],
	# R3: west beach
	[Vector2(-138.0, 200.0), Vector2(-190.0, 190.0), Vector2(-225.0, 140.0), Vector2(-218.0, 92.0)],
	# R3b: from the west bank up to the north-west clearing
	[Vector2(-225.0, 140.0), Vector2(-240.0, 60.0), Vector2(-225.0, -40.0), Vector2(-200.0, -150.0)],
	# R4: loop around the meadow
	[Vector2(190.0, 40.0), Vector2(250.0, 95.0), Vector2(300.0, 20.0), Vector2(270.0, -70.0), Vector2(190.0, -100.0),
		Vector2(125.0, -45.0), Vector2(140.0, 10.0), Vector2(190.0, 40.0)],
	# R5: to the south-east clearing
	[Vector2(75.0, 230.0), Vector2(110.0, 240.0)],
]
const ROAD_CORE: float = 2.5
const ROAD_RADIUS: float = 6.5

## Where players appear (x, z). Random point of the list that is safe (see world/SpawnPoints.gd).
const SPAWNS = [Vector2(190.0, 10.0), Vector2(210.0, -70.0), Vector2(150.0, 70.0), Vector2(-14.0, 100.0),
		Vector2(-122.0, 150.0), Vector2(-196.0, -140.0), Vector2(112.0, 232.0), Vector2(30.0, 282.0),
		Vector2(-232.0, 100.0)]

## Landmark buildings (assets/map/forest_buildings/*.glb, built by world/maps/ForestBuildings.gd).
## The exact spot is searched at start-up (same result on every LAN player): inside the search disc (x, z, radius) it takes
## flat-enough ground that is clear of roads, river, lake, meadow, clearings and spawns; "hill" prefers the highest ground, "flat" the flattest.
## pad = radius (m) of the levelled ground; free = radius (m) without trees; scale = model scale; yaw_off = extra turn (radians).
## The bridge ("river") is laid across the river near "at"; len / width = size of the model in metres (before scale).
const BUILDINGS = [
	{"id": "hall", "file": "hall.glb", "kind": "hill", "search": Vector3(-95.0, -100.0, 70.0), "pad": 13.0, "free": 17.0,
		"scale": 1.0, "yaw_off": 0.0, "relief": 7.0, "surface": "concrete"},
	{"id": "church", "file": "church.glb", "kind": "flat", "search": Vector3(-35.0, 225.0, 55.0), "pad": 8.0, "free": 11.0,
		"scale": 1.0, "yaw_off": 0.0, "relief": 4.0, "surface": "wood"},
	{"id": "bridge", "file": "bridge.glb", "kind": "river", "at": Vector2(40.0, -120.0), "scale": 1.8, "len": 12.06, "width": 5.0,
		"surface": "concrete"},
]

# ───────────────────────────── colours (vertex colours, multiplied with a soft noise texture) ─────────────────────────────
const C_GRASS := Color(0.38, 0.58, 0.22)
const C_FOREST := Color(0.20, 0.33, 0.14)
const C_ROCK := Color(0.74, 0.72, 0.68)
const C_ROCK_DARK := Color(0.55, 0.53, 0.50)
const C_SNOW := Color(0.95, 0.96, 1.0)
const C_GRAVEL := Color(0.66, 0.63, 0.57)
const C_DIRT := Color(0.52, 0.40, 0.27)
const C_LAKEBED := Color(0.40, 0.38, 0.32)

# ───────────────────────────── state ─────────────────────────────
var _n_hill: FastNoiseLite
var _n_ridge: FastNoiseLite
var _n_detail: FastNoiseLite
var _n_micro: FastNoiseLite
var _n_warp: FastNoiseLite

var _hg := PackedFloat32Array()        # final height of every grid vertex
var _road_w := PackedFloat32Array()    # road weight (1 = centre of the road)
var _road_h := PackedFloat32Array()    # road surface height
var _road_plan_w := PackedFloat32Array()  # planned road line (x / z only, painted BEFORE the buildings / caves are placed)
var _riv_wide := PackedFloat32Array()  # river bank weight (wide)
var _riv_core := PackedFloat32Array()  # river bed weight (narrow)
var _riv_y := PackedFloat32Array()     # river surface height near each vertex
var _grav_w := PackedFloat32Array()    # gravel beach weight
var _dummy := PackedFloat32Array()     # "no value grid" for _stamp
var _gt: Dictionary = {}                  # loaded ground textures
var _use_tex: bool = false                # true when the ground textures of assets/terrain exist (else the old plain vertex colours)

var _clear_h := PackedFloat32Array()   # ground height at the centre of each clearing
var _lake_mat: ShaderMaterial        # lake water material (waves); null when the lake came ready-made from the scene
var _lake_t: float = 0.0
var _river_pts := PackedVector2Array()
var _river_y := PackedFloat32Array()   # river surface height at each river sample
var _sites: Array = []                 # landmark buildings: {id, file, pos (Vector3), yaw, scale, surface, free}
var _pads: Array = []                  # levelled ground: Vector4(x, z, flat radius, height)
var _br_on: bool = false               # bridge axis (for keeping trees / grass off the deck)
var _br_a := Vector2.ZERO
var _br_b := Vector2.ZERO
var _br_half: float = 0.0
var _holes: Dictionary = {}            # terrain cells removed over the cave tunnels: key = iz * (N - 1) + ix
var _mines: Array = []                 # mining caves (resolved in _setup_mines): {id, kind, near, mouth, dir, yaw, room, tunnel_len, ...}
var _mine_mounds: Array = []           # per cave: {o (mouth x/z), d (direction into the mound), fy (cave floor)}; _terrain_h adds yard + mound from it
var _ms_h := PackedFloat32Array()      # coarse natural height table (8 m) used only by the cave scan
var _ms_n: int = 0

# ───────────────────────────── mining cave placement (section 2) ─────────────────────────────
const MS_STEP: float = 8.0             # coarse table spacing (m)
const MS_CAND: float = 12.0            # spacing of the candidate mouth positions (m)
const MS_DIRS: int = 8                 # tunnel directions tried per position
const MINE_AXIS_GAP: float = 30.0      # least distance between two cave axes (m)
const MINE_REACH: float = 90.0         # no cave changes the ground farther than this from its mouth
## Tiers, strictest first. meadow = most meadow weight allowed under the footprint, yard = largest height range of the yard (m),
## gap = least distance between two mouths (m), bld = least clearance from a building's cleared area (m), relief = highest natural rise inside the mound core (m).
## The next tier is used only when the previous one finds fewer caves than MineSites.SPOTS.
const MINE_TIERS: Array = [
	{"meadow": 0.5, "yard": 4.5, "gap": 65.0, "bld": 12.0, "relief": 10.0},
	{"meadow": 0.6, "yard": 5.0, "gap": 60.0, "bld": 10.0, "relief": 12.0},
	{"meadow": 0.8, "yard": 6.0, "gap": 55.0, "bld": 8.0, "relief": 14.0},
	{"meadow": 1.0, "yard": 7.5, "gap": 50.0, "bld": 6.0, "relief": 14.0},
]
var _river_att := PackedFloat32Array() # 0 at the spring, 1 after 60 m (the river fades into the mountain)
var _river_s := PackedFloat32Array()   # distance along the river from the spring (m) at each river sample
var _river_total: float = 1.0          # total river length (m)
var _river_mat: ShaderMaterial         # river water material (sea waves, foam, glitter)
var _road_pts_all := PackedVector2Array()  # every road sample (the cave access roads run to the nearest one)


# ───────────────────────────── cave access roads ─────────────────────────────
## Every cave gets a road from its yard down to the nearest normal road: the same dirt / walkway strip as the other roads, 2 lanes wide, climbable
## on foot and by car. It is NOT a straight line: the path winds along the slope (switchbacks) so the grade stays under MINE_ROAD_GRADE.
## Runs inside _setup_features (after the caves are found, before the height grid is built), so the road weights are painted like any other road.
const MINE_ROAD_GRADE: float = 0.10   # steepest slope of a cave road (rise / run): a car climbs it easily
const MINE_ROAD_STEP: float = 4.0     # metres between two road points
const MINE_ROAD_CORE: float = 3.2     # flat half width (m)
const MINE_ROAD_RADIUS: float = 8.0   # soft edge (m)


## Every cave gets up to MINE_ROADS_PER_CAVE access roads, each one going to a DIFFERENT normal road point (different side of the mountain).
## A road that cannot be found with the gentle grade is retried with steeper grades (still climbable), so a cave is never closed.
const MINE_ROADS_PER_CAVE: int = 3
const MINE_ROAD_MIN_SEP: float = 80.0                       # two roads of one cave end at road points at least this far apart (m)
const MINE_ROAD_GRADES: Array[float] = [0.10, 0.16, 0.26]   # tried in this order

## The map is built over many frames (see ForestCore._ready): MenuGame waits for map_ready before it places the player.
signal map_ready
var map_is_ready: bool = false
const FSLICE_US: int = 5000
var _fs_t0: int = 0

## Gives the frame back once the current slice used FSLICE_US microseconds (keeps the loading screen alive and the phone responsive).
func _fslice() -> void:
	if Time.get_ticks_usec() - _fs_t0 > FSLICE_US:
		await get_tree().process_frame
		_fs_t0 = Time.get_ticks_usec()
