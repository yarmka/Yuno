extends RefCounted
## Where the local player is relative to the mining caves (written by world/maps/MineBuilder.gd, read by anyone).
##   MineState.inside_id   id of the cave the player is in ("" = outside). In = past the mouth, inside the tunnel or the end room.
##   MineState.depth       0 at the mouth ... 1 deep inside (tunnel: grows over the first 12 m; the room = 1)
##   MineState.dark        0..1, smoothed: how much the sun / sky light is switched off (read by world/DayNightCycle.gd)
##   MineState.listeners   Callable(cave_id: String) called when the player enters ("id") or leaves ("") a cave
##   MineState.weapons_locked  true while inside a cave: the weapon is holstered (fists) and cannot be taken out (section 4)
## Entering a cave saves the selected weapon and switches to fists; leaving gives it back.
## (Sections 6 / 7 use it for the pickaxe + helmet, the mine button and the bag.)

const WeaponDB = preload("res://ui/WeaponDB.gd")

static var inside_id: String = ""
static var depth: float = 0.0
static var dark: float = 0.0
static var weapons_locked: bool = false
static var _saved_weapon: int = -1
static var listeners: Array[Callable] = []
## Set by world/maps/MineBuilder.gd: Callable(world_pos: Vector3, margin: float) -> bool, true when the point is inside / right at a cave
## (tunnel or room). Used by the car request (no car may appear inside a mine). Empty when the map has no caves.
static var point_blocker: Callable = Callable()


## True when a world point lies inside a cave (or within margin metres of it). Always false on maps without caves.
static func blocks_point(p: Vector3, margin: float = 4.0) -> bool:
	if not point_blocker.is_valid():
		return false
	return bool(point_blocker.call(p, margin))


static func is_inside() -> bool:
	return not inside_id.is_empty()


static func set_inside(id: String, d: float) -> void:
	depth = d
	if id == inside_id:
		return
	var was_inside: bool = not inside_id.is_empty()
	inside_id = id
	if not id.is_empty() and not was_inside:
		_saved_weapon = WeaponDB.current_index()
		WeaponDB.select(WeaponDB.index_of("fist"))
		weapons_locked = true
	elif id.is_empty() and was_inside:
		weapons_locked = false
		if _saved_weapon >= 0:
			WeaponDB.select(_saved_weapon)
		_saved_weapon = -1
	for cb in listeners.duplicate():
		if cb.is_valid():
			cb.call(id)
		else:
			listeners.erase(cb)


## Back to "outside, full daylight" (the map is closed / left).
static func reset() -> void:
	point_blocker = Callable()
	depth = 0.0
	dark = 0.0
	if not inside_id.is_empty():
		set_inside("", 0.0)
