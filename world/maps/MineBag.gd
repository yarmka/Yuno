extends RefCounted
## The miner's bag (data only; created in section 5, section 8 adds the top-of-screen counter, section 11 saves it).
## Saved on THIS device in user://mine_bag.cfg after every change (like the wallet): the ore is still there after the game is closed.
##   MineBag.CAPACITY            most pieces the bag holds (all kinds together)
##   MineBag.count(kind)         pieces of one kind ("gold" / "iron" / "coal")
##   MineBag.total()             all pieces        MineBag.is_full()   true when total() >= CAPACITY
##   MineBag.add(kind, n) -> int how many pieces were really taken (clamped to the free space)
##   MineBag.remove(kind, n)     takes pieces out (the sell app, section 9)
##   MineBag.listeners           Callable(kind: String, delta: int) called after every change
## Static: the bag belongs to THIS device's player.

const CAPACITY: int = 30
const SAVE := "user://mine_bag.cfg"

static var counts: Dictionary = {"gold": 0, "iron": 0, "coal": 0}
static var listeners: Array[Callable] = []
static var _loaded: bool = false


## Reads the saved bag once (the first time anyone asks). A broken / edited file can never give more than CAPACITY pieces.
static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(SAVE) != OK:
		return
	var room: int = CAPACITY
	for k in counts.keys():
		var n: int = clampi(int(cf.get_value("bag", String(k), 0)), 0, room)
		counts[k] = n
		room -= n


static func _save() -> void:
	var cf := ConfigFile.new()
	for k in counts:
		cf.set_value("bag", String(k), int(counts[k]))
	cf.save(SAVE)


static func count(kind: String) -> int:
	_ensure()
	return int(counts.get(kind, 0))


static func total() -> int:
	_ensure()
	var t: int = 0
	for k in counts:
		t += int(counts[k])
	return t


static func free_space() -> int:
	return maxi(0, CAPACITY - total())


static func is_full() -> bool:
	return total() >= CAPACITY


static func add(kind: String, n: int) -> int:
	_ensure()
	var take: int = clampi(n, 0, free_space())
	if take > 0:
		counts[kind] = count(kind) + take
		_notify(kind, take)
	return take


static func remove(kind: String, n: int) -> int:
	_ensure()
	var give: int = clampi(n, 0, count(kind))
	if give > 0:
		counts[kind] = count(kind) - give
		_notify(kind, -give)
	return give


static func clear() -> void:
	_ensure()
	for k in counts.keys():
		var had: int = int(counts[k])
		counts[k] = 0
		if had > 0:
			_notify(String(k), -had)


static func _notify(kind: String, delta: int) -> void:
	_save()
	for cb in listeners.duplicate():
		if cb.is_valid():
			cb.call(kind, delta)
		else:
			listeners.erase(cb)
