class_name PlateText
extends RefCounted
## نص لوحة السيارة: يُحفظ لكل سيارة (user://car_plates.cfg) ويُكتب فوق اللوحة الفارغة (LicensePlate_Front / LicensePlate_Rear)
## الموجودة داخل ملفات glb للسيارات. الاستعمال: PlateText.apply(model, PlateText.get_text("bmw"))

const SAVE_PATH := "user://car_plates.cfg"
const MAX_LEN := 8          # (قديم) حد النص الواحد؛ الخانات الأربع الآن CELL_MAX لكل خانة
const CELL_MAX := 4
const CELLS := 4            # 0 = أعلى يسار، 1 = أعلى يمين، 2 = أسفل يسار، 3 = أسفل يمين (خانات اللوحة الأربع)
const SEP := "|"
const LABEL_NAME := "PlateLabel"
const ZWNJ := "\u200c"      # فاصل وصل: يمنع اتصال الحرف العربي بالحرف اللي بعده (الحروف تطلع مفرقة)
## إحداثيات خانات اللوحة بالمتر (عرض 0.40 × ارتفاع 0.2035، الوجه الأمامي على +Z)
const CELL_POS := [Vector3(-0.105, 0.047, 0.0088), Vector3(0.060, 0.047, 0.0088), Vector3(-0.105, -0.050, 0.0088), Vector3(0.060, -0.050, 0.0088)]
const PIXEL_SIZE := 0.00042
const FONT_SIZE := 96
## (قديم) نص قديم بدون خانات يُكتب في الوسط
const TEXT_POS := Vector3(-0.022, -0.004, 0.0088)
const LEGACY_FONT_SIZE := 118


## مسودة التعديل (داخل الكراج فقط): لا تنحفظ على الملف إلا بعد تأكيد "حفظ" عند الخروج (commit)، أو تنمسح (discard)
static var _draft: Dictionary = {}   # car_id -> نص


## النص الحالي (المسودة لو فيه تعديل غير محفوظ، وإلا المحفوظ) بصيغة "خانة0|خانة1|خانة2|خانة3" (أو نص قديم بدون |)
static func get_text(car_id: String) -> String:
	if _draft.has(car_id):
		return String(_draft[car_id])
	return get_saved_text(car_id)


static func get_saved_text(car_id: String) -> String:
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) != OK:
		return ""
	return String(cf.get_value("plates", car_id, ""))


## يسجّل التعديل كمسودة فقط (ما يُحفظ على الملف)
static func set_text(car_id: String, text: String) -> void:
	_draft[car_id] = clean(text)


static func pending_ids() -> Array:
	var out: Array = []
	for id in _draft:
		if String(_draft[id]) != get_saved_text(String(id)):
			out.append(String(id))
	return out


static func has_pending() -> bool:
	return not pending_ids().is_empty()


## يحفظ كل المسودات على الملف (بعد ضغط "حفظ")
static func commit() -> void:
	var cf := ConfigFile.new()
	cf.load(SAVE_PATH)   # لو الملف غير موجود نكمل بملف جديد
	for id in _draft:
		cf.set_value("plates", String(id), String(_draft[id]))
	cf.save(SAVE_PATH)
	_draft.clear()


## يلغي كل التعديلات غير المحفوظة
static func discard() -> void:
	_draft.clear()


## هل الحرف عربي (يتّصل بجاره عادةً)؟
static func _is_arabic(ch: String) -> bool:
	if ch == "":
		return false
	var c: int = ch.unicode_at(0)
	return (c >= 0x0600 and c <= 0x06FF) or (c >= 0x0750 and c <= 0x077F) or (c >= 0x08A0 and c <= 0x08FF) or (c >= 0xFB50 and c <= 0xFDFF) or (c >= 0xFE70 and c <= 0xFEFF)


## النص المخزّن دائماً بدون فواصل الوصل (الفاصل للعرض فقط)
static func strip_joiners(text: String) -> String:
	return text.replace(ZWNJ, "")


