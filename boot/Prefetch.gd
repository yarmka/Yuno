extends RefCounted
## تحميل مسبق بالخيوط (Threaded) للأصول الثقيلة، حتى لا تتجمد شاشة التحميل.
## السبب: كل load() متزامن داخل _ready (سيارات، شخصية، أنميشن، مباني المدينة...) كان يوقف الشاشة.
## تُحمَّل ملف واحد فقط في كل مرة (حسب قوة الجهاز: 1 إلى 4، انظر tier()) بدون خيوط فرعية = أثبت على الجوال.
## الموارد تبقى محفوظة في _hold حتى لا تُحذف من الكاش قبل استعمالها.

const PlayerProfile = preload("res://ui/PlayerProfile.gd")
const GSet = preload("res://ui/GameSettings.gd")

const ANIM_DIR := "res://assets/animations/"

static var _hold: Dictionary = {}     # path -> Resource
static var _asked: Dictionary = {}    # path -> true
static var _failed: Dictionary = {}   # path -> true


## ضروري لبناء main.tscn (اللاعب، السيارات، الهليكوبتر، الدرون).
static func essential() -> Array:
	var a: Array = [
		# الشخصية المختارة فقط (البقية تُحمّل عند الحاجة لو غيّرها اللاعب)
		selected_skin_glb(),
		"res://vehicles/bmw_m4/2021_bmw_m4_competition.glb",
		"res://vehicles/dodge_challenger/dodge_challenger_srt.glb",
		"res://vehicles/toyota_gr_supra/toyota_gr_supra_small.glb",
		"res://vehicles/nissan_4x4/nissan_4x4.glb",
		"res://vehicles/audi_rs6/audi_rs6.glb",
		"res://vehicles/sedan_m5/sedan_m5.glb",
		"res://vehicles/land_cruiser/land_cruiser.glb",
		"res://vehicles/toyota_camry/toyota_camry.glb",
		"res://vehicles/matv_armored/matv_armored.glb",
		"res://vehicles/helicopter/Helicopter.tscn",
		"res://vehicles/drone/fpv_drone.glb",
		"res://assets/weapons/beretta.glb",
		"res://assets/weapons/benelli_m4.glb",
		"res://assets/weapons/uzi.glb",
		"res://assets/weapons/akm.glb",
		"res://assets/animations/Enter_Helicopter.tres",
	]
	a.append_array(_anim_files())
	return a


const CITY_MAP := "res://world/Map.tscn"

## مسار glb الشخصية التي اختارها اللاعب فقط.
static func selected_skin_glb() -> String:
	var id: StringName = CharacterSkin.normalize_id(PlayerProfile.skin_id)
	return String(CharacterSkin.SKINS[id].get("orig_glb", "res://assets/characters/swat/swat_orig.glb"))


## هل هذا الماب هو المدينة؟ (المسار الفارغ = نعتبره المدينة لتوافق الكود القديم)
static func is_city(map_path: String) -> bool:
	return map_path == "" or map_path == CITY_MAP


## أصول المدينة فقط (مباني، مواطنين، سيارات مرور).
static func city_assets() -> Array:
	var a: Array = [
		"res://world/Map.tscn",
		"res://assets/map/new_york_buildings.glb",
		"res://assets/map/street_light_pack.glb",
		"res://assets/map/palm_trees.glb",
		"res://assets/map/hungry_jacks_restaurant_low_poly.glb",
		"res://assets/map/asphalt/asphalt_col.jpg",
		"res://assets/map/asphalt/road_marks.png",
		"res://assets/map/asphalt/road_mask.png",
		"res://assets/character/Y Bot.fbx",
		"res://assets/npc/npc_01.glb",
		"res://assets/npc/npc_02.glb",
		"res://assets/npc/npc_03.glb",
		"res://assets/npc/npc_04.glb",
	]
	for n in ["compact", "coupe", "hatchback", "minivan", "offroad", "pickup", "sedan", "sport", "suv", "wagon"]:
		a.append("res://vehicles/traffic/models/%s.glb" % n)
	return a


## يلزم عند الضغط على لعب: أصول الماب المختار فقط.
## غير المدينة (مثل الغابة) = لا مباني ولا مواطنين ولا سيارات مرور، فلا يُحمّل شيء منها.
static func world(map_path: String = "") -> Array:
	if is_city(map_path):
		return city_assets()
	return []


## عند دخول ماب غير المدينة: نحرر أصول المدينة من الذاكرة (لو كانت محمّلة من قبل).
static func release_city() -> void:
	for path in city_assets():
		_hold.erase(path)


static func _anim_files() -> Array:
	var out: Array = []
	var dir := DirAccess.open(ANIM_DIR)
	if dir != null:
		for f in dir.get_files():
			var n: String = f.trim_suffix(".remap").trim_suffix(".import")
			if n.ends_with(".fbx") and not out.has(ANIM_DIR + n):
				out.append(ANIM_DIR + n)
	return out


## مستوى الجهاز: 0 = ضعيف (رام أقل من 3 جيجا)، 1 = متوسط (كرت ضعيف أو رام أقل من 5.5 جيجا)، 2 = قوي.
## على الجهاز الضعيف نحمّل ملف واحد (آمن)، وعلى القوي 4 ملفات بالتوازي (أسرع).
static var _tier := -1
const MAX_ACTIVE_BY_TIER := [1, 2, 4]
const FRAME_BUDGET_BY_TIER := [8, 14, 24]   # ملّي ثانية شغل تحميل لكل فريم (WarmUp)


