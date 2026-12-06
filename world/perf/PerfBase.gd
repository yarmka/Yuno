extends Node
## الثوابت والمتغيرات والإشارات المشتركة

signal status_changed(message: String)

const GS = preload("res://ui/GameSettings.gd")
const FG = preload("res://world/FrameGovernor.gd")

const WINDOW_SEC: float = 120.0     # كم نحتفظ (آخر دقيقتين)
const TICK: float = 0.5             # كل كم ثانية عيّنة
const HITCH_MS: float = 40.0        # أي إطار أطول من هذا يُسجَّل كتقطيعة
const MAX_HITCHES: int = 600
const MAX_EVENTS: int = 200

var last_status: String = ""

var _recording: bool = false
var _t0_ms: int = 0
var _samples: Array[Dictionary] = []
var _hitches: Array[Vector2] = []     # (الوقت بالثواني، الزمن ms)
var _events: Array[Array] = []        # [الوقت، النص]

var _acc_time: float = 0.0
var _acc_frames: int = 0
var _acc_sum: float = 0.0
var _acc_max: float = 0.0
var _acc_min: float = 1.0e9
var _pending_name: String = ""
var _pending_text: String = ""


# ------------------------------------------------------------------ report

const COLUMNS: Array[String] = ["t", "fps", "avg_ms", "max_ms", "min_ms", "gpu_ms", "cpu_ms", "script_ms", "phys_ms", "draws", "objects",
	"tris_k", "nodes", "orphans", "objs", "ram_mb", "vram_mb", "tex_mb", "buf_mb", "p3d_active", "p3d_pairs", "p3d_islands",
	"cam_x", "cam_y", "cam_z", "paused", "scale3d"]


# ------------------------------------------------------------------ texture audit (are the textures compressed?)

const AUDIT_TEXTURES: Array[String] = [
	"res://assets/terrain/forest_floor_color.jpg", "res://assets/terrain/rock_color.jpg", "res://assets/terrain/path_color.jpg",
	"res://assets/terrain/beach_color.jpg", "res://assets/forest/textures/TreeLeaves_basecolor.webp",
	"res://assets/forest/textures/Oak_basecolor.webp"]


# ------------------------------------------------------------------ full isolation test (اختبار الأداء الشامل)
# يطفي كل ميزة في اللعبة "حرفياً" واحدة واحدة ويقيس كم توفّر من الإطار / GPU / Draw / سكربتات / فيزياء.
# "الإطفاء" = الإخفاء من الرسم (visible + layers) + إيقاف المعالجة (process_mode) + إلغاء كل مجسمات التصادم تحتها
#   (طبقة/قناع = 0 + تعطيل الأشكال) + تجميد الأجسام الفيزيائية + إيقاف الجسيمات والأصوات والـ RayCast والـ SubViewport.
# كل شيء مؤقت: بعد كل اختبار يرجع كل شيء كما كان تماماً، وعند الانتهاء تُحفظ النتائج تلقائياً.
# الميزات تُكتشف تلقائياً من المشهد الشغّال (ما فيه أسماء ثابتة): أي ميزة تنضاف للعبة لاحقاً تدخل الاختبار لحالها.

const ISO_WARMUP: float = 0.8
const ISO_MEASURE: float = 3.0
const REF_EVERY: int = 10   # كل كم اختبار نعيد قياس المرجع (يكشف ارتفاع حرارة الجوال والانحراف)

const AR_NAMES: Dictionary = {
	"WorldEnvironment": "السماء والبيئة", "Sun": "الشمس", "DayNightCycle": "دورة الليل والنهار",
	"PerformanceManager": "مدير الكلنج", "WeatherController": "الطقس", "AdminState": "الإدارة", "BuildSave": "حفظ البناء",
	"CarSystem": "نظام السيارات", "HelicopterSystem": "الهليكوبتر", "DroneSystem": "الدرون", "NpcManager": "الـ NPC",
	"TrafficManager": "سيارات الزحمة", "Player": "اللاعب", "TouchControls": "أزرار اللمس", "DeathScreen": "شاشة الموت",
	"PauseMenu": "قائمة الإيقاف", "ChatSystem": "الشات", "PhoneSystem": "الجوال", "MainMenu": "القائمة الرئيسية",
	"Map": "الخريطة بالكامل", "Ground": "الأرض", "Chunks": "قطع التضاريس", "Water": "الماء", "Vegetation": "الغابة (أشجار/عشب)",
	"MapLimit": "حدود الخريطة", "SpawnPoints": "نقاط الظهور", "ForestAmbience": "أجواء الغابة", "Buildings": "المباني",
	"Mines": "المناجم", "City": "المدينة", "CityRoot": "المدينة", "Collision": "التصادم", "CityDressing": "تزيين المدينة",
	"Restaurant": "المطعم", "BeachTerrain": "الشاطئ", "SeaFloor": "قاع البحر", "BeachBody": "تصادم الشاطئ",
	"SeaLimit": "حد البحر", "Buoys": "العوامات", "Sea": "البحر", "SeaController": "متحكم البحر", "Lake": "البحيرة", "River": "النهر",
}

var _iso_lines: PackedStringArray = PackedStringArray()
var _iso_running: bool = false
var last_test_path: String = ""

var _u: Array = []                  # undo list of the current test: [object, property, old value] or [null, "", Callable]
var _protect: Dictionary = {}       # nodes that must never be touched (this logger, its overlay, FrameGovernor, SettingsScreen)
var _pin_nodes: Array = []          # [node, transform] of every body that could fall while collisions are off
var _pin_pl: Node3D = null
var _pin_pl_t: Transform3D = Transform3D.IDENTITY
var _cls_cache: Dictionary = {}
