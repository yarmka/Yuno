extends "res://vehicles/car/CarWreck.gd"


## تعديلاتي المحفوظة بالشكل اللي ينرسل ويتطبق
func look_pack() -> Dictionary:
	return {
		"plate": PlateText.get_text(car_id),
		"glass": [GlassTint.has_custom(car_id), GlassTint.get_transparency(car_id), GlassTint.get_tint(car_id)],
		"look": CarLook.get_dict(car_id),
		"decals": CarDecals.get_list(car_id),
	}


## ينظّف شكل جاي من الشبكة (أو من عندي): مفاتيح وأنواع وحدود معروفة فقط، وترتيب ثابت عشان التوقيع يطلع نفسه عند الكل
static func clean_look(raw: Variant) -> Dictionary:
	var out := {"plate": "", "glass": [false, 0.0, Color(0, 0, 0, 1)], "look": {}, "decals": []}
	if not (raw is Dictionary):
		return out
	var r: Dictionary = raw
	out["plate"] = PlateText.clean(String(r.get("plate", "")))
	var g: Variant = r.get("glass", [])
	if g is Array and (g as Array).size() >= 3:
		var tint: Variant = (g as Array)[2]
		out["glass"] = [bool(g[0]), clampf(float(g[1]), 0.0, 1.0), tint if tint is Color else Color(0, 0, 0, 1)]
	out["look"] = CarLook.sanitize(r.get("look", {}))
	var dl: Variant = r.get("decals", [])
	if dl is Array:
		out["decals"] = CarDecals._clean((dl as Array).slice(0, LOOK_MAX_DECALS))
	return out


## الملصقات اللي تنبني والسيارة مخفية/لسا ما استقرت ما تنربط بمجسمها (نفس مشكلة الكراج): نعيد بناءها بعد إطارين من ظهور السيارة
func _decals_refresh() -> void:
	if _decals_refresh_pending:
		return
	_decals_refresh_pending = true
	await get_tree().process_frame
	await get_tree().process_frame
	_decals_refresh_pending = false
	if _model == null or not is_instance_valid(_model) or not is_visible_in_tree() or _look_cur.is_empty():
		return
	CarDecals.clear(_model)
	CarDecals.apply(_model, car_id, _look_cur["decals"])


func apply_local_look() -> void:
	_set_look(clean_look(look_pack()))


func _set_look(look: Dictionary) -> void:
	if _model == null:
		return
	var sig := hash(var_to_str(look))
	if sig == _look_sig:
		return
	_look_sig = sig
	_look_cur = look
	if _look_cache.size() > 48:
		_look_cache.clear()
	_look_cache[sig] = look
	var door_before := _door.position if _door != null else Vector3.ZERO
	PlateText.apply(_model, String(look["plate"]))
	var gl: Array = look["glass"]
	if bool(gl[0]):
		GlassTint.apply(_model, float(gl[1]), gl[2] as Color)
	else:
		GlassTint.clear(_model)
	CarLook.apply(_model, car_id, look["look"])
	if _door != null:   # الارتفاع يحرّك الباب مع الهيكل: نحدّث وضعه الأصلي عشان ما يرجع مكانه القديم
		_door_rest.origin += _door.position - door_before
		_door.set_meta("_rest_xf", _door_rest)
	CarDecals.apply(_model, car_id, look["decals"])   # بعد تحديث وضع الباب المسكّر: الملصقات تتبع الباب
	if is_visible_in_tree():
		_decals_refresh()


## ← LanNet: لاعب ثاني طلب مني تفاصيل شكل هذي السيارة
func net_look_for(sig: int) -> Dictionary:
	if sig == _look_sig:
		return _look_cur
	return _look_cache.get(sig, {})


## ← LanNet: وصلت تفاصيل شكل سيارة لاعب ثاني
func net_look_set(sig: int, data: Dictionary) -> void:
	var c := clean_look(data)
	if _look_cache.size() > 48:
		_look_cache.clear()
	_look_cache[hash(var_to_str(c))] = c
	_look_cache[sig] = c
	if sig == _net_sig and not _local_control():
		_set_look(c)


func _net_look(sender: int, sig: int) -> void:
	_net_sig = sig
	if sig == _look_sig:
		return
	if _look_cache.has(sig):
		_set_look(_look_cache[sig])
		return
	var now := Time.get_ticks_msec()
	if now - _look_req_ms < 1500:
		return
	_look_req_ms = now
	var lan := get_tree().get_first_node_in_group("lan_net")
	if lan != null and lan.has_method("request_car_look"):
		lan.call("request_car_look", sender, str(get_path()), sig)