## للعرض فقط: يحط فاصل بين كل حرفين عربيين متجاورين فتظهر الحروف مفرقة (غير متصلة) تلقائياً.
static func separate(text: String) -> String:
	var t: String = strip_joiners(text)
	var out: String = ""
	for i in t.length():
		var ch: String = t.substr(i, 1)
		if i > 0 and _is_arabic(ch) and _is_arabic(t.substr(i - 1, 1)):
			out += ZWNJ
		out += ch
	return out


## موضع المؤشر في النص المعروض (فيه فواصل) بعد k حرف حقيقي.
static func caret_after(shown: String, k: int) -> int:
	var real: int = 0
	for i in shown.length():
		if real >= k:
			return i
		if shown.substr(i, 1) != ZWNJ:
			real += 1
	return shown.length()


## يفكّ النص إلى 4 خانات (النص القديم بدون | يروح للخانة الأولى)
static func parts_of(text: String) -> PackedStringArray:
	text = strip_joiners(text)
	var out := PackedStringArray(["", "", "", ""])
	if text.find(SEP) < 0:
		out[0] = text.strip_edges().to_upper().substr(0, CELL_MAX)
		return out
	var sp := text.split(SEP, true)
	for i in mini(CELLS, sp.size()):
		out[i] = sp[i].strip_edges().to_upper().substr(0, CELL_MAX)
	return out


static func join_parts(parts: PackedStringArray) -> String:
	var l: PackedStringArray = []
	for i in CELLS:
		l.append(String(parts[i]) if i < parts.size() else "")
	return SEP.join(l)


static func get_parts(car_id: String) -> PackedStringArray:
	return parts_of(get_text(car_id))


static func clean(text: String) -> String:
	text = strip_joiners(text)
	if text.find(SEP) >= 0:
		return join_parts(parts_of(text))
	return text.strip_edges().to_upper().substr(0, MAX_LEN)


## نفس التنظيف لكن بدون قص المسافات (للكتابة الحية داخل الحقل) وبحد الخانة
static func clean_live(text: String) -> String:
	return strip_joiners(text).to_upper().substr(0, CELL_MAX)


## الخط المستخدم على السيارة (Label3D بدون خط = خط الواجهة الافتراضي) ونفسه في لوحة البروفايل
static func plate_font() -> Font:
	return ThemeDB.fallback_font


## يكتب النص على كل لوحات المجسم (الأمامية والخلفية): كل خانة في مكانها. كله فارغ = لوحة فارغة.
static func apply(model: Node, text: String, font: Font = null) -> void:
	if model == null:
		return
	text = strip_joiners(text)
	var legacy := text.find(SEP) < 0
	var parts := parts_of(text)
	for n in model.find_children("LicensePlate_*", "Node3D", true, false):
		for old in n.get_children():
			if String(old.name).begins_with(LABEL_NAME):
				n.remove_child(old)
				old.queue_free()
		if legacy:
			var t := text.strip_edges().to_upper().substr(0, MAX_LEN)
			if t != "":
				_add_label(n, "PlateLabel", t, TEXT_POS, LEGACY_FONT_SIZE, font)
			continue
		for i in CELLS:
			if parts[i] != "":
				_add_label(n, "%s%d" % [LABEL_NAME, i], parts[i], CELL_POS[i], FONT_SIZE, font)


static func _add_label(n: Node, nm: String, t: String, pos: Vector3, fsize: int, font: Font) -> void:
	var l := Label3D.new()
	l.name = nm
	l.text = separate(t)   # عربي: حروف مفرقة بدون اتصال
	l.font_size = fsize
	l.pixel_size = PIXEL_SIZE
	l.modulate = Color(0.04, 0.05, 0.09)
	l.outline_size = 0
	l.shaded = true
	l.double_sided = false
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.font = font if font != null else plate_font()
	l.position = pos
	n.add_child(l)