static func tier() -> int:
	if _tier >= 0:
		return _tier
	var ram_mb := 4096
	var phys: int = int(OS.get_memory_info().get("physical", -1))
	if phys > 0:
		ram_mb = phys / 1048576
	if ram_mb < 3000:
		_tier = 0
	elif ram_mb < 5500 or GSet.is_weak_gpu():
		_tier = 1
	else:
		_tier = 2
	return _tier


static func max_active() -> int:
	return int(MAX_ACTIVE_BY_TIER[tier()])


static func frame_budget_ms() -> int:
	return int(FRAME_BUDGET_BY_TIER[tier()])
const ITEM_TIMEOUT := 40.0   # ثواني بدون أي تقدم لنفس الملف: نتجاوزه (يتحمّل لاحقاً عند الحاجة)
const STATE_PATH := "user://boot_state.cfg"   # بيانات التطبيق (مو الكاش): ما تنحذف

static var _queue: Array = []          # مسارات بانتظار دورها
static var _started: Dictionary = {}   # path -> آخر وقت تقدم (ms)
static var _last_p: Dictionary = {}    # path -> آخر نسبة تقدم
static var _driver: Node = null


# ───────────── حالة "التحميل الأول" محفوظة في بيانات التطبيق ─────────────

static func _stamp() -> String:
	return "%s|%d" % [str(ProjectSettings.get_setting("application/config/version", "0")), hash(str(essential()) + str(world()))]


## true = أول تشغيل (أو تغيّرت قائمة الأصول/نسخة اللعبة): نحمّل كل شيء مرة وحدة.
static func is_first_run() -> bool:
	var cf := ConfigFile.new()
	if cf.load(STATE_PATH) != OK:
		return true
	return String(cf.get_value("boot", "stamp", "")) != _stamp()


static func mark_first_run_done() -> void:
	var cf := ConfigFile.new()
	cf.set_value("boot", "stamp", _stamp())
	cf.save(STATE_PATH)


# ───────────── الطلب والتحميل (واحد واحد) ─────────────

static func request(paths: Array) -> void:
	for p in paths:
		var path := String(p)
		if _hold.has(path) or _asked.has(path) or _failed.has(path) or _queue.has(path):
			continue
		if not ResourceLoader.exists(path):
			_failed[path] = true
			continue
		_queue.append(path)
	_pump()


## يجمع الجاهز ويبدأ التالي (واحد فقط). يرجع true إذا بقي شغل.
static func _pump() -> bool:
	var now := Time.get_ticks_msec()
	var prog: Array = []
	for path in _asked.keys():
		var st := ResourceLoader.load_threaded_get_status(path, prog)
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			_hold[path] = ResourceLoader.load_threaded_get(path)
			_asked.erase(path)
		elif st != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			push_warning("Prefetch: فشل تحميل " + String(path))
			_failed[path] = true
			_asked.erase(path)
		else:
			var pr: float = float(prog[0]) if prog.size() > 0 else 0.0
			if pr > float(_last_p.get(path, -1.0)):
				_last_p[path] = pr
				_started[path] = now
			elif (now - int(_started.get(path, now))) / 1000.0 > ITEM_TIMEOUT:
				push_warning("Prefetch: تجاوزنا ملفاً عالقاً: " + String(path))
				_failed[path] = true   # يُحمّل بشكل عادي لاحقاً بدل ما يوقف الشاشة
				_asked.erase(path)
	while _asked.size() < max_active() and not _queue.is_empty():
		var nxt: String = _queue.pop_front()
		if ResourceLoader.load_threaded_request(nxt, "", false) == OK:
			_asked[nxt] = true
			_started[nxt] = Time.get_ticks_msec()
			_last_p[nxt] = -1.0
		else:
			_failed[nxt] = true
	return not _asked.is_empty() or not _queue.is_empty()


## 0..1 متوسط تقدم المسارات.
static func progress(paths: Array) -> float:
	if paths.is_empty():
		return 1.0
	_pump()
	var sum := 0.0
	for p in paths:
		var path := String(p)
		if _hold.has(path) or _failed.has(path):
			sum += 1.0
		elif _asked.has(path):
			sum += maxf(0.0, float(_last_p.get(path, 0.0))) * 0.9
		elif not _queue.has(path):
			request([path])   # ضاع من القائمة: نعيد طلبه
	return sum / float(paths.size())


## المسارات التي لم تكتمل بعد (للتشخيص عند التعليق).
static func pending(paths: Array) -> Array:
	var out: Array = []
	for p in paths:
		var path := String(p)
		if not _hold.has(path) and not _failed.has(path):
			out.append(path)
	return out


static func done(paths: Array) -> bool:
	return progress(paths) >= 0.9999


## تحميل بالخلفية بعد ظهور القائمة (ملف واحد في كل إطار كحد أقصى، بدون تجميد).
static func start_background(tree: SceneTree, paths: Array) -> void:
	request(paths)
	if _driver != null and is_instance_valid(_driver):
		return
	var d := Driver.new()
	d.process_mode = Node.PROCESS_MODE_ALWAYS
	d.tick = _pump
	tree.root.add_child(d)
	_driver = d


class Driver extends Node:
	var tick: Callable

	func _process(_delta: float) -> void:
		if not tick.is_valid() or not bool(tick.call()):
			queue_free()
