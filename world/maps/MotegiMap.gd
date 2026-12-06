extends Node3D
## Motegi Twin Ring: حلبة سباق مفتوحة (~1.5 x 1.6 كم) للتجول الحر والسيارات.
## المجسم: assets/map/motegi_twin_ring.glb (مقياس 1:1، 1 وحدة = 1 متر). العقدة "Model" في المشهد مزاحة بحيث يكون مركز الحلبة عند (0,0)
## وخط الانطلاق (الاستقامة الرئيسية) على z ≈ +450، والأسفلت عند y ≈ 0.
## المنيو يلقى هذا المشهد تلقائياً (world/maps/*.tscn) ويسميه من اسم الملف: "Motegi Twin Ring".
##
## وش يسوي هذا السكربت: يبني تصادم من مش المجسم (الـ glb ما فيه تصادم)، على 3 أجسام حسب نوع السطح (أسفلت / عشب / خرسانة)
## عشان صوت الخطوات وأثر الرصاص يطلع صح. الأشجار والإعلانات والأسوار الشفافة والأعمدة الصغيرة بدون تصادم (خفة على الجوال).
## كل شي ثاني (نقاط الظهور، الجدران الخفية، الأرضية الآمنة، زاوية المعاينة) داخل Motegi_Twin_Ring.tscn.

const WaterQuery = preload("res://world/WaterQuery.gd")

## اسم الخامة (يبدأ بـ) -> نوع السطح. الخامات اللي مو هنا بدون تصادم.
const ASPHALT: PackedStringArray = [
	"ROAD", "ROAD2", "ROAD_OVAL", "ROADPIT", "ROADPITS", "ROADPADDOCK", "ROADGRID", "ROADGARAGE", "ROADPO1", "ROADPO2",
	"SFLINE", "SKID2", "RMBL", "GURDRCRSSA", "grsROADPADDOCK",
]
const GRASS: PackedStringArray = ["GRASSOUT", "GRASSEDGE", "GRVL"]
const CONCRETE: PackedStringArray = [
	"WALL", "GRDR01", "GRDRL02", "CONCRETEFENCE", "TWALLA", "PITCONCRETE", "GURDRC", "TIREWALLB", "TIRETOPB",
	"BRICK01", "BRICK02", "gstand.", "GRLTA", "RDLTA", "CNTRLTOWERSIDES", "CNTRLTOWER1", "GARAGEDOOR", "GARAGEDOOR2",
]


func _ready() -> void:
	# بطاقة المعاينة في المنيو تبني المشهد داخل SubViewport: لا نسوي فيزياء ولا نغيّر حالة الماء هناك
	if get_viewport() is SubViewport:
		return
	# ما في ماء في هذا الماب: لو بقي بحر المدينة مسجّل من ماب سابق، اللاعب ما يسبح في الهواء لما الحلبة تنزل تحت مستوى البحر
	WaterQuery.lake_fn = Callable(self, "_no_water")
	WaterQuery.wave_func = Callable()
	var model: Node = get_node_or_null("Model")
	if model == null:
		push_warning("MotegiMap: node 'Model' is missing, the map has no collision.")
		return
	var bodies: Dictionary = {}
	for surf in ["asphalt", "grass", "concrete"]:
		var b := StaticBody3D.new()
		b.name = "Collision_" + surf
		b.set_meta("surface", surf)
		add_child(b)
		bodies[surf] = b
	var count: int = 0
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var surf: String = _surface_of(mi)
		if surf == "":
			continue
		var shape: Shape3D = mi.mesh.create_trimesh_shape()
		if shape == null:
			continue
		var cs := CollisionShape3D.new()
		cs.shape = shape
		(bodies[surf] as StaticBody3D).add_child(cs)
		# أجسام التصادم عند جذر الماب، فتاخذ transform المش بالنسبة له
		cs.transform = global_transform.affine_inverse() * mi.global_transform
		count += 1
	if count == 0:
		push_warning("MotegiMap: no collision was built (material names did not match). Check the glb import.")


func _no_water(_x: float, _z: float) -> float:
	return WaterQuery.NO_WATER


func _surface_of(mi: MeshInstance3D) -> String:
	if mi.mesh.get_surface_count() == 0:
		return ""
	var mat: Material = mi.get_surface_override_material(0)
	if mat == null:
		mat = mi.mesh.surface_get_material(0)
	if mat == null:
		return ""
	var nm: String = mat.resource_name
	# اسم الخامة في الـ glb ينتهي بـ ".002": نقارن الجزء قبل النقطة الأخيرة بالضبط (ROAD لا تلتقط ROADGRID)
	var base: String = nm.get_basename() if nm.contains(".") else nm
	for p in ASPHALT:
		if base == p:
			return "asphalt"
	for p in GRASS:
		if base == p:
			return "grass"
	for p in CONCRETE:
		if base == p.trim_suffix("."):
			return "concrete"
	return ""


func _exit_tree() -> void:
	if WaterQuery.lake_fn.is_valid() and WaterQuery.lake_fn.get_object() == self:
		WaterQuery.lake_fn = Callable()
