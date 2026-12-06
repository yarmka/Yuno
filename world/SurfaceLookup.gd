extends RefCounted
## What is the ground made of at a point? Used by the footsteps (and anything else that needs a material).
##
## Order of decision:
##   1. The body that was hit can carry  set_meta("surface", "<name>")  -> that name (crates "wood", restaurants "tile", ...).
##   2. The city slab has one collision shape for everything, so its body is tagged "city_grid" and the material comes from
##      the baked grid in world/SurfaceMapData.gd (asphalt streets / sidewalk paving / plain concrete).
##   3. The beach body is tagged "sand". Height decides the rest: under the waterline = "water" (shallow wading),
##      the strip just above it = "wet_sand".
## Names returned always exist in ui/../audio/FootstepSfx.gd (SURFACES).

const Data = preload("res://world/SurfaceMapData.gd")

const SEA_Y: float = -1.5          # same value as MapBuilder.SEA_Y (water level, world metres)
const WATER_DEPTH: float = 0.10    # ground this far under the water level or deeper: wading
const WET_BAND: float = 0.55       # sand up to this far over the water level is wet

const DEFAULT_SURFACE := "concrete"

static var _grid := PackedByteArray()
static var _ready_flag: bool = false


## Material name under world point `pos` on `collider` (collider may be null).
static func resolve(collider: Object, pos: Vector3) -> String:
	# a map with several materials on one ground body (world/maps/MountainForest.gd) answers by itself
	if collider != null and collider.has_meta("surface_fn"):
		var fn: Callable = collider.get_meta("surface_fn")
		if fn.is_valid():
			return String(fn.call(pos))
	var surface: String = DEFAULT_SURFACE
	if collider != null and collider.has_meta("surface"):
		surface = String(collider.get_meta("surface"))
		if surface == "city_grid":
			surface = _city_surface(collider, pos)
	# the beach: the waterline decides wet sand / wading
	if surface == "sand":
		var above: float = pos.y - SEA_Y
		if above < -WATER_DEPTH:
			return "water"
		if above < WET_BAND:
			return "wet_sand"
	return surface


static func _city_surface(collider: Object, pos: Vector3) -> String:
	_ensure()
	if _grid.is_empty():
		return DEFAULT_SURFACE
	var local: Vector3 = pos
	if collider is Node3D:
		local = (collider as Node3D).to_local(pos)
	var gx: int = int(floor((local.x - Data.ORIGIN_X) / Data.CELL))
	var gz: int = int(floor((local.z - Data.ORIGIN_Z) / Data.CELL))
	if gx < 0 or gz < 0 or gx >= Data.W or gz >= Data.H:
		return DEFAULT_SURFACE
	match int(_grid[gz * Data.W + gx]):
		1:
			return "asphalt"
		2:
			return "concrete"   # sidewalk paving
	return DEFAULT_SURFACE


static func _ensure() -> void:
	if _ready_flag:
		return
	_ready_flag = true
	var rle: PackedByteArray = Marshalls.base64_to_raw(Data.RLE_B64)
	var total: int = Data.W * Data.H
	var out := PackedByteArray()
	out.resize(total)
	var pos: int = 0
	var i: int = 0
	while i + 2 < rle.size() and pos < total:
		var v: int = rle[i]
		var run: int = rle[i + 1] | (rle[i + 2] << 8)
		var end: int = mini(pos + run, total)
		while pos < end:
			out[pos] = v
			pos += 1
		i += 3
	if pos == total:
		_grid = out
	else:
		push_warning("SurfaceLookup: the baked surface grid is damaged; every city floor counts as concrete.")


## Section 1 (smart citizens): is this world x/z point sidewalk paving? (CityRoot is only translated, so local = world - offset)
static func is_sidewalk(world_x: float, world_z: float, offset: Vector2) -> bool:
	_ensure()
	if _grid.is_empty():
		return true
	var gx: int = int(floor((world_x - offset.x - Data.ORIGIN_X) / Data.CELL))
	var gz: int = int(floor((world_z - offset.y - Data.ORIGIN_Z) / Data.CELL))
	if gx < 0 or gz < 0 or gx >= Data.W or gz >= Data.H:
		return false
	return int(_grid[gz * Data.W + gx]) == 2
