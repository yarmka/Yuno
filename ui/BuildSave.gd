extends Node
## Saves the built pieces together with the map (section 8). One file per map on THIS device:
##   user://buildings/<map>.json   (e.g. res://world/Map.tscn -> world_Map_tscn.json)
## The node lives in main.tscn. It watches the "Map" node: when a new map appears the pieces of the old one are written
## (if something changed), the BuiltPieces holder is emptied and the pieces saved for the new map are put back, a few per frame
## so there is no hitch behind the loading screen.
##
##  * Saving: BuildPiece / the placer / the demolish tool change the group "built_piece"; every change calls mark_dirty() (group
##    "build_save") and the file is written at most every SAVE_DELAY seconds, and at once when the app goes to the background,
##    loses focus or closes. The file is written to a .tmp first and then renamed, so a kill in the middle cannot corrupt it.
##  * Damage is saved too (hp), broken pieces are simply gone.
##  * Rooms (section 7): the HOST's room world IS his normal world: the host loads his saved pieces + cars of that map, registers the
##    pieces in LanNet (so every joiner gets them), and saves everything back (his own builds and the ones the guests build) into the
##    same file. A GUEST never loads or saves anything here (his solo save stays safe); what he sees comes from the host over the network
##    and is removed when the map changes.
##  * Cars: the parked / driven cars of the world (position + direction) are saved in the same file and put back when the map loads.

const Pieces = preload("res://ui/BuildPieces.gd")

const DIR := "user://buildings/"
const SAVE_DELAY := 3.0
const LOAD_PER_FRAME := 10
const MAX_PIECES := 2000
const VERSION := 2   # 2 = hp x3 (a v1 file stores the old, 3x smaller hp)

var _map_id: int = 0
var _tag: String = ""            # "solo:<map path>" / "room:<map path>": what the pieces in the holder belong to
var _dirty: bool = false
var _timer: float = 0.0
var _poll: float = 0.0
var _loading: bool = false
var _queue: Array = []
var _hp_scale: float = 1.0   # 3.0 while loading a v1 save file
var _holder_path := "BuiltPieces"
var _world_live: bool = false     # true from the moment a map of THIS device's world (solo / host) is up until the world is left (flush_world)
var _cars_cache: Array = []       # the cars of the file: written back when the live cars cannot be read (world already left / not restored yet)
var _cars_pending: Array = []     # cars waiting to be put back (after the map had a moment to settle)
var _cars_delay: float = 0.0
var _reg_pending: bool = false    # host: pieces of the file still have to be registered in LanNet


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS   # the menu / pause menu pause the tree: saving and loading must go on
	add_to_group("build_save")


func _process(delta: float) -> void:
	_poll -= delta
	if _poll <= 0.0:
		_poll = 0.25
		_check_map()
	if not _queue.is_empty():
		_load_some()
	if _reg_pending:
		_register_host_pieces()
	if not _cars_pending.is_empty():
		_cars_delay -= delta
		if _cars_delay <= 0.0:
			_restore_cars()
	if _dirty:
		_timer -= delta
		if _timer <= 0.0:
			save_now()


## Called (through the group) by every piece that is built, damaged, upgraded or removed.
func mark_dirty() -> void:
	if _loading or _tag.is_empty() or _tag.begins_with("room:"):
		return
	_dirty = true
	if _timer <= 0.0:
		_timer = SAVE_DELAY


func _lan() -> Node:
	var sc := get_tree().current_scene
	return sc.get_node_or_null("MainMenu/LanNet") if sc != null else null


## true only for a GUEST (inside a room that somebody else hosts). The host works on his own world and saves it.
func _is_guest() -> bool:
	var lan := _lan()
	return lan != null and bool(lan.get("in_room")) and not bool(lan.get("is_host"))


func _is_host() -> bool:
	var lan := _lan()
	return lan != null and bool(lan.get("in_room")) and bool(lan.get("is_host"))


func _holder() -> Node:
	var sc := get_tree().current_scene
	return sc.get_node_or_null(_holder_path) if sc != null else null


func _check_map() -> void:
	var sc := get_tree().current_scene
	if sc == null:
		return
	var map := sc.get_node_or_null("Map")
	if map == null or map.get_instance_id() == _map_id:
		return
	_map_id = map.get_instance_id()
	var path := String(map.scene_file_path)
	var tag := ("room:" if _is_guest() else "solo:") + path
	if tag == _tag and tag.begins_with("solo:"):
		# the same map of my own world was loaded again: the pieces are still standing, but the cars went back to their waiting spot
		_world_live = not path.is_empty()
		_reg_pending = _is_host()
		_load_cars(path)
		return
	# leaving the old map: write what changed, clear the pieces
	if _dirty and not _tag.is_empty():
		save_now()
	_clear_pieces()
	_tag = tag
	_dirty = false
	_world_live = tag.begins_with("solo:") and not path.is_empty()
	_cars_pending.clear()
	_cars_cache.clear()
	if tag.begins_with("solo:") and not path.is_empty():
		_start_load(path)
		_load_cars(path)
		_reg_pending = _is_host()


func _clear_pieces() -> void:
	_queue.clear()
	_loading = true   # removing them is not a change
	var h := _holder()
	if h != null:
		for ch in h.get_children():
			ch.remove_from_group("built_piece")
			ch.free()   # at once (not queue_free): the _exit_tree of every piece must happen while _loading is true
	_loading = false


func _file_for(map_path: String) -> String:
	var key := map_path.replace("res://", "").replace("/", "_").replace(".", "_").replace(":", "_")
	return DIR + key + ".json"


func _read_file(map_path: String) -> Dictionary:
	var f := _file_for(map_path)
	if not FileAccess.file_exists(f):
		return {}
	var fa := FileAccess.open(f, FileAccess.READ)
	if fa == null:
		return {}
	var data = JSON.parse_string(fa.get_as_text())
	fa.close()
	if typeof(data) != TYPE_DICTIONARY or not (data as Dictionary).has("pieces"):
		push_warning("BuildSave: %s is not a valid save file, ignored" % f)
		return {}
	return data


func _start_load(map_path: String) -> void:
	var data := _read_file(map_path)
	if data.is_empty():
		return
	var list = data["pieces"]
	if typeof(list) != TYPE_ARRAY:
		return
	_queue = (list as Array).slice(0, MAX_PIECES)
	_hp_scale = 3.0 if int((data as Dictionary).get("v", 1)) < 2 else 1.0
	_queue.reverse()   # pop_back() then gives them in the saved order


func _load_some() -> void:
	var sc := get_tree().current_scene
	if sc == null:
		return
	var h := sc.get_node_or_null(_holder_path)
	if h == null:
		h = Node3D.new()
		h.name = _holder_path
		sc.add_child(h)
	_loading = true
	for i in LOAD_PER_FRAME:
		if _queue.is_empty():
			break
		var r = _queue.pop_back()
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = r
		var p = d.get("p", null)
		if typeof(p) != TYPE_ARRAY or (p as Array).size() < 3:
			continue
		var pos := Vector3(float(p[0]), float(p[1]), float(p[2]))
		Pieces.spawn(String(d.get("c", "")), String(d.get("m", "")), pos, float(d.get("r", 0.0)), float(d.get("h", 0.0)) * _hp_scale, int(d.get("$", 0)), h)
	_loading = false


## Cars are NOT saved any more (neither their places nor whether they exist): every world starts with all cars waiting in the stash, and
## the player calls them from the phone. Old save files may still hold a "cars" list: it is ignored here and dropped at the next save.
func _load_cars(_map_path: String) -> void:
	_cars_pending.clear()
	_cars_cache.clear()


func _restore_cars() -> void:
	var cs := get_tree().get_first_node_in_group("car_system")
	var list := _cars_pending
	_cars_pending = []
	if cs != null and cs.has_method("restore_cars"):
		cs.call("restore_cars", list)


func _live_cars() -> Array:
	return []   # cars are not part of the saved world


## Host: every piece standing in the world (loaded from the file) gets its network id, so a guest who joins receives it.
func _register_host_pieces() -> void:
	if not _queue.is_empty():
		return   # still loading: register when the last piece is in
	var lan := _lan()
	if lan == null or not bool(lan.get("in_room")) or not bool(lan.get("is_host")):
		_reg_pending = false
		return
	if not lan.has_method("register_build_piece"):
		_reg_pending = false
		return
	for n in get_tree().get_nodes_in_group("built_piece"):
		if n is Node3D and is_instance_valid(n) and not n.is_queued_for_deletion():
			lan.call("register_build_piece", n)
	_reg_pending = false


## The world is being left (LanNet.leave, before the cars go back to their waiting spot): last save with the cars where they stand.
func flush_world() -> void:
	if _world_live and _tag.begins_with("solo:") and not _is_guest():
		save_now()
	_world_live = false


## Writes the file now (also called when the app is paused / closed).
func save_now() -> void:
	_dirty = false
	_timer = 0.0
	if not _tag.begins_with("solo:") or _is_guest():
		return
	var path := _tag.substr(5)
	if path.is_empty():
		return
	var pieces: Array = []
	for n in get_tree().get_nodes_in_group("built_piece"):
		if n == null or not is_instance_valid(n) or n.is_queued_for_deletion() or not n.has_method("save_record"):
			continue
		pieces.append(n.call("save_record"))
	if not _queue.is_empty() or not _cars_pending.is_empty():
		return   # the saved pieces / cars are still being put back: do not overwrite the file with a partial list
	var cars: Array = _live_cars() if _world_live else _cars_cache.duplicate(true)
	_cars_cache = cars.duplicate(true)
	DirAccess.make_dir_recursive_absolute(DIR)
	var f := _file_for(path)
	var tmp := f + ".tmp"
	var fa := FileAccess.open(tmp, FileAccess.WRITE)
	if fa == null:
		push_warning("BuildSave: cannot write %s" % tmp)
		return
	fa.store_string(JSON.stringify({"v": VERSION, "map": path, "pieces": pieces, "cars": cars}))
	fa.close()
	var da := DirAccess.open(DIR)
	if da != null:
		if da.file_exists(f.get_file()):
			da.remove(f.get_file())
		da.rename(tmp.get_file(), f.get_file())


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			if _dirty or (_world_live and _tag.begins_with("solo:")):
				save_now()   # (the cars may have moved without any piece changing)
